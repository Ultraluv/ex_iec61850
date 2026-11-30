defmodule ExIEC61850.Mms.IsoMms.Client.MmsClientStatus do
  @moduledoc "MMS client Status service codec."
  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}
  alias ExIEC61850.Mms.IsoMms.Common.MmsCommonMsg

  def encode_request(invoke_id, ext? \\ false),
    do:
      MmsCommonMsg.encode_confirmed_request(invoke_id, 0, BerEncoder.encode_boolean(ext?), false)

  def decode_response(body) do
    with {:ok, items} <- BerDecode.decode_all(body) do
      ls =
        case Enum.find(items, &(&1.tag == 0)) do
          %{value: v} -> BerDecode.decode_integer(v)
          _ -> 0
        end

      ps =
        case Enum.find(items, &(&1.tag == 1)) do
          %{value: v} -> BerDecode.decode_integer(v)
          _ -> 0
        end

      %{vmd_logical_status: ls, vmd_physical_status: ps}
    else
      _ -> %{vmd_logical_status: 0, vmd_physical_status: 0}
    end
  end
end
