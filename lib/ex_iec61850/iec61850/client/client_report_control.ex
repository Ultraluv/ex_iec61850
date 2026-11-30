defmodule ExIEC61850.IEC61850.Client.ClientReportControl do
  @moduledoc "IEC 61850 client Report Control Block (BRCB/URCB) configuration."

  defstruct [
    :object_reference,
    buffered?: false,
    rpt_id: "",
    rpt_ena: false,
    resv: false,
    data_set_reference: "",
    conf_rev: 1,
    opt_flds: 0,
    buf_tm: 0,
    sq_num: 0,
    trg_ops: 0,
    intg_pd: 0,
    gi: false,
    purge_buf: false,
    entry_id: <<0::64>>,
    resv_tms: 0
  ]

  @type t :: %__MODULE__{}

  def is_buffered(%__MODULE__{buffered?: b}), do: b
  def get_rpt_id(%__MODULE__{rpt_id: id}), do: id
  def get_rpt_ena(%__MODULE__{rpt_ena: ena}), do: ena
  def set_rpt_ena(%__MODULE__{} = rcb, ena) when is_boolean(ena), do: %{rcb | rpt_ena: ena}
  def set_data_set_reference(%__MODULE__{} = rcb, ref), do: %{rcb | data_set_reference: ref}
  def set_trg_ops(%__MODULE__{} = rcb, ops), do: %{rcb | trg_ops: ops}
  def set_opt_flds(%__MODULE__{} = rcb, flds), do: %{rcb | opt_flds: flds}
  def set_intg_pd(%__MODULE__{} = rcb, pd), do: %{rcb | intg_pd: pd}
  def set_gi(%__MODULE__{} = rcb, gi) when is_boolean(gi), do: %{rcb | gi: gi}
end
