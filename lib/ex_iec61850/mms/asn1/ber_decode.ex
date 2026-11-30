defmodule ExIEC61850.Mms.Asn1.BerDecode do
  @moduledoc "ASN.1 BER TLV stream decoder."

  import Bitwise
  alias ExIEC61850.Mms.Asn1.BerInteger

  @spec decode_tlv(binary()) :: {:ok, map(), binary()} | {:error, term()}
  def decode_tlv(data) when is_binary(data) do
    with {:ok, class, constructed?, tag, rest1} <- decode_tag(data),
         {:ok, len, rest2} <- decode_length(rest1) do
      case len do
        :indefinite ->
          decode_indefinite(rest2, <<>>, class, constructed?, tag)

        len when byte_size(rest2) >= len ->
          <<value::binary-size(^len), rest3::binary>> = rest2
          {:ok, %{class: class, constructed?: constructed?, tag: tag, value: value}, rest3}

        _ ->
          {:error, :incomplete_tlv}
      end
    end
  end

  @spec decode_all(binary()) :: {:ok, list(map())} | {:error, term()}
  def decode_all(bin), do: decode_all(bin, [])
  defp decode_all(<<>>, acc), do: {:ok, Enum.reverse(acc)}

  defp decode_all(bin, acc) do
    case decode_tlv(bin) do
      {:ok, tlv, rest} -> decode_all(rest, [tlv | acc])
      err -> err
    end
  end

  def decode_integer(bin), do: BerInteger.decode_signed(bin)
  def decode_unsigned(bin), do: BerInteger.decode_unsigned(bin)
  def decode_boolean(<<0, _::binary>>), do: false
  def decode_boolean(<<_, _::binary>>), do: true
  def decode_boolean(<<>>), do: false

  defp decode_indefinite(<<0x00, 0x00, rest::binary>>, acc, class, constructed?, tag),
    do: {:ok, %{class: class, constructed?: constructed?, tag: tag, value: acc}, rest}

  defp decode_indefinite(<<>>, _, _, _, _), do: {:error, :incomplete_indefinite}

  defp decode_indefinite(data, acc, class, constructed?, tag) do
    with {:ok, _elem, rest} <- decode_tlv(data) do
      consumed = byte_size(data) - byte_size(rest)
      <<chunk::binary-size(^consumed), _::binary>> = data
      decode_indefinite(rest, <<acc::binary, chunk::binary>>, class, constructed?, tag)
    end
  end

  defp decode_tag(<<first, rest::binary>>) do
    class =
      case first >>> 6 &&& 0b11 do
        0 -> :universal
        1 -> :application
        2 -> :context_specific
        3 -> :private
      end

    constructed? = (first &&& 0x20) != 0
    low = first &&& 0x1F

    if low < 31 do
      {:ok, class, constructed?, low, rest}
    else
      case decode_base128(rest, 0) do
        {:ok, tag, rest2} -> {:ok, class, constructed?, tag, rest2}
        err -> err
      end
    end
  end

  defp decode_tag(<<>>), do: {:error, :empty_tag}

  defp decode_base128(<<byte, rest::binary>>, acc) do
    new_acc = acc <<< 7 ||| (byte &&& 0x7F)
    if (byte &&& 0x80) == 0, do: {:ok, new_acc, rest}, else: decode_base128(rest, new_acc)
  end

  defp decode_base128(<<>>, _), do: {:error, :incomplete_tag}

  defp decode_length(<<0x80, rest::binary>>), do: {:ok, :indefinite, rest}
  defp decode_length(<<byte, rest::binary>>) when byte < 128, do: {:ok, byte, rest}

  defp decode_length(<<byte, rest::binary>>) do
    num = byte &&& 0x7F

    if byte_size(rest) >= num do
      <<len_bytes::binary-size(^num), rest2::binary>> = rest
      {:ok, :binary.decode_unsigned(len_bytes, :big), rest2}
    else
      {:error, :incomplete_length}
    end
  end

  defp decode_length(<<>>), do: {:error, :empty_length}
end
