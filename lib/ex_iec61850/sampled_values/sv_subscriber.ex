defmodule ExIEC61850.SampledValues.SvSubscriber do
  @moduledoc "IEC 61850-9-2 Sampled Values (SV) APDU decoder and subscriber."

  alias ExIEC61850.Hal.Ethernet
  alias ExIEC61850.Mms.Asn1.BerDecode
  alias ExIEC61850.Telemetry

  defmodule ASDU do
    defstruct [:sv_id, smp_cnt: 0, conf_rev: 0, smp_synch: 0, data: <<>>]
    def get_sv_id(a), do: a.sv_id
    def get_smp_cnt(a), do: a.smp_cnt

    def get_int32(%__MODULE__{data: data}, idx) do
      off = idx * 4
      <<_::binary-size(^off), v::signed-big-32, _::binary>> = data
      v
    end

    def get_float(%__MODULE__{data: data}, idx) do
      off = idx * 4
      <<_::binary-size(^off), v::float-big-32, _::binary>> = data
      v
    end
  end

  defstruct [:sv_id, :listener]
  def create(sv_id, listener \\ nil), do: %__MODULE__{sv_id: sv_id, listener: listener}

  def decode_apdu(<<_::binary-size(8), 0x60, _::binary>> = frame),
    do: decode_apdu(binary_part(frame, 8, byte_size(frame) - 8))

  def decode_apdu(apdu) when is_binary(apdu) do
    with {:ok, %{class: :application, tag: 0, value: body}, _} <- BerDecode.decode_tlv(apdu),
         {:ok, items} <- BerDecode.decode_all(body),
         %{value: seq_bytes} <- Enum.find(items, &(&1.tag == 2)),
         {:ok, asdu_tlvs} <- BerDecode.decode_all(seq_bytes) do
      asdus =
        Enum.map(asdu_tlvs, fn %{value: ab} ->
          {:ok, fields} = BerDecode.decode_all(ab)

          Enum.reduce(fields, %ASDU{}, fn %{tag: tag, value: v}, acc ->
            case tag do
              0 -> %{acc | sv_id: v}
              2 -> %{acc | smp_cnt: :binary.decode_unsigned(v, :big)}
              3 -> %{acc | conf_rev: :binary.decode_unsigned(v, :big)}
              5 -> %{acc | smp_synch: :binary.decode_unsigned(v, :big)}
              7 -> %{acc | data: v}
              _ -> acc
            end
          end)
        end)

      {:ok, asdus}
    else
      _ -> {:error, :invalid_sv_apdu}
    end
  end

  defmodule SvReceiver do
    use GenServer
    defstruct [:interface_id, :socket, :recv_pid, running: false, subscribers: []]

    def create(iface \\ nil), do: GenServer.start_link(__MODULE__, iface)
    def start_link(iface \\ nil), do: create(iface)
    def add_subscriber(pid, sub), do: GenServer.call(pid, {:add, sub})
    def start(pid), do: GenServer.call(pid, :start)
    def stop(pid), do: GenServer.call(pid, :stop)
    def is_running(pid), do: GenServer.call(pid, :is_running)
    def handle_packet(pid, pkt), do: GenServer.cast(pid, {:packet, pkt})

    @impl true
    def init(iface), do: {:ok, %__MODULE__{interface_id: iface}}

    @impl true
    def handle_call({:add, sub}, _from, s),
      do: {:reply, :ok, %{s | subscribers: s.subscribers ++ [sub]}}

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
      case ExIEC61850.SampledValues.SvSubscriber.decode_apdu(pkt) do
        {:ok, asdus} ->
          Telemetry.execute([:ex_iec61850, :sv, :receive], %{bytes: byte_size(pkt)}, %{
            asdu_count: length(asdus)
          })

          Enum.each(asdus, fn a ->
            Enum.each(s.subscribers, fn sub ->
              if (sub.sv_id == nil or sub.sv_id == a.sv_id) and is_function(sub.listener, 1),
                do: sub.listener.(a)
            end)
          end)

          {:noreply, s}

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
          with {:ok, %{ethertype: 0x88BA, payload: p}} <- Ethernet.decode_frame(raw),
               do: handle_packet(parent, p)

          __MODULE__.eth_loop(sock, parent)

        _ ->
          :ok
      end
    end
  end
end
