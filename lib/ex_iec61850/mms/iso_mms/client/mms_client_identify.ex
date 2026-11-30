defmodule ExIEC61850.Mms.IsoMms.Client.MmsClientIdentify do
  @moduledoc "MMS client Identify service codec."
  alias ExIEC61850.Mms.Asn1.BerDecode
  alias ExIEC61850.Mms.IsoMms.Common.MmsCommonMsg

  def encode_request(invoke_id),
    do: MmsCommonMsg.encode_confirmed_request(invoke_id, 2, <<>>, false)

  def decode_response(body) do
    with {:ok, items} <- BerDecode.decode_all(body) do
      %{vendor: get_str(items, 0), model: get_str(items, 1), revision: get_str(items, 2)}
    else
      _ -> %{vendor: "", model: "", revision: ""}
    end
  end

  defp get_str(items, tag) do
    case Enum.find(items, &(&1.tag == tag)) do
      %{value: v} -> v
      _ -> ""
    end
  end
end
