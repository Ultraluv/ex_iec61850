defmodule ExIEC61850.Mms.IsoMms.Server.MmsStatusService do
  @moduledoc "MMS server Status service codec."
  alias ExIEC61850.Mms.Asn1.BerEncoder
  alias ExIEC61850.Mms.IsoMms.Common.MmsCommonMsg

  def encode_response(invoke_id, logical_status \\ 0, physical_status \\ 0) do
    body = <<
      BerEncoder.encode_tlv(
        :context_specific,
        false,
        0,
        BerEncoder.encode_integer(logical_status)
      )::binary,
      BerEncoder.encode_tlv(
        :context_specific,
        false,
        1,
        BerEncoder.encode_integer(physical_status)
      )::binary
    >>

    MmsCommonMsg.encode_confirmed_response(invoke_id, 0, body)
  end
end
