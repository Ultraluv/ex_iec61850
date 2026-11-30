defmodule ExIEC61850.Mms.IsoCotp.Tpkt do
  @moduledoc "RFC 1006 TPKT TCP framing encoder and decoder."

  @tpkt_version 3

  @spec encode(binary()) :: binary()
  def encode(payload) when is_binary(payload) do
    <<@tpkt_version, 0, byte_size(payload) + 4::unsigned-big-16, payload::binary>>
  end

  @spec decode(binary()) ::
          {:ok, binary(), binary()} | {:more, non_neg_integer()} | {:error, term()}
  def decode(<<@tpkt_version, _res, total_len::unsigned-big-16, rest::binary>>)
      when total_len >= 4 do
    plen = total_len - 4

    if byte_size(rest) >= plen do
      <<payload::binary-size(^plen), rem_bytes::binary>> = rest
      {:ok, payload, rem_bytes}
    else
      {:more, plen - byte_size(rest)}
    end
  end

  def decode(data) when byte_size(data) < 4, do: {:more, 4 - byte_size(data)}
  def decode(_), do: {:error, :invalid_tpkt_header}
end
