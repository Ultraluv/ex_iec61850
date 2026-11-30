defmodule ExIEC61850.Mms.IsoMms.Server.MmsJournalService do
  @moduledoc "MMS server ReadJournal service codec."
  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}
  alias ExIEC61850.Mms.IsoMms.Common.{MmsCommonMsg, MmsValue}

  def decode_request(body) do
    with {:ok, items} <- BerDecode.decode_all(body) do
      {dom, log_name} =
        case Enum.find(items, &(&1.tag == 0)) do
          %{value: nb} -> MmsCommonMsg.decode_object_name(nb)
          _ -> {nil, ""}
        end

      start_ms = extract_bt(items, 1)
      end_ms = extract_bt(items, 2)

      after_id =
        case Enum.find(items, &(&1.tag == 4)) do
          %{value: v} ->
            case BerDecode.decode_tlv(v) do
              {:ok, %{value: eid}, _} -> :binary.decode_unsigned(eid, :big)
              _ -> nil
            end

          _ ->
            nil
        end

      %{
        domain: dom,
        log_name: log_name,
        start_time_ms: start_ms,
        end_time_ms: end_ms,
        after_entry_id: after_id
      }
    else
      _ -> %{domain: nil, log_name: ""}
    end
  end

  def encode_response(invoke_id, entries, more? \\ false) do
    et =
      IO.iodata_to_binary(
        Enum.map(entries, fn entry ->
          eid =
            BerEncoder.encode_tlv(
              :context_specific,
              false,
              0,
              <<entry.entry_id::unsigned-big-64>>
            )

          ts =
            BerEncoder.encode_tlv(
              :context_specific,
              false,
              1,
              <<entry.timestamp::unsigned-big-64>>
            )

          vars =
            IO.iodata_to_binary(
              Enum.map(entry.data, fn d ->
                t = BerEncoder.encode_tlv(:context_specific, false, 0, d.data_ref)

                v =
                  BerEncoder.encode_tlv(:context_specific, true, 1, MmsValue.encode_ber(d.value))

                r =
                  BerEncoder.encode_tlv(
                    :context_specific,
                    false,
                    2,
                    <<d.reason_code::unsigned-8>>
                  )

                BerEncoder.encode_tlv(:universal, true, 16, <<t::binary, v::binary, r::binary>>)
              end)
            )

          BerEncoder.encode_tlv(
            :universal,
            true,
            16,
            <<eid::binary, ts::binary,
              BerEncoder.encode_tlv(:context_specific, true, 2, vars)::binary>>
          )
        end)
      )

    l = BerEncoder.encode_tlv(:context_specific, true, 0, et)
    m = BerEncoder.encode_tlv(:context_specific, false, 1, BerEncoder.encode_boolean(more?))
    MmsCommonMsg.encode_confirmed_response(invoke_id, 65, <<l::binary, m::binary>>)
  end

  defp extract_bt(items, tag) do
    case Enum.find(items, &(&1.tag == tag)) do
      %{value: v} ->
        with {:ok, %{value: bt}, _} <- BerDecode.decode_tlv(v),
             {:ok, %MmsValue{type: :binary_time, value: ms}, _} <- MmsValue.decode_ber(bt) do
          ms
        else
          _ -> nil
        end

      _ ->
        nil
    end
  end
end
