defmodule ExIEC61850.Goose.GooseReceiver do
  @moduledoc "IEC 61850 GOOSE Ethernet receiver GenServer."

  use GenServer
  alias ExIEC61850.Goose.GooseSubscriber
  alias ExIEC61850.Hal.Ethernet
  alias ExIEC61850.Telemetry

  defstruct [:interface_id, :socket, :recv_pid, running: false, subscribers: []]

  def create(iface \\ nil), do: GenServer.start_link(__MODULE__, iface)
  def start_link(iface \\ nil), do: create(iface)
  def add_subscriber(rx, %GooseSubscriber{} = sub), do: GenServer.call(rx, {:add, sub})
  def remove_subscriber(rx, %GooseSubscriber{} = sub), do: GenServer.call(rx, {:rm, sub})
  def start(rx), do: GenServer.call(rx, :start)
  def stop(rx), do: GenServer.call(rx, :stop)
  def is_running(rx), do: GenServer.call(rx, :is_running)
  def handle_packet(rx, pkt) when is_binary(pkt), do: GenServer.cast(rx, {:packet, pkt})

  @impl true
  def init(iface), do: {:ok, %__MODULE__{interface_id: iface}}

  @impl true
  def handle_call({:add, sub}, _from, s),
    do: {:reply, :ok, %{s | subscribers: s.subscribers ++ [sub]}}

  def handle_call({:rm, sub}, _from, s),
    do:
      {:reply, :ok,
       %{s | subscribers: Enum.reject(s.subscribers, &(&1.go_cb_ref == sub.go_cb_ref))}}

  def handle_call(:is_running, _from, s), do: {:reply, s.running, s}

  def handle_call(:start, _from, s) do
    {sock, pid} =
      if is_binary(s.interface_id) do
        case Ethernet.open_socket(s.interface_id) do
          {:ok, sock} ->
            parent = self()
            {sock, spawn_link(__MODULE__, :eth_loop, [sock, parent])}

          _ ->
            {nil, nil}
        end
      else
        {nil, nil}
      end

    {:reply, :ok, %{s | running: true, socket: sock, recv_pid: pid}}
  end

  def handle_call(:stop, _from, s) do
    if s.socket, do: Ethernet.close_socket(s.socket)
    {:reply, :ok, %{s | running: false, socket: nil, recv_pid: nil}}
  end

  @impl true
  def handle_cast({:packet, pkt}, %{running: true} = s) do
    case GooseSubscriber.decode_apdu(pkt) do
      {:ok, parsed} ->
        Telemetry.execute([:ex_iec61850, :goose, :receive], %{bytes: byte_size(pkt)}, %{
          go_cb_ref: parsed[:go_cb_ref]
        })

        subs =
          Enum.map(s.subscribers, fn sub ->
            if sub.go_cb_ref == "" or sub.go_cb_ref == parsed[:go_cb_ref] do
              upd = struct(sub, Map.merge(parsed, %{valid: true}))
              if is_function(upd.listener, 1), do: upd.listener.(upd)
              upd
            else
              sub
            end
          end)

        {:noreply, %{s | subscribers: subs}}

      _ ->
        {:noreply, s}
    end
  end

  def handle_cast({:packet, _}, s), do: {:noreply, s}

  @impl true
  def code_change(_old_vsn, state, _extra), do: {:ok, state}

  @doc false
  def eth_loop(sock, parent) do
    case :socket.recv(sock) do
      {:ok, raw} ->
        with {:ok, %{ethertype: 0x88B8, payload: p}} <- Ethernet.decode_frame(raw),
             do: handle_packet(parent, p)

        __MODULE__.eth_loop(sock, parent)

      _ ->
        :ok
    end
  end
end
