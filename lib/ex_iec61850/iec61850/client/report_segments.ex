defmodule ExIEC61850.IEC61850.Client.ReportSegments do
  @moduledoc """
  Bounded IEC 61850 BRCB/URCB segmented report reassembly state machine.

  Enforces identity consistency across segments, strict sub-sequence ordering,
  idempotent handling of identical duplicate segments, member index overlap detection,
  bounded memory/segment/member limits, and assembly deadline expiration.
  """

  alias ExIEC61850.IEC61850.Client.ClientReport

  @default_max_segments 64
  @default_max_members 4096
  @default_max_bytes 262_144
  @default_timeout_ms 5_000

  @type limits :: %{
          max_segments: pos_integer(),
          max_members: pos_integer(),
          max_bytes: pos_integer(),
          timeout_ms: pos_integer(),
          member_count: pos_integer() | nil
        }

  @type assembly :: %{
          ref: reference(),
          identity: tuple(),
          entry_id: binary(),
          next: non_neg_integer(),
          segments: non_neg_integer(),
          bytes: non_neg_integer(),
          members: map(),
          parts: map(),
          deadline: integer()
        }

  @doc "Builds a normalized limits map from keyword options."
  @spec limits(keyword()) :: limits()
  def limits(opts \\ []) when is_list(opts) do
    %{
      max_segments: positive_int(Keyword.get(opts, :max_segments), @default_max_segments),
      max_members: positive_int(Keyword.get(opts, :max_members), @default_max_members),
      max_bytes: positive_int(Keyword.get(opts, :max_bytes), @default_max_bytes),
      timeout_ms: positive_int(Keyword.get(opts, :timeout_ms), @default_timeout_ms),
      member_count: optional_positive_int(Keyword.get(opts, :member_count))
    }
  end

  @doc """
  Pushes an incoming `%ClientReport{}` segment into `assembly` (or `nil` if none in progress).

  Returns:
  - `{:complete, complete_report, segment_count}` when a complete report is ready
  - `{:pending, updated_assembly}` when awaiting further segments
  - `{:duplicate, assembly}` when an identical previously seen segment is received
  - `{:error, reason}` when validation or bounds fail
  """
  @spec push(assembly() | nil, ClientReport.t(), limits(), integer()) ::
          {:complete, ClientReport.t(), pos_integer()}
          | {:pending, assembly()}
          | {:duplicate, assembly()}
          | {:error, atom()}
  def push(assembly, report, limits \\ limits(), now_ms \\ System.monotonic_time(:millisecond))

  def push(_assembly, %{buf_ovfl: true}, _limits, _now_ms), do: {:error, :buffer_overflow}

  def push(_assembly, %{indexed_values: values}, _limits, _now_ms) when not is_list(values),
    do: {:error, :invalid_report}

  def push(assembly, %{indexed_values: values} = report, limits, now_ms) do
    if out_of_range?(values, limits.member_count) do
      {:error, :segment_member_out_of_range}
    else
      do_push(assembly, report, limits, now_ms)
    end
  end

  defp do_push(nil, %{sub_seq_num: 0, more_segments_follow: false} = report, _limits, _now_ms) do
    {:complete, %{report | indexed_values: Enum.sort(report.indexed_values)}, 1}
  end

  defp do_push(nil, %{sub_seq_num: 0} = report, limits, now_ms) do
    if is_binary(report.entry_id) and byte_size(report.entry_id) > 0 do
      assembly = %{
        ref: make_ref(),
        identity: identity(report),
        entry_id: report.entry_id,
        next: 0,
        segments: 0,
        bytes: 0,
        members: %{},
        parts: %{},
        deadline: now_ms + limits.timeout_ms
      }

      append(assembly, report, limits)
    else
      {:error, :missing_entry_id}
    end
  end

  defp do_push(nil, _report, _limits, _now_ms), do: {:error, :missing_first_segment}

  defp do_push(assembly, report, limits, now_ms) do
    part = {report.indexed_values, report.more_segments_follow}

    cond do
      now_ms >= assembly.deadline -> {:error, :segment_timeout}
      identity(report) != assembly.identity -> {:error, :segment_identity_mismatch}
      report.sub_seq_num == assembly.next -> append(assembly, report, limits)
      Map.get(assembly.parts, report.sub_seq_num) == part -> {:duplicate, assembly}
      report.sub_seq_num < assembly.next -> {:error, :segment_conflict}
      true -> {:error, :missing_segment}
    end
  end

  defp append(assembly, report, limits) do
    values = report.indexed_values
    bytes = assembly.bytes + :erlang.external_size(values)
    indices = Enum.map(values, &elem(&1, 0))
    next_count = assembly.segments + 1

    cond do
      (report.more_segments_follow and assembly.next + 1 >= limits.max_segments) or
        assembly.next >= limits.max_segments or bytes > limits.max_bytes or
          map_size(assembly.members) + length(values) > limits.max_members ->
        {:error, :segment_limit}

      length(Enum.uniq(indices)) != length(indices) or
          Enum.any?(indices, &Map.has_key?(assembly.members, &1)) ->
        {:error, :segment_member_overlap}

      report.more_segments_follow ->
        {:pending,
         %{
           assembly
           | bytes: bytes,
             next: assembly.next + 1,
             segments: next_count,
             members: Map.merge(assembly.members, Map.new(values)),
             parts: Map.put(assembly.parts, assembly.next, {values, true})
         }}

      true ->
        members = assembly.members |> Map.merge(Map.new(values)) |> Enum.sort()

        {:complete,
         %{report | indexed_values: members, sub_seq_num: 0, more_segments_follow: false},
         next_count}
    end
  end

  defp out_of_range?(_values, nil), do: false

  defp out_of_range?(values, member_count) do
    Enum.any?(values, fn {index, _} -> index < 0 or index >= member_count end)
  end

  defp identity(report) do
    {report.entry_id, report.rpt_id, report.seq_num, report.conf_rev, report.data_set_name,
     report.timestamp}
  end

  defp positive_int(v, _default) when is_integer(v) and v > 0, do: v
  defp positive_int(_, default), do: default

  defp optional_positive_int(v) when is_integer(v) and v > 0, do: v
  defp optional_positive_int(_), do: nil
end
