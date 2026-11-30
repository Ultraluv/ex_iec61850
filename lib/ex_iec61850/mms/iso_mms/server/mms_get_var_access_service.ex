defmodule ExIEC61850.Mms.IsoMms.Server.MmsGetVarAccessService do
  @moduledoc "MMS server GetVariableAccessAttributes service codec."
  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}
  alias ExIEC61850.Mms.IsoMms.Common.{MmsCommonMsg, MmsTypeSpec}

  def decode_request(body) do
    case BerDecode.decode_tlv(body) do
      {:ok, %{tag: 0, value: nb}, _} ->
        {dom, item} = MmsCommonMsg.decode_object_name(nb)
        %{domain: dom, item: item}

      _ ->
        %{domain: nil, item: ""}
    end
  end

  def encode_response(invoke_id, %MmsTypeSpec{} = spec) do
    del = BerEncoder.encode_tlv(:context_specific, false, 0, BerEncoder.encode_boolean(false))
    td = BerEncoder.encode_tlv(:context_specific, true, 2, MmsTypeSpec.encode(spec))
    MmsCommonMsg.encode_confirmed_response(invoke_id, 6, <<del::binary, td::binary>>)
  end
end
