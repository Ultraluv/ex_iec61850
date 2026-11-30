defmodule ExIEC61850.RSession.RSession do
  @moduledoc "IEC 61850-90-5 R-Session UDP session protocol for R-GOOSE and R-SV."

  use GenServer
  alias ExIEC61850.RSession.RSessionCrypto
  alias ExIEC61850.Telemetry

  defmodule PayloadElement do
    defstruct simulation: false, app_id: 0x1000, payload_type: 0x81, payload: <<>>
  end

  defstruct [
    :socket,
    :local_address,
    :remote_address,
    :message_handler,
    local_port: 102,
    remote_port: 102,
    sec_algo: :none,
    sig_algo: :none,
    keys: %{},
    spdu_number: 0,
    running: false
  ]

  def create(opts \\ []), do: GenServer.start_link(__MODULE__, opts, Keyword.take(opts, [:name]))
  def start_link(opts \\ []), do: create(opts)
  def set_security(p, sec, sig), do: GenServer.call(p, {:sec, sec, sig})
  def set_local_address(p, a, port \\ 102), do: GenServer.call(p, {:local, a, port})
  def set_remote_address(p, a, port \\ 102), do: GenServer.call(p, {:remote, a, port})
  def add_key(p, id, k), do: GenServer.call(p, {:key, id, k})
  def set_message_handler(p, f), do: GenServer.call(p, {:handler, f})
  def start(p), do: GenServer.call(p, :start)
  def stop(p), do: GenServer.call(p, :stop)
  def send_message(p, els, kid \\ 0), do: GenServer.call(p, {:send, els, kid})

  def encode_spdu(elements, spdu_num, sec \\ :none, sig \\ :none, key_id \\ 0, key \\ nil) do
    pbin =
      IO.iodata_to_binary(
        Enum.map(elements, fn %PayloadElement{} = e ->
          <<e.payload_type, if(e.simulation, do: 1, else: 0), e.app_id::16,
            byte_size(e.payload) + 2::16, e.payload::binary>>
        end)
      )

    {enc, iv} = RSessionCrypto.encrypt(sec, key, <<byte_size(pbin)::32, pbin::binary>>)

    hdr =
      <<spdu_num::32, System.os_time(:second)::32, 3600::32, sec_id(sec)::8, sig_id(sig)::8,
        key_id::32, iv::binary>>

    body =
      <<0xA0, byte_size(hdr) + byte_size(enc), 0x80, byte_size(hdr), hdr::binary, enc::binary>>

    <<0x01, 0x40, body::binary, RSessionCrypto.sign(sig, key, body)::binary>>
  end

  def decode_spdu(data, keys \\ %{})

  def decode_spdu(<<0x01, 0x40, 0xA0, tl, 0x80, hl, hdr::binary-size(hl), rest::binary>>, keys)
      when hl == 30 do
    <<spdu_num::32, _ts::32, _tn::32, sec::8, sig::8, kid::32, iv::binary-size(12)>> = hdr
    slen = sig_len(sig)
    elen = byte_size(rest) - slen

    if elen < 0 do
      {:error, :invalid_r_session_message}
    else
      <<enc::binary-size(^elen), recv_sig::binary-size(^slen)>> = rest
      key = Map.get(keys, kid)
      body = <<0xA0, tl, 0x80, hl, hdr::binary, enc::binary>>

      with :ok <- verify_sig(sig, key, body, recv_sig),
           {:ok, ud} <- RSessionCrypto.decrypt(sec, key, iv, enc),
           <<plen::32, pbin::binary-size(plen), _::binary>> <- ud,
           {:ok, els} <- decode_els(pbin, []) do
        {:ok, %{spdu_number: spdu_num, key_id: kid, elements: els}}
      else
        {:error, _} = err -> err
        _ -> {:error, :invalid_r_session_payload}
      end
    end
  end

  def decode_spdu(_, _), do: {:error, :invalid_r_session_message}

  defp verify_sig(0, _key, _body, <<>>), do: :ok

  defp verify_sig(sig, key, body, recv_sig) when is_binary(key) do
    expected = RSessionCrypto.sign(sig_atom(sig), key, body)

    if byte_size(expected) == byte_size(recv_sig) and :crypto.hash_equals(expected, recv_sig) do
      :ok
    else
      {:error, :invalid_signature}
    end
  end

  defp verify_sig(_, _, _, _), do: {:error, :invalid_signature}

  defp decode_els(<<>>, acc), do: {:ok, Enum.reverse(acc)}

  defp decode_els(<<pt, sim, aid::16, plen::16, rest::binary>>, acc)
       when plen >= 2 and byte_size(rest) >= plen - 2 do
    dlen = plen - 2
    <<p::binary-size(^dlen), tail::binary>> = rest

    decode_els(tail, [
      %PayloadElement{payload_type: pt, simulation: sim != 0, app_id: aid, payload: p} | acc
    ])
  end

  defp decode_els(_, _), do: {:error, :invalid_r_session_payload}

  @impl true
  def init(opts),
    do:
      {:ok,
       %__MODULE__{
         local_port: Keyword.get(opts, :local_port, 102),
         remote_address: Keyword.get(opts, :remote_address),
         remote_port: Keyword.get(opts, :remote_port, 102)
       }}

  @impl true
  def handle_call({:sec, sec, sig}, _f, s), do: {:reply, :ok, %{s | sec_algo: sec, sig_algo: sig}}

  def handle_call({:local, a, p}, _f, s),
    do: {:reply, :ok, %{s | local_address: a, local_port: p}}

  def handle_call({:remote, a, p}, _f, s),
    do: {:reply, :ok, %{s | remote_address: a, remote_port: p}}

  def handle_call({:key, id, k}, _f, s), do: {:reply, :ok, %{s | keys: Map.put(s.keys, id, k)}}
  def handle_call({:handler, f}, _f, s), do: {:reply, :ok, %{s | message_handler: f}}

  def handle_call(:start, _f, s),
    do:
      case(:gen_udp.open(s.local_port, [:binary, active: true, reuseaddr: true]),
        do: (
          {:ok, sock} -> {:reply, :ok, %{s | socket: sock, running: true}}
          e -> {:reply, e, s}
        )
      )

  def handle_call(:stop, _f, s),
    do:
      (
        if s.socket, do: :gen_udp.close(s.socket)
        {:reply, :ok, %{s | socket: nil, running: false}}
      )

  def handle_call({:send, _, _}, _f, %{socket: nil} = s), do: {:reply, {:error, :no_socket}, s}

  def handle_call({:send, els, kid}, _f, s) do
    spdu = encode_spdu(els, s.spdu_number, s.sec_algo, s.sig_algo, kid, Map.get(s.keys, kid))
    {:ok, ip} = :inet.parse_address(String.to_charlist(s.remote_address || "127.0.0.1"))

    case :gen_udp.send(s.socket, ip, s.remote_port, spdu) do
      :ok ->
        Telemetry.execute([:ex_iec61850, :r_session, :sent], %{bytes: byte_size(spdu)}, %{
          spdu_number: s.spdu_number
        })

        {:reply, :ok, %{s | spdu_number: s.spdu_number + 1}}

      e ->
        {:reply, e, s}
    end
  end

  @impl true
  def handle_info({:udp, sock, _, _, data}, %{socket: sock} = s) do
    with {:ok, dec} <- decode_spdu(data, s.keys) do
      Telemetry.execute([:ex_iec61850, :r_session, :received], %{bytes: byte_size(data)}, %{
        spdu_number: dec.spdu_number
      })

      if is_function(s.message_handler, 1), do: s.message_handler.(dec)
    end

    {:noreply, s}
  end

  @impl true
  def code_change(_old_vsn, state, _extra), do: {:ok, state}

  defp sec_id(:none), do: 0
  defp sec_id(:aes_128_gcm), do: 1
  defp sec_id(:aes_256_gcm), do: 2
  defp sig_id(:none), do: 0
  defp sig_id(:hmac_sha256_80), do: 1
  defp sig_id(:hmac_sha256_128), do: 2
  defp sig_id(:hmac_sha256_256), do: 3
  defp sig_len(1), do: 10
  defp sig_len(2), do: 16
  defp sig_len(3), do: 32
  defp sig_len(_), do: 0

  defp sig_atom(1), do: :hmac_sha256_80
  defp sig_atom(2), do: :hmac_sha256_128
  defp sig_atom(3), do: :hmac_sha256_256
  defp sig_atom(_), do: :none
end
