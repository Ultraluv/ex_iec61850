defmodule ExIEC61850.IEC61850.Server.Model do
  @moduledoc "IEC 61850 hierarchical IED data model structs and reference lookup."

  alias ExIEC61850.IEC61850.Common.PhyComAddress
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue

  defmodule DataAttribute do
    defstruct [
      :name,
      :fc,
      :type,
      :trg_ops,
      :mms_value,
      :s_addr,
      element_count: 0,
      sub_attributes: []
    ]
  end

  defmodule DataObject do
    defstruct [:name, element_count: 0, data_objects: [], data_attributes: []]
  end

  defmodule LogicalNode do
    defstruct [
      :name,
      data_objects: [],
      data_sets: [],
      rcbs: [],
      gcbs: [],
      sv_cbs: [],
      lcbs: [],
      logs: [],
      sgcb: nil
    ]
  end

  defmodule LogicalDevice do
    defstruct [:name, :ld_name, logical_nodes: []]
  end

  defmodule DataSetEntry do
    defstruct [:variable_name, :fc, :index, :component_name]
  end

  defmodule DataSet do
    defstruct [:logical_device_name, :name, entries: []]
  end

  defmodule ReportControlBlock do
    defstruct [
      :name,
      :rpt_id,
      :data_set_name,
      buffered?: false,
      conf_rev: 1,
      trg_ops: 0,
      options: 0,
      buf_time: 0,
      intg_pd: 0,
      client_reservation: nil
    ]
  end

  defmodule GSEControlBlock do
    defstruct [
      :name,
      :app_id,
      :data_set_name,
      conf_rev: 1,
      fixed_offs: false,
      min_time: -1,
      max_time: -1,
      address: %PhyComAddress{}
    ]
  end

  defmodule SVControlBlock do
    defstruct [
      :name,
      :sv_id,
      :data_set_name,
      conf_rev: 1,
      smp_mod: 0,
      smp_rate: 80,
      opt_flds: 0,
      is_unicast: false,
      address: %PhyComAddress{}
    ]
  end

  defmodule SettingGroupControlBlock do
    defstruct act_sg: 1, num_of_sgs: 1, edit_sg: 0, cnf_edit: false, timestamp: 0, resv_tms: 0
  end

  defmodule LogControlBlock do
    defstruct [
      :name,
      :data_set_name,
      :log_ref,
      trg_ops: 0,
      intg_pd: 0,
      log_ena: false,
      reason_code: true
    ]
  end

  defmodule Log do
    defstruct [:name]
  end

  defmodule IedModel do
    defstruct [
      :name,
      logical_devices: [],
      data_sets: [],
      rcbs: [],
      gcbs: [],
      sv_cbs: [],
      lcbs: [],
      logs: [],
      sgcbs: []
    ]

    @type t :: %__MODULE__{}
  end

  def get_model_node_by_object_reference(%IedModel{} = model, ref) when is_binary(ref) do
    case String.split(ref, "/", parts: 2) do
      [ld_name] ->
        Enum.find(model.logical_devices, &(&1.name == ld_name or &1.ld_name == ld_name))

      [ld_name, rest] ->
        with %LogicalDevice{} = ld <-
               Enum.find(model.logical_devices, &(&1.name == ld_name or &1.ld_name == ld_name)) do
          [ln_name | path] = String.split(rest, ".")

          with %LogicalNode{} = ln <- Enum.find(ld.logical_nodes, &(&1.name == ln_name)),
               do: find_in_node(ln, path)
        end
    end
  end

  def lookup_data_set(%IedModel{} = model, ref) do
    Enum.find(model.data_sets, fn ds ->
      "#{ds.logical_device_name}/#{ds.name}" == ref or ds.name == ref
    end)
  end

  def default_mms_value(:boolean), do: MmsValue.new_boolean(false)

  def default_mms_value(t) when t in [:int8, :int16, :int32, :int64, :enumerated],
    do: MmsValue.new_integer(0)

  def default_mms_value(t) when t in [:int8u, :int16u, :int32u], do: MmsValue.new_unsigned(0)
  def default_mms_value(:float32), do: MmsValue.new_float(0.0)
  def default_mms_value(:float64), do: MmsValue.new_double(0.0)
  def default_mms_value(:quality), do: MmsValue.new_bit_string(13, 0)
  def default_mms_value(t) when t in [:codedenum, :check], do: MmsValue.new_bit_string(2, 0)
  def default_mms_value(:timestamp), do: MmsValue.new_utc_time(0)
  def default_mms_value(:entry_time), do: MmsValue.new_binary_time(0)

  def default_mms_value(t)
      when t in [:octet_string_64, :octet_string_6, :octet_string_8, :phycomaddr],
      do: MmsValue.new_octet_string(<<>>)

  def default_mms_value(_), do: MmsValue.new_visible_string("")

  defp find_in_node(node, []), do: node

  defp find_in_node(%LogicalNode{data_objects: dos}, [n | r]),
    do: with(c when not is_nil(c) <- Enum.find(dos, &(&1.name == n)), do: find_in_node(c, r))

  defp find_in_node(%DataObject{data_objects: dos, data_attributes: das}, [n | r]),
    do:
      with(
        c when not is_nil(c) <- Enum.find(dos, &(&1.name == n)) || Enum.find(das, &(&1.name == n)),
        do: find_in_node(c, r)
      )

  defp find_in_node(%DataAttribute{sub_attributes: subs}, [n | r]),
    do: with(c when not is_nil(c) <- Enum.find(subs, &(&1.name == n)), do: find_in_node(c, r))
end
