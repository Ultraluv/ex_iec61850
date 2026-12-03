defmodule ExIEC61850.Mms.IsoServer.IsoServer do
  @moduledoc """
  ISO Server TCP/TLS listener & active `IsoConnection` registry.
  """

  use GenServer

  alias ExIEC61850.Mms.IsoServer.IsoConnection
  alias ExIEC61850.Telemetry

  defstruct [
    :listen_socket,
    :bind_ip,
    :port,
    :tls_options,
    :callbacks,
    telemetry_context: %{},
    max_connections: 100,
    transport: :gen_tcp,
    running: false,
    clients: %{}
  ]

  def start_link(opts \\ []) do
    bind_ip = Keyword.get(opts, :bind_ip)

    if is_nil(bind_ip) or :inet.is_ipv4_address(bind_ip) do
      GenServer.start_link(__MODULE__, opts)
    else
      {:error, :invalid_bind_ip}
    end
  end

  def start_listening(pid, port \\ 102), do: GenServer.call(pid, {:start, port})
  def stop_listening(pid), do: GenServer.call(pid, :stop)
  def is_running(pid), do: GenServer.call(pid, :is_running)
  def open_connections_count(pid), do: GenServer.call(pid, :open_connections_count)

  def send_unconfirmed(pid, target, mms_pdu, metadata \\ nil),
    do: GenServer.cast(pid, {:send_unconfirmed, target, mms_pdu, metadata})

  @impl true
  def init(opts) do
    tls_opts = Keyword.get(opts, :tls_options)

    bind_ip = Keyword.get(opts, :bind_ip)

    if is_nil(bind_ip) or :inet.is_ipv4_address(bind_ip) do
      {:ok,
       %__MODULE__{
         bind_ip: bind_ip,
         tls_options: tls_opts,
         telemetry_context: Telemetry.normalize_context(Keyword.get(opts, :telemetry_context)),
         max_connections: Keyword.get(opts, :max_connections, 100),
         transport: if(tls_opts, do: :ssl, else: :gen_tcp),
         callbacks: %{
           authenticator: Keyword.get(opts, :authenticator),
           on_associate: Keyword.fetch!(opts, :on_associate),
           on_message: Keyword.fetch!(opts, :on_message),
           on_connection: Keyword.get(opts, :on_connection)
         }
       }}
    else
      {:stop, :invalid_bind_ip}
    end
  end

  @impl true
  def handle_call({:start, port}, _from, state) do
    base_opts = [:binary, active: false, reuseaddr: true, packet: :raw]

    transport_opts = state.tls_options || []

    listen_opts =
      case state.bind_ip do
        nil -> base_opts ++ transport_opts
        ip -> base_opts ++ [{:ip, ip} | List.keydelete(transport_opts, :ip, 0)]
      end

    res = state.transport.listen(port, listen_opts)

    case res do
      {:ok, listen_sock} ->
        parent = self()
        spawn_link(__MODULE__, :accept_loop, [listen_sock, state.transport, parent])
        {:reply, :ok, %{state | listen_socket: listen_sock, port: port, running: true}}

      err ->
        {:reply, err, state}
    end
  end

  def handle_call(:stop, _from, state) do
    if state.listen_socket, do: close_sock(state.listen_socket, state.transport)
    Enum.each(state.clients, fn {sock, _} -> close_sock(sock, state.transport) end)
    {:reply, :ok, %{state | listen_socket: nil, running: false, clients: %{}}}
  end

  def handle_call(:is_running, _from, state), do: {:reply, state.running, state}

  def handle_call(:open_connections_count, _from, state),
    do: {:reply, map_size(state.clients), state}

  @impl true
  def handle_cast({:send_unconfirmed, target, mms_pdu, metadata}, state) do
    targets =
      case target do
        :all -> Map.keys(state.clients)
        sock -> if Map.has_key?(state.clients, sock), do: [sock], else: []
      end

    if targets == [] do
      report_send_result(state.telemetry_context, metadata, state.transport, %{result: :no_target})
    end

    Enum.each(targets, fn sock ->
      result = IsoConnection.send_mms_payload(sock, state.transport, mms_pdu)

      report_send_result(
        state.telemetry_context,
        metadata,
        state.transport,
        Telemetry.outcome(result)
      )
    end)

    {:noreply, state}
  end

  defp report_send_result(_ctx, nil, _transport, _outcome), do: :ok

  defp report_send_result(ctx, metadata, transport, outcome) do
    Telemetry.execute(
      [:ex_iec61850, :server, :report, :send_result],
      %{count: 1},
      Telemetry.merge_context(
        ctx,
        metadata
        |> Map.put(:transport, if(transport == :ssl, do: :tls, else: :tcp))
        |> Map.merge(outcome)
      )
    )
  end

  @impl true
  def handle_info({:iso_new_client, sock}, state) do
    if map_size(state.clients) >= state.max_connections do
      close_sock(sock, state.transport)
      {:noreply, state}
    else
      parent = self()
      pid = spawn_link(IsoConnection, :loop, [sock, state.transport, parent, state.callbacks])
      set_ctrl_proc(sock, state.transport, pid)
      send(pid, :start)

      Telemetry.execute(
        [:ex_iec61850, :server, :connection, :opened],
        %{count: 1},
        Telemetry.merge_context(state.telemetry_context, %{})
      )
      invoke_cb(state.callbacks[:on_connection], [:opened, sock])

      {:noreply, %{state | clients: Map.put(state.clients, sock, pid)}}
    end
  end

  def handle_info({:iso_tls_ready, old_sock, ssl_sock}, state) do
    case Map.pop(state.clients, old_sock) do
      {nil, _} -> {:noreply, state}
      {pid, clients} -> {:noreply, %{state | clients: Map.put(clients, ssl_sock, pid)}}
    end
  end

  def handle_info({:iso_connection_closed, sock}, state) do
    Telemetry.execute(
      [:ex_iec61850, :server, :connection, :closed],
      %{count: 1},
      Telemetry.merge_context(state.telemetry_context, %{})
    )
    invoke_cb(state.callbacks[:on_connection], [:closed, sock])

    {:noreply, %{state | clients: Map.delete(state.clients, sock)}}
  end

  @impl true
  def code_change(_old_vsn, state, _extra), do: {:ok, state}

  @doc false
  def accept_loop(listen_sock, :ssl, parent) do
    case :ssl.transport_accept(listen_sock) do
      {:ok, tls_sock} ->
        send(parent, {:iso_new_client, tls_sock})
        __MODULE__.accept_loop(listen_sock, :ssl, parent)

      {:error, _} ->
        :ok
    end
  end

  @doc false
  def accept_loop(listen_sock, :gen_tcp, parent) do
    case :gen_tcp.accept(listen_sock) do
      {:ok, sock} ->
        send(parent, {:iso_new_client, sock})
        __MODULE__.accept_loop(listen_sock, :gen_tcp, parent)

      _ ->
        :ok
    end
  end

  defp invoke_cb({mod, fun, extra}, args), do: apply(mod, fun, args ++ extra)
  defp invoke_cb(fun, args) when is_function(fun), do: apply(fun, args)
  defp invoke_cb(_, _), do: :ok

  defp close_sock(sock, :ssl), do: :ssl.close(sock)
  defp close_sock(sock, :gen_tcp), do: :gen_tcp.close(sock)
  defp set_ctrl_proc(sock, :ssl, pid), do: :ssl.controlling_process(sock, pid)
  defp set_ctrl_proc(sock, :gen_tcp, pid), do: :gen_tcp.controlling_process(sock, pid)
end
