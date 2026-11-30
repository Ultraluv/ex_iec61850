defmodule ExIEC61850.Mms.IsoMms.Client.MmsClientInitiate do
  @moduledoc "MMS client Initiate request encoder and response decoder."
  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}

  def encode_request(opts \\ []) do
    max_pdu = Keyword.get(opts, :max_pdu_size, 65_000)
    max_calling = Keyword.get(opts, :max_serv_outstanding_calling, 5)
    max_called = Keyword.get(opts, :max_serv_outstanding_called, 5)
    nest = Keyword.get(opts, :data_structure_nesting_level, 10)

    detail =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        4,
        <<BerEncoder.encode_tlv(:context_specific, false, 0, BerEncoder.encode_integer(1))::binary,
          BerEncoder.encode_tlv(:context_specific, false, 1, <<0x05, 0xF1, 0x00>>)::binary,
          BerEncoder.encode_tlv(
            :context_specific,
            false,
            2,
            <<0x0B, 0xEE, 0x1C, 0x00, 0x00, 0x04, 0x08, 0x00, 0x00, 0x79, 0xEF, 0x18>>
          )::binary>>
      )

    body = <<
      BerEncoder.encode_tlv(:context_specific, false, 0, BerEncoder.encode_integer(max_pdu))::binary,
      BerEncoder.encode_tlv(:context_specific, false, 1, BerEncoder.encode_integer(max_calling))::binary,
      BerEncoder.encode_tlv(:context_specific, false, 2, BerEncoder.encode_integer(max_called))::binary,
      BerEncoder.encode_tlv(:context_specific, false, 3, BerEncoder.encode_integer(nest))::binary,
      detail::binary
    >>

    BerEncoder.encode_tlv(:context_specific, true, 8, body)
  end

  def decode_response(bin) do
    case BerDecode.decode_tlv(bin) do
      {:ok, %{class: :context_specific, tag: 9}, _} -> {:ok, :initiate_response}
      {:ok, %{class: :context_specific, tag: 10}, _} -> {:error, :initiate_error}
      _ -> {:error, :invalid_initiate_response}
    end
  end
end
