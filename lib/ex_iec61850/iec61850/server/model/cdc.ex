defmodule ExIEC61850.IEC61850.Server.Model.Cdc do
  @moduledoc "Builders for all 36 IEC 61850 Common Data Classes (CDCs)."

  import Bitwise
  alias ExIEC61850.IEC61850.Common.TriggerOptions
  alias ExIEC61850.IEC61850.Server.Model.{DataObject, DynamicModel, LogicalNode}
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue

  @cdc_option_desc 1 <<< 5
  @cdc_ctl_option_sbo_timeout 1 <<< 6

  def option_desc, do: @cdc_option_desc
  def ctl_option_sbo_timeout, do: @cdc_ctl_option_sbo_timeout

  def sps_create(n, p, o \\ 0), do: build_do(n, p, o, &add_st_q_t(&1, :boolean))
  def dps_create(n, p, o \\ 0), do: build_do(n, p, o, &add_st_q_t(&1, :codedenum))
  def ins_create(n, p, o \\ 0), do: build_do(n, p, o, &add_st_q_t(&1, :int32))
  def ens_create(n, p, o \\ 0), do: build_do(n, p, o, &add_st_q_t(&1, :enumerated))
  def vss_create(n, p, o \\ 0), do: build_do(n, p, o, &add_st_q_t(&1, :visible_string_255))

  def bcr_create(n, p, o \\ 0),
    do:
      build_do(
        n,
        p,
        o,
        &(&1
          |> add_attr("actVal", :int64, :st, TriggerOptions.data_changed())
          |> add_attr("q", :quality, :st, TriggerOptions.quality_changed())
          |> add_attr("t", :timestamp, :st, 0)
          |> add_attr("pulsQty", :float32, :cf, 0))
      )

  def sec_create(n, p, o \\ 0),
    do:
      build_do(
        n,
        p,
        o,
        &(&1
          |> add_attr("cnt", :int32u, :st, TriggerOptions.data_changed())
          |> add_attr("sev", :enumerated, :st, 0)
          |> add_attr("t", :timestamp, :st, 0)
          |> add_attr("addr", :octet_string_64, :st, 0))
      )

  def acd_create(n, p, o \\ 0),
    do:
      build_do(
        n,
        p,
        o,
        &(&1
          |> add_attr("general", :boolean, :st, TriggerOptions.data_changed())
          |> add_attr("dirGeneral", :enumerated, :st, TriggerOptions.data_changed())
          |> add_attr("q", :quality, :st, TriggerOptions.quality_changed())
          |> add_attr("t", :timestamp, :st, 0))
      )

  def act_create(n, p, o \\ 0),
    do:
      build_do(
        n,
        p,
        o,
        &(&1
          |> add_attr("general", :boolean, :st, TriggerOptions.data_changed())
          |> add_attr("q", :quality, :st, TriggerOptions.quality_changed())
          |> add_attr("t", :timestamp, :st, 0))
      )

  def mv_create(n, p, o \\ 0, int? \\ false),
    do:
      build_do(
        n,
        p,
        o,
        &(&1
          |> add_analogue("mag", :mx, int?, TriggerOptions.data_changed())
          |> add_attr("q", :quality, :mx, TriggerOptions.quality_changed())
          |> add_attr("t", :timestamp, :mx, 0))
      )

  def sav_create(n, p, o \\ 0, int? \\ false),
    do:
      build_do(
        n,
        p,
        o,
        &(&1
          |> add_analogue("instMag", :mx, int?, 0)
          |> add_attr("q", :quality, :mx, TriggerOptions.quality_changed())
          |> add_attr("t", :timestamp, :mx, 0))
      )

  def hst_create(n, p, o \\ 0, max_pts \\ 10),
    do:
      build_do(
        n,
        p,
        o,
        &(&1
          |> add_attr("hstVal", :int32, :st, TriggerOptions.data_changed(), max_pts)
          |> add_attr("q", :quality, :st, 0)
          |> add_attr("t", :timestamp, :st, 0)
          |> add_attr("maxPts", :int16u, :cf, 0))
      )

  def cmv_create(n, p, o \\ 0) do
    build_do(n, p, o, fn dobj ->
      {dobj, cval} = DynamicModel.create_data_object("cVal", dobj)

      cval =
        cval
        |> add_analogue("mag", :mx, false, TriggerOptions.data_changed())
        |> add_analogue("ang", :mx, false, TriggerOptions.data_changed())

      dobj
      |> replace_sub_do("cVal", cval)
      |> add_attr("q", :quality, :mx, TriggerOptions.quality_changed())
      |> add_attr("t", :timestamp, :mx, 0)
    end)
  end

  def wye_create(n, p, o \\ 0), do: build_phase_do(n, p, o, ["phsA", "phsB", "phsC", "neut"])
  def del_create(n, p, o \\ 0), do: build_phase_do(n, p, o, ["phsAB", "phsBC", "phsCA"])

  def spc_create(n, p, o \\ 0, c \\ 0),
    do: build_do(n, p, o, &(&1 |> add_st_q_t(:boolean) |> add_control(:boolean, c)))

  def dpc_create(n, p, o \\ 0, c \\ 0),
    do: build_do(n, p, o, &(&1 |> add_st_q_t(:codedenum) |> add_control(:boolean, c)))

  def inc_create(n, p, o \\ 0, c \\ 0),
    do: build_do(n, p, o, &(&1 |> add_st_q_t(:int32) |> add_control(:int32, c)))

  def enc_create(n, p, o \\ 0, c \\ 0),
    do: build_do(n, p, o, &(&1 |> add_st_q_t(:enumerated) |> add_control(:enumerated, c)))

  def bsc_create(n, p, o \\ 0, c \\ 0, _t? \\ false),
    do:
      build_do(
        n,
        p,
        o,
        &(&1
          |> add_attr("valWTr", :codedenum, :st, TriggerOptions.data_changed())
          |> add_attr("q", :quality, :st, 0)
          |> add_attr("t", :timestamp, :st, 0)
          |> add_control(:codedenum, c))
      )

  def isc_create(n, p, o \\ 0, c \\ 0, _t? \\ false),
    do:
      build_do(
        n,
        p,
        o,
        &(&1
          |> add_attr("valWTr", :int8, :st, TriggerOptions.data_changed())
          |> add_attr("q", :quality, :st, 0)
          |> add_attr("t", :timestamp, :st, 0)
          |> add_control(:int8, c))
      )

  def apc_create(n, p, o \\ 0, c \\ 0, int? \\ false),
    do:
      build_do(
        n,
        p,
        o,
        &(&1
          |> add_analogue("mxVal", :mx, int?, TriggerOptions.data_changed())
          |> add_attr("q", :quality, :mx, 0)
          |> add_attr("t", :timestamp, :mx, 0)
          |> add_control(if(int?, do: :int32, else: :float32), c))
      )

  def bac_create(n, p, o \\ 0, c \\ 0, int? \\ false),
    do:
      build_do(
        n,
        p,
        o,
        &(&1
          |> add_analogue("mxVal", :mx, int?, TriggerOptions.data_changed())
          |> add_attr("q", :quality, :mx, 0)
          |> add_attr("t", :timestamp, :mx, 0)
          |> add_control(:codedenum, c))
      )

  def spg_create(n, p, o \\ 0), do: build_do(n, p, o, &add_attr(&1, "setVal", :boolean, :sp, 0))

  def vsg_create(n, p, o \\ 0),
    do: build_do(n, p, o, &add_attr(&1, "setVal", :visible_string_255, :sp, 0))

  def eng_create(n, p, o \\ 0),
    do: build_do(n, p, o, &add_attr(&1, "setVal", :enumerated, :sp, 0))

  def ing_create(n, p, o \\ 0), do: build_do(n, p, o, &add_attr(&1, "setVal", :int32, :sp, 0))

  def asg_create(n, p, o \\ 0, int? \\ false),
    do: build_do(n, p, o, &add_analogue(&1, "setMag", :sp, int?, 0))

  def lpl_create(n, p, o \\ 0),
    do:
      build_do(
        n,
        p,
        o,
        &(&1
          |> add_attr("vendor", :visible_string_255, :dc, 0)
          |> add_attr("swRev", :visible_string_255, :dc, 0)
          |> add_attr("d", :visible_string_255, :dc, 0))
      )

  def dpl_create(n, p, o \\ 0),
    do:
      build_do(
        n,
        p,
        o,
        &(&1
          |> add_attr("vendor", :visible_string_255, :dc, 0)
          |> add_attr("hwRev", :visible_string_255, :dc, 0)
          |> add_attr("swRev", :visible_string_255, :dc, 0)
          |> add_attr("serNum", :visible_string_255, :dc, 0)
          |> add_attr("model", :visible_string_255, :dc, 0))
      )

  def spv_create(n, p, o \\ 0, _c \\ 0, _w \\ 0),
    do: build_do(n, p, o, &add_tracking(&1, :boolean))

  def stv_create(n, p, o \\ 0, _c \\ 0, _w \\ 0), do: build_do(n, p, o, &add_tracking(&1, :int8))

  def cmd_create(n, p, o \\ 0, _c \\ 0, _w \\ 0),
    do: build_do(n, p, o, &add_tracking(&1, :boolean))

  def alm_create(n, p, o \\ 0, _c \\ 0, _w \\ 0),
    do: build_do(n, p, o, &add_tracking(&1, :boolean))

  def cte_create(n, p, o \\ 0, _c \\ 0, _w \\ 0),
    do: build_do(n, p, o, &add_tracking(&1, :boolean))

  def tms_create(n, p, o \\ 0, _c \\ 0, _w \\ 0),
    do: build_do(n, p, o, &add_tracking(&1, :timestamp))

  defp build_phase_do(n, p, o, phases) do
    build_do(n, p, o, fn dobj ->
      Enum.reduce(phases, dobj, fn phs, acc ->
        {acc, sub} = DynamicModel.create_data_object(phs, acc)
        {sub, cval} = DynamicModel.create_data_object("cVal", sub)
        cval = add_analogue(cval, "mag", :mx, false, TriggerOptions.data_changed())

        replace_sub_do(
          acc,
          phs,
          sub
          |> replace_sub_do("cVal", cval)
          |> add_attr("q", :quality, :mx, 0)
          |> add_attr("t", :timestamp, :mx, 0)
        )
      end)
    end)
  end

  defp build_do(name, parent, options, fun) do
    {parent, dobj} = DynamicModel.create_data_object(name, parent)
    dobj = dobj |> fun.() |> maybe_desc(options)

    case parent do
      %LogicalNode{} ->
        {%{
           parent
           | data_objects:
               Enum.map(parent.data_objects, &if(&1.name == dobj.name, do: dobj, else: &1))
         }, dobj}

      %DataObject{} ->
        {replace_sub_do(parent, dobj.name, dobj), dobj}
    end
  end

  defp add_attr(dobj, n, t, fc, trg, arr \\ 0),
    do: elem(DynamicModel.create_data_attribute(n, dobj, t, fc, trg, arr), 0)

  defp add_st_q_t(dobj, t),
    do:
      dobj
      |> add_attr("stVal", t, :st, TriggerOptions.data_changed())
      |> add_attr("q", :quality, :st, TriggerOptions.quality_changed())
      |> add_attr("t", :timestamp, :st, 0)

  defp add_analogue(dobj, sub_name, fc, int?, trg) do
    {dobj, sub} = DynamicModel.create_data_object(sub_name, dobj)

    sub =
      add_attr(sub, if(int?, do: "i", else: "f"), if(int?, do: :int32, else: :float32), fc, trg)

    replace_sub_do(dobj, sub_name, sub)
  end

  defp add_control(dobj, val_type, ctl_opts) do
    cm =
      case ctl_opts &&& 0x07 do
        0 -> 1
        m -> m
      end

    dobj = add_attr(dobj, "ctlModel", :enumerated, :cf, 0)

    dobj = %{
      dobj
      | data_attributes:
          Enum.map(dobj.data_attributes, fn
            %{name: "ctlModel"} = da -> %{da | mms_value: MmsValue.new_integer(cm)}
            da -> da
          end)
    }

    {dobj, oper} = DynamicModel.create_data_object("Oper", dobj)

    oper =
      oper
      |> add_attr("ctlVal", val_type, :co, 0)
      |> add_attr("ctlNum", :int8u, :co, 0)
      |> add_attr("T", :timestamp, :co, 0)
      |> add_attr("Test", :boolean, :co, 0)
      |> add_attr("Check", :check, :co, 0)

    dobj = replace_sub_do(dobj, "Oper", oper)

    if (ctl_opts &&& @cdc_ctl_option_sbo_timeout) != 0,
      do: add_attr(dobj, "sboTimeout", :int32u, :cf, 0),
      else: dobj
  end

  defp add_tracking(dobj, t),
    do:
      dobj
      |> add_attr("objRef", :visible_string_129, :sr, 0)
      |> add_attr("serviceType", :enumerated, :sr, 0)
      |> add_attr("errorCode", :enumerated, :sr, 0)
      |> add_attr("ctlVal", t, :sr, 0)
      |> add_attr("t", :timestamp, :sr, 0)

  defp maybe_desc(dobj, opts),
    do:
      if((opts &&& @cdc_option_desc) != 0,
        do: add_attr(dobj, "d", :visible_string_255, :dc, 0),
        else: dobj
      )

  defp replace_sub_do(p, n, sub),
    do: %{p | data_objects: Enum.map(p.data_objects, &if(&1.name == n, do: sub, else: &1))}
end
