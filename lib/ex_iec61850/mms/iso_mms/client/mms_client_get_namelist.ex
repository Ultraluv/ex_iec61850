defmodule ExIEC61850.Mms.IsoMms.Client.MmsClientGetNamelist do
  @moduledoc "MMS client GetNameList service request encoder and response decoder."
  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}
  alias ExIEC61850.Mms.IsoMms.Common.MmsCommonMsg

  def encode_request(invoke_id, object_class, scope, continue_after \\ nil) do
    cls =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        0,
        BerEncoder.encode_tlv(
          :context_specific,
          false,
          0,
          BerEncoder.encode_integer(object_class)
        )
      )

    scope_tlv =
      case scope do
        :vmd -> BerEncoder.encode_tlv(:context_specific, false, 0, <<>>)
        {:domain, dom} -> BerEncoder.encode_tlv(:context_specific, false, 1, dom)
      end
      |> then(&BerEncoder.encode_tlv(:context_specific, true, 1, &1))

    cont =
      if continue_after,
        do: BerEncoder.encode_tlv(:context_specific, false, 2, continue_after),
        else: <<>>

    MmsCommonMsg.encode_confirmed_request(
      invoke_id,
      1,
      <<cls::binary, scope_tlv::binary, cont::binary>>
    )
  end

  def decode_response(body) do
    with {:ok, items} <- BerDecode.decode_all(body) do
      names =
        case Enum.find(items, &(&1.tag == 0)) do
          %{value: list_bytes} ->
            {:ok, tlvs} = BerDecode.decode_all(list_bytes)
            Enum.map(tlvs, & &1.value)

          _ ->
            []
        end

      more? =
        case Enum.find(items, &(&1.tag == 1)) do
          %{value: v} -> BerDecode.decode_boolean(v)
          _ -> false
        end

      %{names: names, more_follows: more?}
    else
      _ -> %{names: [], more_follows: false}
    end
  end
end
