defmodule ExIEC61850.Mms.IsoMms.Server.MmsNamedVariableListService do
  @moduledoc "MMS server Named Variable List (DataSet) service codec."
  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}
  alias ExIEC61850.Mms.IsoMms.Common.MmsCommonMsg

  def decode_define(body) do
    with {:ok, items} <- BerDecode.decode_all(body) do
      tag0s = Enum.filter(items, &(&1.tag == 0))

      {dom, name} =
        case tag0s do
          [%{value: nb} | _] -> MmsCommonMsg.decode_object_name(nb)
          _ -> {nil, ""}
        end

      vars =
        case tag0s do
          [_, %{value: vl}] -> MmsCommonMsg.decode_variable_list(vl)
          _ -> []
        end

      %{domain: dom, name: name, variables: vars}
    else
      _ -> %{domain: nil, name: "", variables: []}
    end
  end

  def decode_get_attributes(body) do
    {dom, name} = MmsCommonMsg.decode_object_name(body)
    %{domain: dom, name: name}
  end

  def decode_delete(body) do
    case BerDecode.decode_tlv(body) do
      {:ok, %{tag: 1, value: nb}, _} ->
        {dom, name} = MmsCommonMsg.decode_object_name(nb)
        %{domain: dom, name: name}

      _ ->
        %{domain: nil, name: ""}
    end
  end

  def encode_define_response(invoke_id),
    do: MmsCommonMsg.encode_confirmed_response(invoke_id, 11, <<>>, false)

  def encode_get_attributes_response(invoke_id, del?, vars) do
    d = BerEncoder.encode_tlv(:context_specific, false, 0, BerEncoder.encode_boolean(del?))
    v = BerEncoder.encode_tlv(:context_specific, true, 1, MmsCommonMsg.encode_variable_list(vars))
    MmsCommonMsg.encode_confirmed_response(invoke_id, 12, <<d::binary, v::binary>>)
  end

  def encode_delete_response(invoke_id, matched, deleted) do
    body = <<
      BerEncoder.encode_tlv(:context_specific, false, 0, BerEncoder.encode_unsigned(matched))::binary,
      BerEncoder.encode_tlv(:context_specific, false, 1, BerEncoder.encode_unsigned(deleted))::binary
    >>

    MmsCommonMsg.encode_confirmed_response(invoke_id, 13, body)
  end
end
