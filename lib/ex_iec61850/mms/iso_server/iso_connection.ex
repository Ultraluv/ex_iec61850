defmodule ExIEC61850.Mms.IsoServer.IsoConnection do
  @moduledoc """
  Per-client ISO Server Connection handler (TPKT + COTP + Session + Presentation + ACSE).
  """

  alias ExIEC61850.Mms.IsoAcse.Acse
  alias ExIEC61850.Mms.IsoCotp.{Cotp, Tpkt}
  alias ExIEC61850.Mms.IsoPresentation
  alias ExIEC61850.Mms.IsoSession

  @spec send_mms_payload(term(), :gen_tcp | :ssl, binary()) :: :ok | {:error, term()}
  def send_mms_payload(sock, transport, mms_pdu) do
    frame =
      mms_pdu
      |> then(&IsoPresentation.encode_user_data(3, &1))
      |> IsoSession.encode_data()
      |> Cotp.encode_dt()
      |> Tpkt.encode()

    send_raw(sock, transport, frame)
  end

  @spec loop(term(), :gen_tcp | :ssl, pid(), map()) :: :ok
  def loop(sock, :ssl, iso_server_pid, callbacks) do
    receive do
      :start ->
        case :ssl.handshake(sock, 5_000) do
          {:ok, ssl_sock} ->
            send(iso_server_pid, {:iso_tls_ready, sock, ssl_sock})
            __MODULE__.recv_loop(ssl_sock, :ssl, iso_server_pid, callbacks, <<>>, <<>>, false)

          {:error, _} ->
            send(iso_server_pid, {:iso_connection_closed, sock})
            close_sock(sock, :ssl)
        end
    end
  end

  def loop(sock, transport, iso_server_pid, callbacks) do
    receive do
      :start ->
        __MODULE__.recv_loop(sock, transport, iso_server_pid, callbacks, <<>>, <<>>, false)
    end
  end

  @doc false
  def recv_loop(sock, transport, iso_server_pid, callbacks, buf, cotp_buf, associated?) do
    res = if transport == :ssl, do: :ssl.recv(sock, 0), else: :gen_tcp.recv(sock, 0)

    case res do
      {:ok, data} ->
        {rest_buf, next_cotp_buf, next_assoc?} =
          process_frames(
            sock,
            transport,
            callbacks,
            <<buf::binary, data::binary>>,
            cotp_buf,
            associated?
          )

        __MODULE__.recv_loop(
          sock,
          transport,
          iso_server_pid,
          callbacks,
          rest_buf,
          next_cotp_buf,
          next_assoc?
        )

      {:error, _} ->
        send(iso_server_pid, {:iso_connection_closed, sock})
        close_sock(sock, transport)
    end
  end

  defp process_frames(sock, transport, callbacks, buf, cotp_buf, associated?) do
    case Tpkt.decode(buf) do
      {:ok, payload, rest} ->
        {next_cotp, next_assoc?} =
          handle_tpkt(sock, transport, callbacks, payload, cotp_buf, associated?)

        process_frames(sock, transport, callbacks, rest, next_cotp, next_assoc?)

      {:more, _} ->
        {buf, cotp_buf, associated?}

      {:error, _} ->
        {<<>>, <<>>, associated?}
    end
  end

  defp handle_tpkt(sock, transport, callbacks, payload, cotp_buf, associated?) do
    case Cotp.decode(payload) do
      {:ok, %{type: :cr, src_ref: src_ref}} ->
        send_raw(sock, transport, Tpkt.encode(Cotp.encode_cc(dst_ref: src_ref, src_ref: 1)))
        {cotp_buf, associated?}

      {:ok, %{type: :dt, eot?: false, payload: chunk}} ->
        {<<cotp_buf::binary, chunk::binary>>, associated?}

      {:ok, %{type: :dt, eot?: true, payload: chunk}} ->
        spdu = <<cotp_buf::binary, chunk::binary>>

        next_assoc? =
          case IsoSession.decode(spdu) do
            {:ok, %{type: :connect, user_data: ppdu}} ->
              with {:ok, %{payload: aarq}} <- IsoPresentation.decode_user_data(ppdu),
                   {:ok, %{type: :aarq, password: pwd, mms_payload: mms_init}} <-
                     Acse.decode(aarq) do
                auth_res =
                  case callbacks[:authenticator] do
                    {mod, fun, extra} -> if apply(mod, fun, [pwd | extra]), do: 0, else: 1
                    fun when is_function(fun, 1) -> if fun.(pwd), do: 0, else: 1
                    _ -> 0
                  end

                mms_resp =
                  if auth_res == 0, do: invoke_cb(callbacks.on_associate, [mms_init]), else: <<>>

                aare = Acse.encode_aare(mms_resp, auth_res)
                resp_ppdu = IsoPresentation.encode_accept(aare)
                resp_spdu = IsoSession.encode_accept(resp_ppdu)
                send_raw(sock, transport, Tpkt.encode(Cotp.encode_dt(resp_spdu)))

                if auth_res == 0 do
                  true
                else
                  close_sock(sock, transport)
                  false
                end
              else
                _ -> associated?
              end

            {:ok, %{type: :data, user_data: ppdu}} when associated? ->
              with {:ok, %{payload: mms_bin}} <- IsoPresentation.decode_user_data(ppdu) do
                case invoke_cb(callbacks.on_message, [sock, mms_bin]) do
                  {:reply, resp_mms} -> send_mms_payload(sock, transport, resp_mms)
                  :noreply -> :ok
                end
              end

              associated?

            {:ok, %{type: :data}} ->
              close_sock(sock, transport)
              false

            _ ->
              associated?
          end

        {<<>>, next_assoc?}

      _ ->
        {cotp_buf, associated?}
    end
  end

  defp invoke_cb({mod, fun, extra}, args), do: apply(mod, fun, args ++ extra)
  defp invoke_cb(fun, args) when is_function(fun), do: apply(fun, args)

  defp send_raw(sock, :ssl, data), do: :ssl.send(sock, data)
  defp send_raw(sock, :gen_tcp, data), do: :gen_tcp.send(sock, data)
  defp close_sock(sock, :ssl), do: :ssl.close(sock)
  defp close_sock(sock, :gen_tcp), do: :gen_tcp.close(sock)
end
