defmodule ExIEC61850.Mms.IsoMms.Server.MmsReadService do
  @moduledoc "MMS server Read service request decoder and response encoder."
  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}
  alias ExIEC61850.Mms.IsoMms.Common.{MmsCommonMsg, MmsValue}

  def decode_request(body) do
    with {:ok, items} <- BerDecode.decode_all(body),
         %{value: spec} <- Enum.find(items, &(&1.tag == 1)),
         {:ok, tlv, _} <- BerDecode.decode_tlv(spec) do
      case tlv do
        %{tag: 0, value: vl} ->
          %{variables: MmsCommonMsg.decode_variable_list(vl)}

        %{tag: 1, value: nb} ->
          %{variable_list_name: MmsCommonMsg.decode_object_name(nb), variables: []}

        _ ->
          %{variables: []}
      end
    else
      _ -> %{variables: []}
    end
  end

  def encode_response(invoke_id, results) do
    encoded =
      IO.iodata_to_binary(
        Enum.map(results, fn
          {:ok, %MmsValue{} = val} ->
            MmsValue.encode_ber(val)

          {:error, code} ->
            BerEncoder.encode_tlv(:context_specific, false, 0, BerEncoder.encode_integer(code))
        end)
      )

    MmsCommonMsg.encode_confirmed_response(
      invoke_id,
      4,
      BerEncoder.encode_tlv(:context_specific, true, 1, encoded)
    )
  end
end
