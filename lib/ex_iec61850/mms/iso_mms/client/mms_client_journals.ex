defmodule ExIEC61850.Mms.IsoMms.Client.MmsClientJournals do
  @moduledoc "MMS client ReadJournal service codec."
  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}
  alias ExIEC61850.Mms.IsoMms.Common.{MmsCommonMsg, MmsValue}

  def encode_read_journal(invoke_id, dom, log_name, opts \\ %{}) do
    jname =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        0,
        MmsCommonMsg.encode_object_name(dom, log_name)
      )

    r_start =
      case Map.get(opts, :start_time_ms) do
        nil ->
          <<>>

        ms ->
          BerEncoder.encode_tlv(
            :context_specific,
            true,
            1,
            BerEncoder.encode_tlv(
              :context_specific,
              false,
              0,
              MmsValue.encode_ber(MmsValue.new_binary_time(ms))
            )
          )
      end

    r_stop =
      case Map.get(opts, :end_time_ms) do
        nil ->
          <<>>

        ms ->
          BerEncoder.encode_tlv(
            :context_specific,
            true,
            2,
            BerEncoder.encode_tlv(
              :context_specific,
              false,
              0,
              MmsValue.encode_ber(MmsValue.new_binary_time(ms))
            )
          )
      end

    after_s =
      case Map.get(opts, :after_entry_id) do
        nil ->
          <<>>

        eid ->
          BerEncoder.encode_tlv(
            :context_specific,
            true,
            4,
            BerEncoder.encode_tlv(:context_specific, false, 1, eid)
          )
      end

    MmsCommonMsg.encode_confirmed_request(
      invoke_id,
      65,
      <<jname::binary, r_start::binary, r_stop::binary, after_s::binary>>
    )
  end

  def decode_read_journal(body) do
    with {:ok, items} <- BerDecode.decode_all(body) do
      entries =
        case Enum.find(items, &(&1.tag == 0)) do
          %{value: lb} ->
            {:ok, seqs} = BerDecode.decode_all(lb)

            Enum.map(seqs, fn %{value: sb} ->
              {:ok, fields} = BerDecode.decode_all(sb)

              eid =
                case Enum.find(fields, &(&1.tag == 0)) do
                  %{value: v} -> :binary.decode_unsigned(v, :big)
                  _ -> 0
                end

              ts =
                case Enum.find(fields, &(&1.tag == 1)) do
                  %{value: v} -> :binary.decode_unsigned(v, :big)
                  _ -> 0
                end

              data =
                case Enum.find(fields, &(&1.tag == 2)) do
                  %{value: db} ->
                    {:ok, vseqs} = BerDecode.decode_all(db)

                    Enum.map(vseqs, fn %{value: vb} ->
                      {:ok, vf} = BerDecode.decode_all(vb)

                      ref =
                        case Enum.find(vf, &(&1.tag == 0)) do
                          %{value: r} -> r
                          _ -> ""
                        end

                      val =
                        case Enum.find(vf, &(&1.tag == 1)) do
                          %{value: b} ->
                            case MmsValue.decode_ber(b) do
                              {:ok, v, _} -> v
                              _ -> nil
                            end

                          _ ->
                            nil
                        end

                      rc =
                        case Enum.find(vf, &(&1.tag == 2)) do
                          %{value: <<r>>} -> r
                          _ -> 0
                        end

                      %{data_ref: ref, value: val, reason_code: rc}
                    end)

                  _ ->
                    []
                end

              %{entry_id: eid, timestamp: ts, data: data}
            end)

          _ ->
            []
        end

      more? =
        case Enum.find(items, &(&1.tag == 1)) do
          %{value: v} -> BerDecode.decode_boolean(v)
          _ -> false
        end

      %{entries: entries, more_follows: more?}
    end
  end
end
