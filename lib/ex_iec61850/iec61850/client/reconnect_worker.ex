defmodule ExIEC61850.IEC61850.Client.ReconnectWorker do
  @moduledoc """
  Supervisor-friendly auto-reconnecting IEC 61850 client worker with exponential backoff.

  Manages an underlying `IedConnection`, automatically reconnects on initial failure or
  passive disconnect, and invokes `:on_connected` after every successful (re)connection
  so callers can re-enable BRCB/URCB subscriptions.

  ## Example

      {:ok, worker} =
        ExIEC61850.IEC61850.Client.ReconnectWorker.start_link(
          host: "127.0.0.1",
          port: 102,
          initial_backoff_ms: 500,
          max_backoff_ms: 10_000,
          on_connected: fn conn -> IedConnection.get_logical_device_list(conn) end
        )
  """

  use GenServer

  alias ExIEC61850.IEC61850.Client.IedConnection
  alias ExIEC61850.Mms.IsoCommon.IsoConnectionParameters
  alias ExIEC61850.Mms.IsoMms.Client.MmsClientConnection
  alias ExIEC61850.Telemetry

  defstruct [
    :host,
    :port,
    :conn,
    :on_connected,
    :on_disconnected,
    :reconnect_timer,
    initial_backoff_ms: 500,
    max_backoff_ms: 15_000,
    current_backoff_ms: 500,
    attempt: 1,
    connected?: false
  ]

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) when is_list(opts) do
    GenServer.start_link(__MODULE__, opts, Keyword.take(opts, [:name]))
  end

  @doc "Returns the underlying `IedConnection` pid."
  @spec get_connection(GenServer.server()) :: pid()
  def get_connection(worker), do: GenServer.call(worker, :get_connection)

  @doc "Returns `true` if the worker is currently connected to the IED server."
  @spec connected?(GenServer.server()) :: boolean()
  def connected?(worker), do: GenServer.call(worker, :connected?)

  @doc "Returns the active `session_id` of the underlying `IedConnection`."
  @spec session_id(GenServer.server()) :: term()
  def session_id(worker), do: GenServer.call(worker, :session_id)

  @doc false
  def notify_closed(reason, worker_pid), do: send(worker_pid, {:ied_disconnected, reason})

  @impl true
  def init(opts) do
    host = Keyword.fetch!(opts, :host)
    port = Keyword.get(opts, :port, 102)
    tls = Keyword.get(opts, :tls) || Keyword.get(opts, :tls_options)
    pwd = Keyword.get(opts, :password)
    initial_backoff = Keyword.get(opts, :initial_backoff_ms, 500)
    max_backoff = Keyword.get(opts, :max_backoff_ms, 15_000)

    params = %IsoConnectionParameters{
      hostname: host,
      tcp_port: port,
      password: pwd,
      auth_mechanism:
        cond do
          tls != nil -> :tls
          is_binary(pwd) -> :password
          true -> :none
        end,
      tls_options: tls
    }

    {:ok, conn} =
      IedConnection.create(
        params: params,
        telemetry_context: Keyword.get(opts, :telemetry_context)
      )

    :ok =
      IedConnection.install_connection_closed_handler(
        conn,
        {__MODULE__, :notify_closed, [self()]}
      )

    state = %__MODULE__{
      host: host,
      port: port,
      conn: conn,
      on_connected: Keyword.get(opts, :on_connected),
      on_disconnected: Keyword.get(opts, :on_disconnected),
      initial_backoff_ms: initial_backoff,
      max_backoff_ms: max_backoff,
      current_backoff_ms: initial_backoff
    }

    send(self(), :attempt_connect)
    {:ok, state}
  end

  @impl true
  def handle_call(:get_connection, _from, state), do: {:reply, state.conn, state}
  def handle_call(:connected?, _from, state), do: {:reply, state.connected?, state}
  def handle_call(:session_id, _from, state), do: {:reply, IedConnection.session_id(state.conn), state}

  @impl true
  def handle_info(:attempt_connect, state) do
    case IedConnection.connect(state.conn, state.host, state.port) do
      :ok ->
        session_id = IedConnection.session_id(state.conn)
        invoke_on_connected(state.on_connected, state.conn, session_id)

        {:noreply,
         %{
           state
           | connected?: true,
             attempt: 1,
             current_backoff_ms: state.initial_backoff_ms,
             reconnect_timer: nil
         }}

      {:error, reason} ->
        delay = state.current_backoff_ms
        timer = schedule_reconnect(state, delay, reason)
        next_backoff = min(delay * 2, state.max_backoff_ms)

        {:noreply,
         %{
           state
           | connected?: false,
             current_backoff_ms: next_backoff,
             reconnect_timer: timer,
             attempt: state.attempt + 1
         }}
    end
  end

  def handle_info({:ied_disconnected, reason}, state) do
    invoke_cb(state.on_disconnected, [reason])
    if state.reconnect_timer, do: Process.cancel_timer(state.reconnect_timer)
    timer = schedule_reconnect(state, state.initial_backoff_ms, reason)

    {:noreply,
     %{
       state
       | connected?: false,
         current_backoff_ms: state.initial_backoff_ms,
         reconnect_timer: timer
     }}
  end

  @impl true
  def terminate(_reason, state) do
    if state.reconnect_timer, do: Process.cancel_timer(state.reconnect_timer)
    if is_pid(state.conn) and Process.alive?(state.conn), do: IedConnection.close(state.conn)
    :ok
  end

  @impl true
  def code_change(_old_vsn, state, _extra), do: {:ok, state}

  defp schedule_reconnect(state, delay, reason) do
    timer = Process.send_after(self(), :attempt_connect, delay)
    metadata = MmsClientConnection.get_connection_metadata(state.conn)

    Telemetry.execute(
      [:ex_iec61850, :client, :reconnect, :scheduled],
      %{count: 1, delay_ms: delay},
      Map.merge(metadata, %{attempt: state.attempt, reason: reason})
    )

    timer
  end

  defp invoke_on_connected(fun, conn, session_id) when is_function(fun, 2),
    do: fun.(conn, session_id)

  defp invoke_on_connected(fun, conn, _session_id) when is_function(fun, 1),
    do: fun.(conn)

  defp invoke_on_connected({mod, fun, extra}, conn, session_id) do
    if function_exported?(mod, fun, length(extra) + 2) do
      apply(mod, fun, [conn, session_id | extra])
    else
      apply(mod, fun, [conn | extra])
    end
  end

  defp invoke_on_connected(_, _, _), do: :ok

  defp invoke_cb({mod, fun, extra}, args), do: apply(mod, fun, args ++ extra)
  defp invoke_cb(fun, args) when is_function(fun), do: apply(fun, args)
  defp invoke_cb(_, _), do: :ok
end
