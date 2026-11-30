defmodule ExIEC61850.Mms.IsoMms.Client.MmsClientFiles do
  @moduledoc "MMS client file transfer and directory service codec."
  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}
  alias ExIEC61850.Mms.IsoMms.Common.MmsCommonMsg

  def encode_file_open(invoke_id, filename, pos \\ 0) do
    f =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        0,
        BerEncoder.encode_tlv(:universal, false, 25, filename)
      )

    p = BerEncoder.encode_tlv(:context_specific, false, 1, BerEncoder.encode_unsigned(pos))
    MmsCommonMsg.encode_confirmed_request(invoke_id, 72, <<f::binary, p::binary>>)
  end

  def encode_file_read(invoke_id, frsm_id),
    do:
      MmsCommonMsg.encode_confirmed_request(
        invoke_id,
        73,
        BerEncoder.encode_integer(frsm_id),
        false
      )

  def encode_file_close(invoke_id, frsm_id),
    do:
      MmsCommonMsg.encode_confirmed_request(
        invoke_id,
        74,
        BerEncoder.encode_integer(frsm_id),
        false
      )

  def encode_file_delete(invoke_id, filename),
    do:
      MmsCommonMsg.encode_confirmed_request(
        invoke_id,
        76,
        BerEncoder.encode_tlv(:universal, false, 25, filename)
      )

  def encode_file_directory(invoke_id, path \\ ""),
    do:
      MmsCommonMsg.encode_confirmed_request(
        invoke_id,
        77,
        BerEncoder.encode_tlv(
          :context_specific,
          true,
          0,
          BerEncoder.encode_tlv(:universal, false, 25, path)
        )
      )

  def encode_obtain_file(invoke_id, src, dst) do
    s =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        1,
        BerEncoder.encode_tlv(:universal, false, 25, src)
      )

    d =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        2,
        BerEncoder.encode_tlv(:universal, false, 25, dst)
      )

    MmsCommonMsg.encode_confirmed_request(invoke_id, 46, <<s::binary, d::binary>>)
  end

  def decode_file_open(body) do
    with {:ok, items} <- BerDecode.decode_all(body) do
      id =
        case Enum.find(items, &(&1.tag == 0)) do
          %{value: v} -> BerDecode.decode_integer(v)
          _ -> 0
        end

      size =
        case Enum.find(items, &(&1.tag == 1)) do
          %{value: a} ->
            case BerDecode.decode_tlv(a) do
              {:ok, %{value: s}, _} -> BerDecode.decode_unsigned(s)
              _ -> 0
            end

          _ ->
            0
        end

      %{frsm_id: id, file_size: size}
    end
  end

  def decode_file_read(body) do
    with {:ok, items} <- BerDecode.decode_all(body) do
      data =
        case Enum.find(items, &(&1.tag == 0)) do
          %{value: v} -> v
          _ -> <<>>
        end

      more? =
        case Enum.find(items, &(&1.tag == 1)) do
          %{value: v} -> BerDecode.decode_boolean(v)
          _ -> false
        end

      %{data: data, more_follows: more?}
    end
  end

  def decode_file_directory(body) do
    with {:ok, items} <- BerDecode.decode_all(body) do
      entries =
        case Enum.find(items, &(&1.tag == 0)) do
          %{value: lb} ->
            {:ok, seqs} = BerDecode.decode_all(lb)

            Enum.map(seqs, fn %{value: sb} ->
              {:ok, fields} = BerDecode.decode_all(sb)

              name =
                case Enum.find(fields, &(&1.tag == 0)) do
                  %{value: inner} ->
                    case BerDecode.decode_tlv(inner) do
                      {:ok, %{value: n}, _} -> n
                      _ -> inner
                    end

                  _ ->
                    ""
                end

              size =
                case Enum.find(fields, &(&1.tag == 1)) do
                  %{value: inner} ->
                    case BerDecode.decode_tlv(inner) do
                      {:ok, %{value: s}, _} -> BerDecode.decode_unsigned(s)
                      _ -> 0
                    end

                  _ ->
                    0
                end

              %{name: name, size: size}
            end)

          _ ->
            []
        end

      more? =
        case Enum.find(items, &(&1.tag == 1)) do
          %{value: v} -> BerDecode.decode_boolean(v)
          _ -> false
        end

      %{entries: entries, more_follows: more?}
    end
  end
end
