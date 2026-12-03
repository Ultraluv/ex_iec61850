defmodule ExIEC61850.IEC61850.Server.MmsMapping.Reporting do
  @moduledoc "IEC 61850 server BRCB/URCB reporting state machine and report dispatcher."

  import Bitwise
  alias ExIEC61850.IEC61850.Common.{ReportOptions, TriggerOptions}
  alias ExIEC61850.IEC61850.Server.Model
  alias ExIEC61850.IEC61850.Server.Model.{IedModel, ReportControlBlock}
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue
  alias ExIEC61850.Telemetry

  defmodule ReportInstance do
    defstruct [
      :rcb_ref,
      :name,
      :ld_name,
      :ln_name,
      :rpt_id,
      :data_set_name,
      :client_id,
      buffered?: false,
      armed?: false,
      overflow?: false,
      rpt_ena: false,
      resv: false,
      conf_rev: 1,
      opt_flds: 0,
      buf_tm: 0,
      sq_num: 0,
      trg_ops: 0,
      intg_pd: 0,
      gi: false,
      purge_buf: false,
      entry_id: <<0::64>>,
      resv_tms: 0,
      buffer: [],
      next_entry_seq: 1,
      telemetry_context: %{}
    ]
  end

  def init_from_model(%IedModel{} = model, telemetry_context \\ %{}) do
    ctx = Telemetry.normalize_context(telemetry_context)

    for ld <- model.logical_devices,
        ln <- ld.logical_nodes,
        %ReportControlBlock{} = rcb <- ln.rcbs,
        into: %{} do
      ld_p = ld.ld_name || ld.name
      fc = if rcb.buffered?, do: "BR", else: "RP"
      ref = "#{ld_p}/#{ln.name}$#{fc}$#{rcb.name}"

      {ref,
       %ReportInstance{
         rcb_ref: ref,
         name: rcb.name,
         ld_name: ld_p,
         ln_name: ln.name,
         rpt_id: rcb.rpt_id || ref,
         data_set_name: rcb.data_set_name || "",
         buffered?: rcb.buffered?,
         conf_rev: rcb.conf_rev,
         trg_ops: rcb.trg_ops,
         opt_flds: rcb.options,
         buf_tm: rcb.buf_time,
         intg_pd: rcb.intg_pd,
         telemetry_context: ctx
       }}
    end
  end

  def read_rcb(rcbs, ref) do
    case resolve(rcbs, ref) do
      {nil, _} -> {:error, 10}
      {i, nil} -> {:ok, encode_struct(i)}
      {i, attr} -> read_attr(i, attr)
    end
  end

  def write_rcb(rcbs, ref, %MmsValue{} = val, cid, model, values) do
    case resolve(rcbs, ref) do
      {nil, _} ->
        {{:error, 10}, rcbs, []}

      {_, nil} ->
        {{:error, 9}, rcbs, []}

      {i, attr} ->
        {result, _, _} = update = write_attr(i, rcbs, attr, val, cid, model, values)

        if attr == "EntryID" do
          report_event(i, :cursor, %{count: 1}, Telemetry.outcome(result))
        end

        update
    end
  end

  def notify_attribute_update(rcbs, attr_ref, reason, model, values) do
    bit =
      case reason do
        :data_changed -> TriggerOptions.data_changed()
        :quality_changed -> TriggerOptions.quality_changed()
        :data_update -> TriggerOptions.data_update()
      end

    Enum.reduce(rcbs, {rcbs, []}, fn {ref, inst}, {acc_r, acc_p} ->
      if (inst.rpt_ena or (inst.buffered? and inst.armed?)) and (inst.trg_ops &&& bit) != 0 do
        case find_ds(model, inst.data_set_name) do
          nil ->
            {acc_r, acc_p}

          ds ->
            idxs =
              ds.entries
              |> Enum.with_index()
              |> Enum.filter(fn {e, _} ->
                e.variable_name == attr_ref or String.starts_with?(attr_ref, e.variable_name)
              end)
              |> Enum.map(&elem(&1, 1))

            if idxs == [] do
              {acc_r, acc_p}
            else
              {upd, rpt} = build_report(inst, ds, idxs, bit, values)

              Telemetry.execute(
                [:ex_iec61850, :server, :report, :sent],
                %{count: 1},
                Telemetry.merge_context(inst.telemetry_context, %{
                  rcb_ref: ref,
                  reason: reason
                })
              )

              reports =
                if upd.rpt_ena,
                  do: acc_p ++ [delivery(upd, upd.client_id || :all, rpt)],
                  else: acc_p

              {Map.put(acc_r, ref, upd), reports}
            end
        end
      else
        {acc_r, acc_p}
      end
    end)
  end

  def trigger_integrity(rcbs, ref, model, values) do
    case Map.get(rcbs, ref) do
      %ReportInstance{rpt_ena: true} = inst ->
        case find_ds(model, inst.data_set_name) do
          nil ->
            {rcbs, []}

          ds ->
            idxs = if ds.entries == [], do: [], else: Enum.to_list(0..(length(ds.entries) - 1))
            {upd, rpt} = build_report(inst, ds, idxs, TriggerOptions.integrity(), values)
            {Map.put(rcbs, ref, upd), [delivery(upd, upd.client_id || :all, rpt)]}
        end

      _ ->
        {rcbs, []}
    end
  end

  defp write_attr(inst, rcbs, "RptEna", %MmsValue{type: :boolean, value: ena}, cid, _, _) do
    replay = if ena and inst.buffered?, do: select_replay(inst, cid), else: []

    {:ok,
     Map.put(rcbs, inst.rcb_ref, %{
       inst
       | rpt_ena: ena,
         armed?: inst.armed? or ena,
         client_id: if(ena, do: cid, else: nil)
     }), replay}
  end

  defp write_attr(inst, rcbs, "GI", %MmsValue{type: :boolean, value: true}, cid, model, values) do
    if inst.rpt_ena do
      case find_ds(model, inst.data_set_name) do
        nil ->
          {:ok, rcbs, []}

        ds ->
          idxs = if ds.entries == [], do: [], else: Enum.to_list(0..(length(ds.entries) - 1))
          {upd, rpt} = build_report(inst, ds, idxs, TriggerOptions.gi(), values)
          {:ok, Map.put(rcbs, inst.rcb_ref, upd), [delivery(upd, cid, rpt)]}
      end
    else
      {{:error, 9}, rcbs, []}
    end
  end

  defp write_attr(_, rcbs, "GI", %MmsValue{type: :boolean, value: false}, _, _, _),
    do: {:ok, rcbs, []}

  defp write_attr(inst, rcbs, "TrgOps", %MmsValue{value: v}, _, _, _),
    do: {:ok, Map.put(rcbs, inst.rcb_ref, %{inst | trg_ops: v}), []}

  defp write_attr(inst, rcbs, "OptFlds", %MmsValue{value: v}, _, _, _),
    do: {:ok, Map.put(rcbs, inst.rcb_ref, %{inst | opt_flds: v}), []}

  defp write_attr(inst, rcbs, "DatSet", %MmsValue{value: v}, _, _, _),
    do: {:ok, Map.put(rcbs, inst.rcb_ref, %{inst | data_set_name: v}), []}

  defp write_attr(inst, rcbs, "IntgPd", %MmsValue{value: v}, _, _, _),
    do: {:ok, Map.put(rcbs, inst.rcb_ref, %{inst | intg_pd: v}), []}

  defp write_attr(inst, rcbs, "BufTm", %MmsValue{value: v}, _, _, _),
    do: {:ok, Map.put(rcbs, inst.rcb_ref, %{inst | buf_tm: v}), []}

  defp write_attr(inst, rcbs, "PurgeBuf", %MmsValue{type: :boolean, value: true}, _, _, _) do
    report_event(inst, :buffer_cleared, %{count: 1, cleared_count: length(inst.buffer)}, %{})
    {:ok, Map.put(rcbs, inst.rcb_ref, %{inst | buffer: [], overflow?: false}), []}
  end

  defp write_attr(inst, rcbs, "Resv", %MmsValue{type: :boolean, value: r}, cid, _, _),
    do:
      {:ok,
       Map.put(rcbs, inst.rcb_ref, %{
         inst
         | resv: r,
           client_id: if(r, do: cid, else: inst.client_id)
       }), []}

  defp write_attr(
         %ReportInstance{buffered?: true, rpt_ena: false} = inst,
         rcbs,
         "EntryID",
         %MmsValue{type: :octet_string, value: e},
         _,
         _,
         _
       ) do
    if e == <<0::64>> or Enum.any?(inst.buffer, fn {entry, _} -> entry == e end) do
      {:ok, Map.put(rcbs, inst.rcb_ref, %{inst | entry_id: e}), []}
    else
      {{:error, 11}, rcbs, []}
    end
  end

  defp write_attr(_, rcbs, _, _, _, _, _), do: {{:error, 9}, rcbs, []}

  defp select_replay(inst, cid) do
    replay_id = make_ref()
    cursor = if inst.entry_id == <<0::64>>, do: :oldest, else: :entry_id
    selected = Enum.drop_while(inst.buffer, fn {eid, _} -> eid <= inst.entry_id end)

    first_overflow? =
      case selected do
        [{_, [_, %MmsValue{value: options} | _]} | _] ->
          cursor == :oldest and inst.overflow? and
            (options &&& ReportOptions.buffer_overflow()) != 0

        [] ->
          false
      end

    report_event(
      inst,
      :replay_selected,
      %{count: 1, buffer_depth: length(inst.buffer), replay_count: length(selected)},
      %{
        replay_id: replay_id,
        cursor: cursor,
        first_overflow: first_overflow?
      }
    )

    selected
    |> Enum.with_index()
    |> Enum.map(fn {{eid, values}, index} ->
      payload = if index == 0 and first_overflow?, do: mark_overflow(values), else: values

      delivery(inst, cid, payload, %{
        delivery: :replay,
        replay_id: replay_id,
        entry_id: eid,
        seq_num: nil
      })
    end)
  end

  defp delivery(inst, target, values, metadata \\ %{}) do
    {target, values,
     Map.merge(
       %{rcb_ref: inst.rcb_ref, rpt_id: inst.rpt_id, delivery: :live, seq_num: inst.sq_num},
       metadata
     )}
  end

  defp report_event(inst, event, measurements, metadata) do
    Telemetry.execute(
      [:ex_iec61850, :server, :report, event],
      measurements,
      Telemetry.merge_context(
        inst.telemetry_context,
        Map.merge(%{rcb_ref: inst.rcb_ref, rpt_id: inst.rpt_id, buffered: inst.buffered?}, metadata)
      )
    )
  end

  defp read_attr(i, "RptID"), do: {:ok, MmsValue.new_visible_string(i.rpt_id)}
  defp read_attr(i, "RptEna"), do: {:ok, MmsValue.new_boolean(i.rpt_ena)}
  defp read_attr(i, "Resv"), do: {:ok, MmsValue.new_boolean(i.resv)}
  defp read_attr(i, "DatSet"), do: {:ok, MmsValue.new_visible_string(i.data_set_name)}
  defp read_attr(i, "ConfRev"), do: {:ok, MmsValue.new_unsigned(i.conf_rev)}
  defp read_attr(i, "OptFlds"), do: {:ok, MmsValue.new_bit_string(10, i.opt_flds)}
  defp read_attr(i, "BufTm"), do: {:ok, MmsValue.new_unsigned(i.buf_tm)}
  defp read_attr(i, "SqNum"), do: {:ok, MmsValue.new_unsigned(i.sq_num)}
  defp read_attr(i, "TrgOps"), do: {:ok, MmsValue.new_bit_string(6, i.trg_ops)}
  defp read_attr(i, "IntgPd"), do: {:ok, MmsValue.new_unsigned(i.intg_pd)}
  defp read_attr(i, "GI"), do: {:ok, MmsValue.new_boolean(i.gi)}
  defp read_attr(i, "EntryID"), do: {:ok, MmsValue.new_octet_string(i.entry_id)}
  defp read_attr(_, _), do: {:error, 10}

  defp encode_struct(i) do
    MmsValue.new_structure([
      MmsValue.new_visible_string(i.rpt_id),
      MmsValue.new_boolean(i.rpt_ena),
      MmsValue.new_boolean(i.resv),
      MmsValue.new_visible_string(i.data_set_name),
      MmsValue.new_unsigned(i.conf_rev),
      MmsValue.new_bit_string(10, i.opt_flds),
      MmsValue.new_unsigned(i.buf_tm),
      MmsValue.new_unsigned(i.sq_num),
      MmsValue.new_bit_string(6, i.trg_ops),
      MmsValue.new_unsigned(i.intg_pd),
      MmsValue.new_boolean(i.gi)
    ])
  end

  defp build_report(inst, ds, idxs, reason_bit, values) do
    sq = inst.sq_num + 1
    eid = <<inst.next_entry_seq::unsigned-big-64>>
    mask = Enum.reduce(idxs, 0, fn i, acc -> acc ||| 1 <<< i end)

    data_vals =
      Enum.map(idxs, fn i ->
        Map.get(values, Enum.at(ds.entries, i).variable_name, MmsValue.new_boolean(false))
      end)

    hdr = [MmsValue.new_visible_string(inst.rpt_id), MmsValue.new_bit_string(10, inst.opt_flds)]

    hdr =
      if (inst.opt_flds &&& ReportOptions.seq_num()) != 0,
        do: hdr ++ [MmsValue.new_unsigned(sq)],
        else: hdr

    hdr =
      if (inst.opt_flds &&& ReportOptions.time_stamp()) != 0,
        do: hdr ++ [MmsValue.new_binary_time(System.os_time(:millisecond))],
        else: hdr

    hdr =
      if (inst.opt_flds &&& ReportOptions.data_set()) != 0,
        do: hdr ++ [MmsValue.new_visible_string(inst.data_set_name)],
        else: hdr

    hdr =
      if inst.buffered? and (inst.opt_flds &&& ReportOptions.buffer_overflow()) != 0,
        do: hdr ++ [MmsValue.new_boolean(false)],
        else: hdr

    hdr =
      if inst.buffered? and (inst.opt_flds &&& ReportOptions.entry_id()) != 0,
        do: hdr ++ [MmsValue.new_octet_string(eid)],
        else: hdr

    hdr =
      if (inst.opt_flds &&& ReportOptions.conf_rev()) != 0,
        do: hdr ++ [MmsValue.new_unsigned(inst.conf_rev)],
        else: hdr

    inc = [MmsValue.new_bit_string(max(length(ds.entries), 1), mask)]

    refs =
      if (inst.opt_flds &&& ReportOptions.data_reference()) != 0,
        do: Enum.map(idxs, &MmsValue.new_visible_string(Enum.at(ds.entries, &1).variable_name)),
        else: []

    reasons =
      if (inst.opt_flds &&& ReportOptions.reason_for_inclusion()) != 0,
        do: Enum.map(idxs, fn _ -> MmsValue.new_bit_string(6, reason_bit) end),
        else: []

    payload = hdr ++ inc ++ refs ++ data_vals ++ reasons
    upd = %{inst | sq_num: sq, entry_id: eid, next_entry_seq: inst.next_entry_seq + 1}

    report_event(inst, :generated, %{count: 1, member_count: length(idxs)}, %{
      seq_num: sq,
      entry_id: if(inst.buffered?, do: eid),
      trigger: reason_bit,
      enabled: inst.rpt_ena
    })

    {buffer_report(upd, eid, payload), payload}
  end

  defp buffer_report(%ReportInstance{buffered?: false} = inst, _eid, _payload), do: inst

  defp buffer_report(inst, eid, payload) do
    previous_depth = length(inst.buffer)
    buffer = Enum.take(inst.buffer ++ [{eid, payload}], -100)
    depth = length(buffer)
    evicted = previous_depth + 1 - depth

    report_event(inst, :buffered, %{count: 1, buffer_depth: depth}, %{entry_id: eid})

    if evicted > 0 do
      report_event(inst, :evicted, %{count: evicted, buffer_depth: depth}, %{})
    end

    %{inst | buffer: buffer, overflow?: inst.overflow? or evicted > 0}
  end

  defp mark_overflow([_, %MmsValue{value: options} | _] = payload) do
    if (options &&& ReportOptions.buffer_overflow()) != 0 do
      preceding = [ReportOptions.seq_num(), ReportOptions.time_stamp(), ReportOptions.data_set()]
      index = 2 + Enum.count(preceding, &((options &&& &1) != 0))
      List.replace_at(payload, index, MmsValue.new_boolean(true))
    else
      payload
    end
  end

  defp resolve(rcbs, ref) do
    case Map.get(rcbs, ref) do
      %ReportInstance{} = i ->
        {i, nil}

      nil ->
        case String.split(ref, "$") do
          parts when length(parts) >= 4 ->
            {Map.get(rcbs, parts |> Enum.drop(-1) |> Enum.join("$")), List.last(parts)}

          _ ->
            {nil, nil}
        end
    end
  end

  defp find_ds(model, ds_name) do
    Model.lookup_data_set(model, ds_name) ||
      Enum.find_value(model.logical_devices, fn ld ->
        ld_p = ld.ld_name || ld.name

        Enum.find_value(ld.logical_nodes, fn ln ->
          Enum.find(ln.data_sets, fn ds ->
            "#{ld_p}/#{ln.name}$#{ds.name}" == ds_name or
              "#{ds.logical_device_name}/#{ln.name}$#{ds.name}" == ds_name or
              "#{ds.logical_device_name}/#{ds.name}" == ds_name or ds.name == ds_name
          end)
        end)
      end)
  end
end
