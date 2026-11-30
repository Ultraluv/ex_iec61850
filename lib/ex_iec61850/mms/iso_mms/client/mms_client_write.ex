defmodule ExIEC61850.Mms.IsoMms.Client.MmsClientWrite do
  @moduledoc "MMS client Write service request encoder and response decoder."
  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}
  alias ExIEC61850.Mms.IsoMms.Common.{MmsCommonMsg, MmsValue}

  def encode_write_variables(invoke_id, vars, values) do
    spec =
      BerEncoder.encode_tlv(:context_specific, true, 0, MmsCommonMsg.encode_variable_list(vars))

    data =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        0,
        IO.iodata_to_binary(Enum.map(values, &MmsValue.encode_ber/1))
      )

    MmsCommonMsg.encode_confirmed_request(invoke_id, 5, <<spec::binary, data::binary>>)
  end

  def decode_response(body) do
    with {:ok, items} <- BerDecode.decode_all(body) do
      %{
        results:
          Enum.map(items, fn
            %{tag: 1} -> :ok
            %{tag: 0, value: v} -> {:error, BerDecode.decode_integer(v)}
          end)
      }
    else
      _ -> %{results: []}
    end
  end
end
