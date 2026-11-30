defmodule ExIEC61850.IEC61850.Server.MmsMapping.MmsMapping do
  @moduledoc """
  IEC 61850 Data Model to MMS Namespace & Setting Group (SGCB) mapping.
  """

  alias ExIEC61850.IEC61850.Common.{FunctionalConstraint, Timestamp}
  alias ExIEC61850.IEC61850.Server.Model

  alias ExIEC61850.IEC61850.Server.Model.{
    DataAttribute,
    DataObject,
    IedModel,
    LogicalDevice,
    LogicalNode,
    SettingGroupControlBlock
  }

  alias ExIEC61850.Mms.IsoMms.Common.{MmsTypeSpec, MmsValue}

  defmodule SgcbInstance do
    defstruct [
      :sgcb_ref,
      :ld_name,
      :ln_name,
      act_sg: 1,
      num_of_sgs: 1,
      edit_sg: 0,
      cnf_edit: false,
      l_act_tm: 0,
      resv_tms: 0,
      client_id: nil,
      active_sg_changed_handler: nil,
      edit_sg_changed_handler: nil,
      edit_sg_confirmed_handler: nil
    ]
  end

  def flatten_model(%IedModel{logical_devices: lds}) do
    Enum.reduce(lds, {%{}, %{}}, fn %LogicalDevice{} = ld, acc ->
      ld_p = ld.ld_name || ld.name

      Enum.reduce(ld.logical_nodes, acc, fn %LogicalNode{} = ln, acc2 ->
        Enum.reduce(ln.data_objects, acc2, fn %DataObject{} = dobj, acc3 ->
          collect_do("#{ld_p}/#{ln.name}.#{dobj.name}", ld_p, ln.name, dobj.name, dobj, acc3)
        end)
      end)
    end)
  end

  def init_sgcbs(%IedModel{} = model) do
    for ld <- model.logical_devices,
        ln <- ld.logical_nodes,
        %SettingGroupControlBlock{} = sg <- [ln.sgcb],
        into: %{} do
      ld_p = ld.ld_name || ld.name
      ref = "#{ld_p}/#{ln.name}$SP$SGCB"

      {ref,
       %SgcbInstance{
         sgcb_ref: ref,
         ld_name: ld_p,
         ln_name: ln.name,
         act_sg: sg.act_sg,
         num_of_sgs: sg.num_of_sgs,
         edit_sg: sg.edit_sg,
         cnf_edit: sg.cnf_edit,
         l_act_tm: sg.timestamp,
         resv_tms: sg.resv_tms
       }}
    end
  end

  def read_sgcb(sgcbs, ref) do
    case resolve_sgcb(sgcbs, ref) do
      {nil, _} ->
        {:error, 10}

      {i, nil} ->
        {:ok,
         MmsValue.new_structure([
           MmsValue.new_unsigned(i.num_of_sgs),
           MmsValue.new_unsigned(i.act_sg),
           MmsValue.new_unsigned(i.edit_sg),
           MmsValue.new_boolean(i.cnf_edit),
           MmsValue.new_utc_time(Timestamp.from_ms(i.l_act_tm)),
           MmsValue.new_unsigned(i.resv_tms)
         ])}

      {i, "NumOfSG"} ->
        {:ok, MmsValue.new_unsigned(i.num_of_sgs)}

      {i, "ActSG"} ->
        {:ok, MmsValue.new_unsigned(i.act_sg)}

      {i, "EditSG"} ->
        {:ok, MmsValue.new_unsigned(i.edit_sg)}

      {i, "CnfEdit"} ->
        {:ok, MmsValue.new_boolean(i.cnf_edit)}

      {i, "LActTm"} ->
        {:ok, MmsValue.new_utc_time(Timestamp.from_ms(i.l_act_tm))}

      {i, "ResvTms"} ->
        {:ok, MmsValue.new_unsigned(i.resv_tms)}

      _ ->
        {:error, 10}
    end
  end

  def write_sgcb(sgcbs, ref, %MmsValue{} = val, cid) do
    case resolve_sgcb(sgcbs, ref) do
      {nil, _} ->
        {{:error, 10}, sgcbs}

      {i, "ActSG"} ->
        if is_integer(val.value) and val.value >= 1 and val.value <= i.num_of_sgs do
          ok? =
            if is_function(i.active_sg_changed_handler, 2),
              do: i.active_sg_changed_handler.(i.sgcb_ref, val.value) == :ok,
              else: true

          if ok?,
            do:
              {:ok,
               Map.put(sgcbs, i.sgcb_ref, %{
                 i
                 | act_sg: val.value,
                   l_act_tm: System.os_time(:millisecond)
               })},
            else: {{:error, 11}, sgcbs}
        else
          {{:error, 11}, sgcbs}
        end

      {i, "EditSG"} ->
        if is_integer(val.value) and val.value >= 0 and val.value <= i.num_of_sgs do
          {:ok,
           Map.put(sgcbs, i.sgcb_ref, %{
             i
             | edit_sg: val.value,
               client_id: if(val.value == 0, do: nil, else: cid)
           })}
        else
          {{:error, 11}, sgcbs}
        end

      {i, "CnfEdit"} ->
        if val.value == true and i.edit_sg != 0,
          do:
            {:ok, Map.put(sgcbs, i.sgcb_ref, %{i | cnf_edit: true, edit_sg: 0, client_id: nil})},
          else: {{:error, 9}, sgcbs}

      _ ->
        {{:error, 9}, sgcbs}
    end
  end

  def read_structured_or_leaf(mms_index, values, mms_ref) do
    case Map.get(mms_index, mms_ref) do
      nil ->
        prefix = mms_ref <> "$"

        matching =
          mms_index
          |> Enum.filter(fn {k, _} -> String.starts_with?(k, prefix) end)
          |> Enum.sort_by(&elem(&1, 0))

        if matching == [], do: {:error, 10}, else: {:ok, build_nested(matching, prefix, values)}

      attr_ref ->
        case Map.get(values, attr_ref) do
          nil -> {:error, 10}
          val -> {:ok, val}
        end
    end
  end

  def build_type_spec(mms_index, values, mms_ref) do
    case read_structured_or_leaf(mms_index, values, mms_ref) do
      {:ok, val} -> val_to_spec(val)
      _ -> nil
    end
  end

  def paginate_names(names, continue_after) do
    sorted = names |> Enum.uniq() |> Enum.sort()

    filtered =
      if continue_after, do: Enum.drop_while(sorted, &(&1 <= continue_after)), else: sorted

    {page, rest} = Enum.split(filtered, 100)
    {page, rest != []}
  end

  defp build_nested(entries, prefix, values) do
    entries
    |> Enum.group_by(fn {k, _} ->
      k |> String.replace_prefix(prefix, "") |> String.split("$", parts: 2) |> hd()
    end)
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.map(fn {child, items} ->
      cp = prefix <> child

      case items do
        [{^cp, attr_ref}] -> Map.get(values, attr_ref, MmsValue.new_boolean(false))
        _ -> build_nested(items, cp <> "$", values)
      end
    end)
    |> MmsValue.new_structure()
  end

  defp val_to_spec(%MmsValue{type: :structure, value: els}),
    do: %MmsTypeSpec{type: :structure, elements: Enum.map(els, &val_to_spec/1)}

  defp val_to_spec(%MmsValue{type: t, bit_size: bs}), do: %MmsTypeSpec{type: t, size: bs}

  defp resolve_sgcb(sgcbs, ref) do
    case Map.get(sgcbs, ref) do
      %SgcbInstance{} = i ->
        {i, nil}

      nil ->
        case String.split(ref, "$") do
          parts when length(parts) >= 4 ->
            {Map.get(sgcbs, parts |> Enum.drop(-1) |> Enum.join("$")), List.last(parts)}

          _ ->
            {nil, nil}
        end
    end
  end

  defp collect_do(ap, lp, ln, dp, %DataObject{data_objects: dos, data_attributes: das}, acc) do
    acc =
      Enum.reduce(dos, acc, fn d, a ->
        collect_do("#{ap}.#{d.name}", lp, ln, "#{dp}$#{d.name}", d, a)
      end)

    Enum.reduce(das, acc, fn da, a ->
      collect_da("#{ap}.#{da.name}", lp, ln, "#{dp}$#{da.name}", da, a)
    end)
  end

  defp collect_da(
         ap,
         lp,
         ln,
         dp,
         %DataAttribute{sub_attributes: [], mms_value: val, type: t, fc: fc},
         {vals, idx}
       ) do
    mms_ref = "#{lp}/#{ln}$#{FunctionalConstraint.to_string(fc)}$#{dp}"
    {Map.put(vals, ap, val || Model.default_mms_value(t)), Map.put(idx, mms_ref, ap)}
  end

  defp collect_da(ap, lp, ln, dp, %DataAttribute{sub_attributes: subs}, acc) do
    Enum.reduce(subs, acc, fn s, a ->
      collect_da("#{ap}.#{s.name}", lp, ln, "#{dp}$#{s.name}", s, a)
    end)
  end
end
