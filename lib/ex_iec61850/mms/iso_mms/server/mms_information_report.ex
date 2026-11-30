defmodule ExIEC61850.Mms.IsoMms.Server.MmsInformationReport do
  @moduledoc "MMS server unconfirmed InformationReport encoder."
  alias ExIEC61850.Mms.Asn1.BerEncoder
  alias ExIEC61850.Mms.IsoMms.Common.{MmsCommonMsg, MmsValue}

  def encode(var_list_name, values) do
    access_spec =
      if var_list_name do
        {dom, item} =
          case String.split(var_list_name, "/", parts: 2) do
            [d, i] -> {d, i}
            [i] -> {nil, i}
          end

        BerEncoder.encode_tlv(
          :context_specific,
          true,
          1,
          MmsCommonMsg.encode_object_name(dom, item)
        )
      else
        BerEncoder.encode_tlv(:context_specific, true, 0, <<>>)
      end

    results_tlv =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        0,
        IO.iodata_to_binary(Enum.map(values, &MmsValue.encode_ber/1))
      )

    info_rpt =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        0,
        <<access_spec::binary, results_tlv::binary>>
      )

    BerEncoder.encode_tlv(:context_specific, true, 3, info_rpt)
  end
end
