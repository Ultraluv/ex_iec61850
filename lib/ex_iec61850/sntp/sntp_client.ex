defmodule ExIEC61850.Sntp.SntpClient do
  @moduledoc "SNTP (RFC 4330) time synchronization client."
  use GenServer

  @ntp_unix_offset 2_208_988_800
  defstruct [
    :socket,
    :local_address,
    :user_callback,
    local_port: 0,
    servers: [],
    poll_interval_sec: 60,
    synchronized?: false,
    last_offset_ms: 0,
    running: false
  ]

  def create(opts \\ []), do: GenServer.start_link(__MODULE__, opts, Keyword.take(opts, [:name]))
  def start_link(opts \\ []), do: create(opts)
  def set_local_address(p, a), do: GenServer.call(p, {:local_addr, a})
  def set_local_port(p, port), do: GenServer.call(p, {:local_port, port})
  def add_server(p, a, port \\ 123), do: GenServer.call(p, {:add_srv, a, port})
  def set_poll_interval(p, s), do: GenServer.call(p, {:poll_int, s})
  def set_user_callback(p, f), do: GenServer.call(p, {:cb, f})
  def is_synchronized(p), do: GenServer.call(p, :synced?)
  def start(p), do: GenServer.call(p, :start)
  def stop(p), do: GenServer.call(p, :stop)

  def encode_request,
    do: <<0x23, 0::8, 0::8, 0::8, 0::32, 0::32, 0::32, 0::64, 0::64, 0::64, 0::64>>

  def decode_response(
        <<_f, stratum, _p, _pr, _r::binary-size(36), tx_s::32, tx_f::32, _::binary>>
      ) do
    {:ok,
     %{
       unix_ms: max(tx_s - @ntp_unix_offset, 0) * 1000 + round(tx_f * 1000 / 4_294_967_296),
       stratum: stratum
     }}
  end

  def decode_response(_), do: {:error, :invalid_sntp_packet}

  @impl true
  def init(opts),
    do: {:ok, %__MODULE__{poll_interval_sec: Keyword.get(opts, :poll_interval_sec, 60)}}

  @impl true
  def handle_call({:local_addr, a}, _f, s), do: {:reply, :ok, %{s | local_address: a}}
  def handle_call({:local_port, p}, _f, s), do: {:reply, :ok, %{s | local_port: p}}

  def handle_call({:add_srv, a, p}, _f, s),
    do: {:reply, :ok, %{s | servers: s.servers ++ [{a, p}]}}

  def handle_call({:poll_int, i}, _f, s), do: {:reply, :ok, %{s | poll_interval_sec: i}}
  def handle_call({:cb, f}, _f, s), do: {:reply, :ok, %{s | user_callback: f}}
  def handle_call(:synced?, _f, s), do: {:reply, s.synchronized?, s}

  def handle_call(:start, _f, s),
    do:
      case(:gen_udp.open(s.local_port, [:binary, active: true]),
        do: (
          {:ok, sock} ->
            send(self(), :poll)
            {:reply, :ok, %{s | socket: sock, running: true}}

          e ->
            {:reply, e, s}
        )
      )

  def handle_call(:stop, _f, s),
    do:
      (
        if s.socket, do: :gen_udp.close(s.socket)
        {:reply, :ok, %{s | socket: nil, running: false, synchronized?: false}}
      )

  @impl true
  def handle_info(:poll, %{running: true, socket: sock} = s) do
    req = encode_request()

    Enum.each(s.servers, fn {a, p} ->
      with {:ok, ip} <- :inet.parse_address(String.to_charlist(a)),
           do: :gen_udp.send(sock, ip, p, req)
    end)

    Process.send_after(self(), :poll, s.poll_interval_sec * 1000)
    {:noreply, s}
  end

  def handle_info(:poll, s), do: {:noreply, s}

  def handle_info({:udp, sock, _, _, data}, %{socket: sock} = s) do
    case decode_response(data) do
      {:ok, %{unix_ms: ms}} ->
        if is_function(s.user_callback, 1), do: s.user_callback.(true)
        {:noreply, %{s | synchronized?: true, last_offset_ms: ms - System.os_time(:millisecond)}}

      _ ->
        {:noreply, s}
    end
  end

  @impl true
  def code_change(_old_vsn, state, _extra), do: {:ok, state}
end
