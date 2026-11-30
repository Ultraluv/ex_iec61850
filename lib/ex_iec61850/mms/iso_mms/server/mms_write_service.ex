defmodule ExIEC61850.Mms.IsoMms.Server.MmsWriteService do
  @moduledoc "MMS server Write service request decoder and response encoder."
  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}
  alias ExIEC61850.Mms.IsoMms.Common.{MmsCommonMsg, MmsValue}

  def decode_request(body) do
    with {:ok, items} <- BerDecode.decode_all(body) do
      tag0s = Enum.filter(items, &(&1.tag == 0 and &1.constructed?))

      vars =
        case tag0s do
          [%{value: vl} | _] -> MmsCommonMsg.decode_variable_list(vl)
          _ -> []
        end

      vals =
        case tag0s do
          [_, %{value: db}] -> decode_values(db, [])
          _ -> []
        end

      %{variables: vars, values: vals}
    else
      _ -> %{variables: [], values: []}
    end
  end

  def encode_response(invoke_id, results) do
    encoded =
      IO.iodata_to_binary(
        Enum.map(results, fn
          :ok ->
            BerEncoder.encode_tlv(:context_specific, false, 1, <<>>)

          {:error, code} ->
            BerEncoder.encode_tlv(:context_specific, false, 0, BerEncoder.encode_integer(code))
        end)
      )

    MmsCommonMsg.encode_confirmed_response(invoke_id, 5, encoded)
  end

  defp decode_values(<<>>, acc), do: Enum.reverse(acc)

  defp decode_values(bin, acc) do
    case MmsValue.decode_ber(bin) do
      {:ok, v, rest} -> decode_values(rest, [v | acc])
      _ -> Enum.reverse(acc)
    end
  end
end
