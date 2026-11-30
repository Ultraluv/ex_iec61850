defmodule ExIEC61850.Mms.Asn1.BerEncoder do
  @moduledoc "ASN.1 BER TLV, OID, boolean, and bit-string encoder."

  import Bitwise
  alias ExIEC61850.Mms.Asn1.BerInteger

  @type tag_class :: :universal | :application | :context_specific | :private

  @spec encode_tlv(tag_class(), boolean(), non_neg_integer(), binary()) :: binary()
  def encode_tlv(class, constructed?, tag_number, value) when is_binary(value) do
    <<encode_tag(class, constructed?, tag_number)::binary,
      encode_length(byte_size(value))::binary, value::binary>>
  end

  @spec encode_tag(tag_class(), boolean(), non_neg_integer()) :: binary()
  def encode_tag(class, constructed?, tag_number) do
    class_bits =
      case class do
        :universal -> 0b00
        :application -> 0b01
        :context_specific -> 0b10
        :private -> 0b11
      end

    prefix = class_bits <<< 6 ||| if(constructed?, do: 1, else: 0) <<< 5

    if tag_number < 31,
      do: <<prefix ||| tag_number>>,
      else: <<prefix ||| 0x1F, encode_base128(tag_number)::binary>>
  end

  @spec encode_length(non_neg_integer()) :: binary()
  def encode_length(len) when len < 128, do: <<len>>

  def encode_length(len) do
    bytes = :binary.encode_unsigned(len, :big)
    <<0x80 ||| byte_size(bytes), bytes::binary>>
  end

  def encode_integer(n), do: BerInteger.encode_signed(n)
  def encode_unsigned(n), do: BerInteger.encode_unsigned(n)
  def encode_boolean(true), do: <<0xFF>>
  def encode_boolean(false), do: <<0x00>>

  @spec encode_oid(list(non_neg_integer())) :: binary()
  def encode_oid([first, second | rest]) do
    <<first * 40 + second, Enum.map_join(rest, &encode_base128/1)::binary>>
  end

  defp encode_base128(n) when n < 128, do: <<n>>
  defp encode_base128(n), do: encode_base128_acc(n, <<>>, true)
  defp encode_base128_acc(0, acc, _last?), do: acc

  defp encode_base128_acc(n, acc, last?) do
    byte = (n &&& 0x7F) ||| if(last?, do: 0, else: 0x80)
    encode_base128_acc(n >>> 7, <<byte, acc::binary>>, false)
  end
end
