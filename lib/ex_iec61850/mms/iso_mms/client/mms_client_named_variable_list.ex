defmodule ExIEC61850.Mms.IsoMms.Client.MmsClientNamedVariableList do
  @moduledoc "MMS client Named Variable List (DataSet) service codec."
  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}
  alias ExIEC61850.Mms.IsoMms.Common.MmsCommonMsg

  def encode_define(invoke_id, dom, name, vars) do
    n =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        0,
        MmsCommonMsg.encode_object_name(dom, name)
      )

    v = BerEncoder.encode_tlv(:context_specific, true, 0, MmsCommonMsg.encode_variable_list(vars))
    MmsCommonMsg.encode_confirmed_request(invoke_id, 11, <<n::binary, v::binary>>)
  end

  def encode_get_attributes(invoke_id, dom, name) do
    MmsCommonMsg.encode_confirmed_request(
      invoke_id,
      12,
      MmsCommonMsg.encode_object_name(dom, name)
    )
  end

  def encode_delete(invoke_id, dom, name) do
    MmsCommonMsg.encode_confirmed_request(
      invoke_id,
      13,
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        1,
        MmsCommonMsg.encode_object_name(dom, name)
      )
    )
  end

  def decode_get_attributes_response(body) do
    with {:ok, items} <- BerDecode.decode_all(body) do
      del? =
        case Enum.find(items, &(&1.tag == 0)) do
          %{value: v} -> BerDecode.decode_boolean(v)
          _ -> false
        end

      vars =
        case Enum.find(items, &(&1.tag == 1)) do
          %{value: lb} -> MmsCommonMsg.decode_variable_list(lb)
          _ -> []
        end

      %{deletable: del?, variables: vars}
    else
      _ -> %{deletable: false, variables: []}
    end
  end
end
