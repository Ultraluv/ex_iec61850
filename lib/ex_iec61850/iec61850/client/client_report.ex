defmodule ExIEC61850.IEC61850.Client.ClientReport do
  @moduledoc "IEC 61850 client report parser and data structure."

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
    data_set_values: []
  ]

  @type t :: %__MODULE__{}

  def from_mms_values(rcb_ref, [
        %MmsValue{type: :visible_string, value: rpt_id},
        %MmsValue{type: :bit_string} | rest
      ]) do
    %__MODULE__{rcb_reference: rcb_ref, rpt_id: rpt_id, data_set_values: rest}
  end

  def from_mms_values(rcb_ref, values),
    do: %__MODULE__{rcb_reference: rcb_ref, data_set_values: values}

  def get_rpt_id(%__MODULE__{rpt_id: id}), do: id
  def get_data_set_values(%__MODULE__{data_set_values: v}), do: v
end
