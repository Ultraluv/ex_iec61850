defmodule ExIEC61850.Mms.Asn1.BerInteger do
  @moduledoc "ASN.1 BER signed and unsigned integer encoder and decoder."

  import Bitwise

  @spec encode_signed(integer()) :: binary()
  def encode_signed(0), do: <<0>>

  def encode_signed(n) when n > 0 do
    bytes = :binary.encode_unsigned(n, :big)
    if (:binary.first(bytes) &&& 0x80) != 0, do: <<0, bytes::binary>>, else: bytes
  end

  def encode_signed(n) when n < 0 do
    bytes_needed = neg_bytes_needed(n, 1)
    bits = bytes_needed * 8
    <<n::signed-big-size(bits)>>
  end

  @spec encode_unsigned(non_neg_integer()) :: binary()
  def encode_unsigned(0), do: <<0>>

  def encode_unsigned(n) when n > 0 do
    bytes = :binary.encode_unsigned(n, :big)
    if (:binary.first(bytes) &&& 0x80) != 0, do: <<0, bytes::binary>>, else: bytes
  end

  @spec decode_signed(binary()) :: integer()
  def decode_signed(<<>>), do: 0

  def decode_signed(bin) when is_binary(bin) do
    bits = byte_size(bin) * 8
    <<val::signed-big-size(^bits)>> = bin
    val
  end

  @spec decode_unsigned(binary()) :: non_neg_integer()
  def decode_unsigned(<<>>), do: 0
  def decode_unsigned(bin) when is_binary(bin), do: :binary.decode_unsigned(bin, :big)

  defp neg_bytes_needed(n, bytes) do
    min_val = -(1 <<< (bytes * 8 - 1))
    if n >= min_val, do: bytes, else: neg_bytes_needed(n, bytes + 1)
  end
end
