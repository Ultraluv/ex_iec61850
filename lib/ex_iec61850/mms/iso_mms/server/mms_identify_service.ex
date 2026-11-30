defmodule ExIEC61850.Mms.IsoMms.Server.MmsIdentifyService do
  @moduledoc "MMS server Identify service codec."
  alias ExIEC61850.Mms.Asn1.BerEncoder
  alias ExIEC61850.Mms.IsoMms.Common.MmsCommonMsg

  def encode_response(invoke_id, vendor, model, revision) do
    body = <<
      BerEncoder.encode_tlv(:context_specific, false, 0, vendor)::binary,
      BerEncoder.encode_tlv(:context_specific, false, 1, model)::binary,
      BerEncoder.encode_tlv(:context_specific, false, 2, revision)::binary
    >>

    MmsCommonMsg.encode_confirmed_response(invoke_id, 2, body)
  end
end
