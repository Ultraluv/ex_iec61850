defmodule ExIEC61850.IEC61850.Client.ClientReport do
  @moduledoc "IEC 61850 client report parser and data structure."

  import Bitwise

  alias ExIEC61850.IEC61850.Common.ReportOptions
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue

  defstruct [
    :rcb_reference,
    :rpt_id,
    :data_set_name,
    :entry_id,
    :timestamp,
    seq_num: 0,
    sub_seq_num: 0,
    more_segments_follow: false,
    conf_rev: 0,
    buf_ovfl: false,
    data_set_values: [],
    indexed_values: nil
  ]

  @type t :: %__MODULE__{}

  def from_mms_values(rcb_ref, [
        %MmsValue{type: :visible_string, value: rpt_id},
        %MmsValue{type: :bit_string, value: options} | rest
      ]) do
    report = %__MODULE__{rcb_reference: rcb_ref, rpt_id: rpt_id, data_set_values: rest}
    parse_payload(report, options, rest)
  end

  def from_mms_values(rcb_ref, values),
    do: %__MODULE__{rcb_reference: rcb_ref, data_set_values: values}

  defp parse_payload(report, options, rest) do
    headers = [
      {ReportOptions.seq_num(), :seq_num, :unsigned},
      {ReportOptions.time_stamp(), :timestamp, :binary_time},
      {ReportOptions.data_set(), :data_set_name, :visible_string},
      {ReportOptions.buffer_overflow(), :buf_ovfl, :boolean},
      {ReportOptions.entry_id(), :entry_id, :octet_string},
      {ReportOptions.conf_rev(), :conf_rev, :unsigned},
      {ReportOptions.segmentation(), :sub_seq_num, :unsigned},
      {ReportOptions.segmentation(), :more_segments_follow, :boolean}
    ]

    with {:ok, parsed, [%MmsValue{type: :bit_string, value: mask, bit_size: size} | tail]} <-
           read_headers(report, options, headers, rest) do
      indices = Enum.filter(0..(size - 1)//1, &((mask &&& 1 <<< &1) != 0))
      count = length(indices)
      references = if (options &&& ReportOptions.data_reference()) != 0, do: count, else: 0
      reasons = if (options &&& ReportOptions.reason_for_inclusion()) != 0, do: count, else: 0

      if length(tail) == references + count + reasons do
        %{parsed | indexed_values: Enum.zip(indices, Enum.slice(tail, references, count))}
      else
        parsed
      end
    else
      _ -> report
    end
  end

  defp read_headers(report, _options, [], values), do: {:ok, report, values}

  defp read_headers(report, options, [{flag, key, type} | headers], values) do
    if (options &&& flag) == 0 do
      read_headers(report, options, headers, values)
    else
      case values do
        [%MmsValue{type: ^type, value: value} | rest] ->
          read_headers(Map.put(report, key, value), options, headers, rest)

        _ ->
          :error
      end
    end
  end

  @doc false
  def telemetry_fields(%__MODULE__{indexed_values: nil}, _values),
    do: {%{count: 1}, %{result: :malformed_payload}}

  def telemetry_fields(%__MODULE__{} = report, [_, %MmsValue{value: options} | _]) do
    fields = [
      {ReportOptions.seq_num(), :seq_num},
      {ReportOptions.entry_id(), :entry_id},
      {ReportOptions.conf_rev(), :conf_rev},
      {ReportOptions.segmentation(), :sub_seq_num},
      {ReportOptions.segmentation(), :more_segments_follow},
      {ReportOptions.buffer_overflow(), :buf_ovfl}
    ]

    metadata =
      for {flag, field} <- fields, (options &&& flag) != 0, into: %{result: :ok} do
        {field, Map.fetch!(report, field)}
      end

    failures = Enum.count(report.indexed_values, &match?({_index, {:error, _}}, &1))

    {%{count: 1, member_count: length(report.indexed_values), member_failure_count: failures},
     metadata}
  end

  def get_rpt_id(%__MODULE__{rpt_id: id}), do: id
  def get_data_set_values(%__MODULE__{data_set_values: v}), do: v
end
