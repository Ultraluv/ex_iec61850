defmodule ExIEC61850.Mms.IsoMms.Client.MmsClientGetVarAccess do
  @moduledoc "MMS client GetVariableAccessAttributes service codec."
  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}
  alias ExIEC61850.Mms.IsoMms.Common.{MmsCommonMsg, MmsTypeSpec}

  def encode_request(invoke_id, dom, item) do
    MmsCommonMsg.encode_confirmed_request(
      invoke_id,
      6,
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        0,
        MmsCommonMsg.encode_object_name(dom, item)
      )
    )
  end

  def decode_response(body) do
    with {:ok, items} <- BerDecode.decode_all(body),
         %{value: type_bytes} <- Enum.find(items, &(&1.tag == 2)),
         {:ok, tlv, _} <- BerDecode.decode_tlv(type_bytes) do
      %{type_spec: MmsTypeSpec.decode(tlv)}
    else
      _ -> %{type_spec: nil}
    end
  end
end
