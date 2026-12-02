defmodule ExIEC61850.Mms.IsoClient.IsoClientConnection do
  @moduledoc """
  ISO Client Connection layer (TCP/TLS + TPKT + COTP + Session + Presentation + ACSE).
  """

  alias ExIEC61850.Mms.IsoAcse.Acse
  alias ExIEC61850.Mms.IsoCommon.IsoConnectionParameters
  alias ExIEC61850.Mms.IsoCotp.{Cotp, Tpkt}
  alias ExIEC61850.Mms.IsoPresentation
  alias ExIEC61850.Mms.IsoSession

  defstruct [:socket, :transport, :params, buffer: <<>>, cotp_buffer: <<>>]

  @type t :: %__MODULE__{}

  @spec connect(IsoConnectionParameters.t(), binary(), non_neg_integer()) ::
          {:ok, t(), binary()} | {:error, term()}
  def connect(%IsoConnectionParameters{} = params, mms_init_req, timeout \\ 10_000) do
    case connect_with_stage(params, mms_init_req, timeout) do
      {:error, _stage, reason} -> {:error, reason}
      result -> result
    end
  end

  @doc false
  def connect_with_stage(params, mms_init_req, timeout) do
    host = String.to_charlist(params.hostname)

    with {:ok, sock} <- connect_tcp(host, params.tcp_port, params.tls_options, timeout) do
      transport = if params.tls_options, do: :ssl, else: :gen_tcp
      iso = %__MODULE__{socket: sock, transport: transport, params: params}

      case associate(iso, mms_init_req, timeout) do
        {:ok, mms_resp} ->
          {:ok, iso, mms_resp}

        {:error, reason} ->
          close(iso)
          {:error, :iso_association, reason}
      end
    end
  end

  defp connect_tcp(host, port, tls_options, timeout) do
    case :gen_tcp.connect(host, port, [:binary, active: false, packet: :raw], timeout) do
      {:ok, sock} when is_nil(tls_options) ->
        {:ok, sock}

      {:ok, sock} ->
        tls_options =
          Keyword.put_new(
            tls_options,
            :server_name_indication,
            :string.trim(host, :trailing, ~c".")
          )

        case :ssl.connect(sock, tls_options, timeout) do
          {:ok, ssl_sock} ->
            {:ok, ssl_sock}

          {:error, reason} ->
            :gen_tcp.close(sock)
            {:error, :tls, reason}
        end

      {:error, reason} ->
        {:error, :tcp, reason}
    end
  end

  defp associate(%{socket: sock, transport: transport, params: params}, mms_init_req, timeout) do
    with :ok <-
           send_raw(
             sock,
             transport,
             Tpkt.encode(
               Cotp.encode_cr(src_tsel: params.local_tsel, dst_tsel: params.remote_tsel)
             )
           ),
         {:ok, cc_payload} <- recv_tpkt(sock, transport, timeout),
         {:ok, %{type: :cc}} <- Cotp.decode(cc_payload),
         aarq = Acse.encode_aarq(mms_init_req, password: params.password),
         ppdu =
           IsoPresentation.encode_connect(aarq,
             calling_psel: params.local_psel,
             called_psel: params.remote_psel
           ),
         spdu =
           IsoSession.encode_connect(ppdu,
             calling_ssel: params.local_ssel,
             called_ssel: params.remote_ssel
           ),
         :ok <- send_raw(sock, transport, Tpkt.encode(Cotp.encode_dt(spdu))),
         {:ok, ac_tpkt} <- recv_tpkt(sock, transport, timeout),
         {:ok, %{type: :dt, payload: ac_spdu}} <- Cotp.decode(ac_tpkt),
         {:ok, %{type: :accept, user_data: ac_ppdu}} <- IsoSession.decode(ac_spdu),
         {:ok, %{payload: aare_bin}} <- IsoPresentation.decode_user_data(ac_ppdu),
         {:ok, %{type: :aare, result: result, mms_payload: mms_resp}} <- Acse.decode(aare_bin),
         :ok <- if(result == 0, do: :ok, else: {:error, :authentication_failed}),
         :ok <- set_active(sock, transport, :once) do
      {:ok, mms_resp}
    else
      {:error, _} = error -> error
      _ -> {:error, :invalid_association_response}
    end
  end

  @spec send_mms_payload(t(), binary()) :: :ok | {:error, term()}
  def send_mms_payload(%__MODULE__{socket: sock, transport: transport}, mms_pdu) do
    frame =
      mms_pdu
      |> then(&IsoPresentation.encode_user_data(3, &1))
      |> IsoSession.encode_data()
      |> Cotp.encode_dt()
      |> Tpkt.encode()

    send_raw(sock, transport, frame)
  end

  @spec feed_bytes(t(), binary()) :: {t(), list(binary())}
  def feed_bytes(%__MODULE__{} = iso, data) do
    set_active(iso.socket, iso.transport, :once)
    {tpkt_frames, rest_buf} = extract_tpkt_frames(<<iso.buffer::binary, data::binary>>, [])

    {new_cotp_buf, mms_pdus} =
      Enum.reduce(tpkt_frames, {iso.cotp_buffer, []}, fn payload, {cbuf, acc} ->
        case Cotp.decode(payload) do
          {:ok, %{type: :dt, eot?: false, payload: chunk}} ->
            {<<cbuf::binary, chunk::binary>>, acc}

          {:ok, %{type: :dt, eot?: true, payload: chunk}} ->
            spdu = <<cbuf::binary, chunk::binary>>

            with {:ok, %{type: :data, user_data: ppdu}} <- IsoSession.decode(spdu),
                 {:ok, %{payload: mms_bin}} <- IsoPresentation.decode_user_data(ppdu) do
              {<<>>, acc ++ [mms_bin]}
            else
              _ -> {<<>>, acc}
            end

          _ ->
            {cbuf, acc}
        end
      end)

    {%{iso | buffer: rest_buf, cotp_buffer: new_cotp_buf}, mms_pdus}
  end

  @spec close(t()) :: :ok
  def close(%__MODULE__{socket: nil}), do: :ok
  def close(%__MODULE__{socket: sock, transport: :ssl}), do: :ssl.close(sock)
  def close(%__MODULE__{socket: sock, transport: :gen_tcp}), do: :gen_tcp.close(sock)

  defp recv_tpkt(sock, transport, timeout, acc \\ <<>>) do
    res =
      if transport == :ssl, do: :ssl.recv(sock, 0, timeout), else: :gen_tcp.recv(sock, 0, timeout)

    case res do
      {:ok, chunk} ->
        buf = <<acc::binary, chunk::binary>>

        case Tpkt.decode(buf) do
          {:ok, payload, _} -> {:ok, payload}
          {:more, _} -> recv_tpkt(sock, transport, timeout, buf)
          err -> err
        end

      err ->
        err
    end
  end

  defp extract_tpkt_frames(buf, acc) do
    case Tpkt.decode(buf) do
      {:ok, payload, rest} -> extract_tpkt_frames(rest, [payload | acc])
      {:more, _} -> {Enum.reverse(acc), buf}
      {:error, _} -> {Enum.reverse(acc), <<>>}
    end
  end

  defp send_raw(sock, :ssl, data), do: :ssl.send(sock, data)
  defp send_raw(sock, :gen_tcp, data), do: :gen_tcp.send(sock, data)
  defp set_active(sock, :ssl, mode), do: :ssl.setopts(sock, active: mode)
  defp set_active(sock, :gen_tcp, mode), do: :inet.setopts(sock, active: mode)
end
