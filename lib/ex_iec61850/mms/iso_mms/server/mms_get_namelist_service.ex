defmodule ExIEC61850.Mms.IsoMms.Server.MmsGetNamelistService do
  @moduledoc "MMS server GetNameList service codec."
  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}
  alias ExIEC61850.Mms.IsoMms.Common.MmsCommonMsg

  def decode_request(body) do
    with {:ok, items} <- BerDecode.decode_all(body) do
      obj_class =
        case Enum.find(items, &(&1.tag == 0)) do
          %{value: b} ->
            case BerDecode.decode_tlv(b) do
              {:ok, %{value: v}, _} -> BerDecode.decode_integer(v)
              _ -> 0
            end

          _ ->
            0
        end

      scope =
        case Enum.find(items, &(&1.tag == 1)) do
          %{value: sb} ->
            case BerDecode.decode_tlv(sb) do
              {:ok, %{tag: 0}, _} -> :vmd
              {:ok, %{tag: 1, value: d}, _} -> {:domain, d}
              _ -> :vmd
            end

          _ ->
            :vmd
        end

      cont =
        case Enum.find(items, &(&1.tag == 2)) do
          %{value: v} -> v
          _ -> nil
        end

      %{object_class: obj_class, scope: scope, continue_after: cont}
    else
      _ -> %{object_class: 0, scope: :vmd, continue_after: nil}
    end
  end

  def encode_response(invoke_id, names, more?) do
    ids = IO.iodata_to_binary(Enum.map(names, &BerEncoder.encode_tlv(:universal, false, 26, &1)))
    list_tlv = BerEncoder.encode_tlv(:context_specific, true, 0, ids)

    more_tlv =
      BerEncoder.encode_tlv(:context_specific, false, 1, BerEncoder.encode_boolean(more?))

    MmsCommonMsg.encode_confirmed_response(invoke_id, 1, <<list_tlv::binary, more_tlv::binary>>)
  end
end
