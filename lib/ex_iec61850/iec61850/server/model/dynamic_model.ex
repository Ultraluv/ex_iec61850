defmodule ExIEC61850.IEC61850.Server.Model.DynamicModel do
  @moduledoc "Programmatic builder for IEC 61850 IED data models, DataSets, and Control Blocks."

  alias ExIEC61850.IEC61850.Common.PhyComAddress
  alias ExIEC61850.IEC61850.Server.Model

  alias ExIEC61850.IEC61850.Server.Model.{
    DataAttribute,
    DataObject,
    DataSet,
    DataSetEntry,
    GSEControlBlock,
    IedModel,
    Log,
    LogControlBlock,
    LogicalDevice,
    LogicalNode,
    ReportControlBlock,
    SVControlBlock,
    SettingGroupControlBlock
  }

  def create_ied_model(name), do: %IedModel{name: name}

  def create_logical_device(name, %IedModel{} = model) do
    ld = %LogicalDevice{name: name, ld_name: "#{model.name}#{name}"}
    {%{model | logical_devices: model.logical_devices ++ [ld]}, ld}
  end

  def create_logical_node(name, %LogicalDevice{} = ld) do
    ln = %LogicalNode{name: name}
    {%{ld | logical_nodes: ld.logical_nodes ++ [ln]}, ln}
  end

  def create_data_object(name, parent, array_elements \\ 0)

  def create_data_object(name, %LogicalNode{} = ln, arr) do
    d = %DataObject{name: name, element_count: arr}
    {%{ln | data_objects: ln.data_objects ++ [d]}, d}
  end

  def create_data_object(name, %DataObject{} = p, arr) do
    d = %DataObject{name: name, element_count: arr}
    {%{p | data_objects: p.data_objects ++ [d]}, d}
  end

  def create_data_attribute(name, parent, type, fc, trg_ops \\ 0, arr \\ 0, s_addr \\ 0) do
    da = %DataAttribute{
      name: name,
      type: type,
      fc: fc,
      trg_ops: trg_ops,
      element_count: arr,
      s_addr: s_addr,
      mms_value: Model.default_mms_value(type)
    }

    case parent do
      %DataObject{} = p -> {%{p | data_attributes: p.data_attributes ++ [da]}, da}
      %DataAttribute{} = p -> {%{p | sub_attributes: p.sub_attributes ++ [da]}, da}
    end
  end

  def create_data_set(name, %LogicalNode{} = ln, ld_name \\ "") do
    ds = %DataSet{name: name, logical_device_name: ld_name}
    {%{ln | data_sets: ln.data_sets ++ [ds]}, ds}
  end

  def create_data_set_entry(%DataSet{} = ds, var, idx \\ -1, comp \\ nil),
    do: %{
      ds
      | entries:
          ds.entries ++ [%DataSetEntry{variable_name: var, index: idx, component_name: comp}]
    }

  def create_report_control_block(
        name,
        %LogicalNode{} = ln,
        rpt_id,
        buf?,
        ds_name,
        conf_rev \\ 1,
        trg \\ 0,
        opts \\ 0,
        buf_tm \\ 0,
        intg \\ 0
      ) do
    rcb = %ReportControlBlock{
      name: name,
      rpt_id: rpt_id,
      buffered?: buf?,
      data_set_name: ds_name,
      conf_rev: conf_rev,
      trg_ops: trg,
      options: opts,
      buf_time: buf_tm,
      intg_pd: intg
    }

    {%{ln | rcbs: ln.rcbs ++ [rcb]}, rcb}
  end

  def create_gse_control_block(
        name,
        %LogicalNode{} = ln,
        app_id,
        ds_name,
        conf_rev \\ 1,
        fixed \\ false,
        min_t \\ -1,
        max_t \\ -1,
        addr \\ %PhyComAddress{}
      ) do
    gcb = %GSEControlBlock{
      name: name,
      app_id: app_id,
      data_set_name: ds_name,
      conf_rev: conf_rev,
      fixed_offs: fixed,
      min_time: min_t,
      max_time: max_t,
      address: addr
    }

    {%{ln | gcbs: ln.gcbs ++ [gcb]}, gcb}
  end

  def create_sv_control_block(
        name,
        %LogicalNode{} = ln,
        sv_id,
        ds_name,
        conf_rev \\ 1,
        smp_mod \\ 0,
        smp_rate \\ 80,
        opt_flds \\ 0,
        unicast? \\ false,
        addr \\ %PhyComAddress{}
      ) do
    sv = %SVControlBlock{
      name: name,
      sv_id: sv_id,
      data_set_name: ds_name,
      conf_rev: conf_rev,
      smp_mod: smp_mod,
      smp_rate: smp_rate,
      opt_flds: opt_flds,
      is_unicast: unicast?,
      address: addr
    }

    {%{ln | sv_cbs: ln.sv_cbs ++ [sv]}, sv}
  end

  def create_setting_group_control_block(%LogicalNode{} = ln, act_sg \\ 1, num_sgs \\ 1) do
    sg = %SettingGroupControlBlock{act_sg: act_sg, num_of_sgs: num_sgs}
    {%{ln | sgcb: sg}, sg}
  end

  def create_log_control_block(
        name,
        %LogicalNode{} = ln,
        ds_name,
        log_ref,
        trg \\ 0,
        intg \\ 0,
        ena \\ false,
        rc \\ true
      ) do
    lcb = %LogControlBlock{
      name: name,
      data_set_name: ds_name,
      log_ref: log_ref,
      trg_ops: trg,
      intg_pd: intg,
      log_ena: ena,
      reason_code: rc
    }

    {%{ln | lcbs: ln.lcbs ++ [lcb]}, lcb}
  end

  def create_log(name, %LogicalNode{} = ln) do
    log = %Log{name: name}
    {%{ln | logs: ln.logs ++ [log]}, log}
  end
end
