defmodule ExIEC61850.Mms.IsoMms.Client.MmsClientRead do
  @moduledoc "MMS client Read service request encoder and response decoder."
  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}
  alias ExIEC61850.Mms.IsoMms.Common.MmsCommonMsg

  def encode_read_variables(invoke_id, vars) do
    spec =
      BerEncoder.encode_tlv(:context_specific, true, 0, MmsCommonMsg.encode_variable_list(vars))

    with_res = BerEncoder.encode_tlv(:context_specific, false, 0, BerEncoder.encode_boolean(true))

    MmsCommonMsg.encode_confirmed_request(
      invoke_id,
      4,
      <<with_res::binary, BerEncoder.encode_tlv(:context_specific, true, 1, spec)::binary>>
    )
  end

  def encode_read_variable_list(invoke_id, dom, list_name) do
    spec =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        1,
        MmsCommonMsg.encode_object_name(dom, list_name)
      )

    with_res = BerEncoder.encode_tlv(:context_specific, false, 0, BerEncoder.encode_boolean(true))

    MmsCommonMsg.encode_confirmed_request(
      invoke_id,
      4,
      <<with_res::binary, BerEncoder.encode_tlv(:context_specific, true, 1, spec)::binary>>
    )
  end

  def decode_response(body) do
    with {:ok, items} <- BerDecode.decode_all(body),
         %{value: res_bytes} <- Enum.find(items, &(&1.tag == 1)) do
      %{results: MmsCommonMsg.decode_access_results(res_bytes)}
    else
      _ -> %{results: []}
    end
  end
end
