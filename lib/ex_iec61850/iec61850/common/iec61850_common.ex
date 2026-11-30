defmodule ExIEC61850.IEC61850.Common do
  @moduledoc "IEC 61850 common types: FunctionalConstraint, Quality, TriggerOptions, Timestamp, Dbpos, and PhyComAddress."

  import Bitwise

  def edition_1, do: 0
  def edition_2, do: 1
  def edition_2_1, do: 2

  defmodule PhyComAddress do
    defstruct vlan_priority: 4,
              vlan_id: 0,
              app_id: 0x1000,
              dst_address: <<0x01, 0x0C, 0xCD, 0x01, 0x00, 0x00>>

    @type t :: %__MODULE__{}
  end

  defmodule FunctionalConstraint do
    @fc_map %{
      st: {0, "ST"},
      mx: {1, "MX"},
      sp: {2, "SP"},
      sv: {3, "SV"},
      cf: {4, "CF"},
      dc: {5, "DC"},
      sg: {6, "SG"},
      se: {7, "SE"},
      sr: {8, "SR"},
      or: {9, "OR"},
      bl: {10, "BL"},
      ex: {11, "EX"},
      co: {12, "CO"},
      us: {13, "US"},
      ms: {14, "MS"},
      rp: {15, "RP"},
      br: {16, "BR"},
      lg: {17, "LG"},
      go: {18, "GO"},
      all: {99, "ALL"},
      none: {-1, "NONE"}
    }
    @str_to_fc Map.new(@fc_map, fn {k, {_, s}} -> {s, k} end)
    @id_to_fc Map.new(@fc_map, fn {k, {i, _}} -> {i, k} end)

    def to_string(fc), do: elem(Map.fetch!(@fc_map, fc), 1)
    def from_string(s) when is_binary(s), do: Map.get(@str_to_fc, String.upcase(s), :none)
    def to_int(fc), do: elem(Map.fetch!(@fc_map, fc), 0)
    def from_int(i), do: Map.get(@id_to_fc, i, :none)
  end

  defmodule ControlModel do
    def to_int(:status_only), do: 0
    def to_int(:direct_normal), do: 1
    def to_int(:sbo_normal), do: 2
    def to_int(:direct_enhanced), do: 3
    def to_int(:sbo_enhanced), do: 4
    def from_int(0), do: :status_only
    def from_int(1), do: :direct_normal
    def from_int(2), do: :sbo_normal
    def from_int(3), do: :direct_enhanced
    def from_int(4), do: :sbo_enhanced
    def from_int(_), do: :status_only
  end

  defmodule TriggerOptions do
    def data_changed, do: 1
    def quality_changed, do: 2
    def data_update, do: 4
    def integrity, do: 8
    def gi, do: 16
    def transient, do: 128
  end

  defmodule ReportOptions do
    def seq_num, do: 1
    def time_stamp, do: 2
    def reason_for_inclusion, do: 4
    def data_set, do: 8
    def data_reference, do: 16
    def buffer_overflow, do: 32
    def entry_id, do: 64
    def conf_rev, do: 128
    def segmentation, do: 256
  end

  defmodule Quality do
    def validity_good, do: 0
    def validity_reserved, do: 1
    def validity_invalid, do: 2
    def validity_questionable, do: 3
    def get_validity(q), do: Enum.at([:good, :reserved, :invalid, :questionable], q &&& 0x03)
    def set_validity(q, v) when is_integer(v), do: (q &&& Bitwise.bnot(0x03)) ||| (v &&& 0x03)
    def set_flag(q, flag), do: q ||| flag
    def unset_flag(q, flag), do: q &&& Bitwise.bnot(flag)
    def flag_set?(q, flag), do: (q &&& flag) != 0
  end

  defmodule Dbpos do
    def to_int(:intermediate_state), do: 0
    def to_int(:off), do: 1
    def to_int(:on), do: 2
    def to_int(:bad_state), do: 3
    def from_int(0), do: :intermediate_state
    def from_int(1), do: :off
    def from_int(2), do: :on
    def from_int(3), do: :bad_state
  end

  defmodule Timestamp do
    defstruct seconds: 0, fraction: 0, quality: 0
    @type t :: %__MODULE__{}

    def now, do: from_ms(System.os_time(:millisecond))

    def from_ms(ms) when is_integer(ms) and ms >= 0 do
      %__MODULE__{
        seconds: div(ms, 1000),
        fraction: round(rem(ms, 1000) * 16_777_216 / 1000) &&& 0xFFFFFF
      }
    end

    def to_ms(%__MODULE__{seconds: s, fraction: f}), do: s * 1000 + round(f * 1000 / 16_777_216)

    def to_binary(%__MODULE__{seconds: s, fraction: f, quality: q}),
      do: <<s::unsigned-big-32, f::unsigned-big-24, q::unsigned-8>>

    def from_binary(<<s::unsigned-big-32, f::unsigned-big-24, q::unsigned-8>>),
      do: %__MODULE__{seconds: s, fraction: f, quality: q}
  end

  defmodule ControlAddCause do
    @causes %{
      0 => :unknown,
      1 => :not_supported,
      2 => :blocked_by_switching_hierarchy,
      3 => :select_failed,
      10 => :blocked_by_interlocking,
      11 => :blocked_by_synchrocheck,
      15 => :abortion_by_cancel,
      18 => :object_not_selected,
      19 => :object_already_selected,
      25 => :none,
      27 => :locked_by_other_client
    }
    @rev Map.new(@causes, fn {k, v} -> {v, k} end)
    def from_int(i), do: Map.get(@causes, i, :unknown)
    def to_int(a), do: Map.get(@rev, a, 0)
  end
end
