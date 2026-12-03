defmodule ExIEC61850.IEC61850.Server.MmsMapping.Control do
  @moduledoc "IEC 61850 server control state machine (Direct, SBO, SBOw, Cancel, CommandTermination)."

  alias ExIEC61850.IEC61850.Common.{ControlAddCause, ControlModel}
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue
  alias ExIEC61850.Telemetry

  defmodule ControlObject do
    defstruct [
      :do_ref,
      ctl_model: :status_only,
      state: :unselected,
      selected_by: nil,
      selected_at_ms: 0,
      sbo_timeout_ms: 15_000,
      control_handler: nil,
      perform_check_handler: nil
    ]
  end

  def init_from_model(model) do
    for ld <- model.logical_devices,
        ln <- ld.logical_nodes,
        dobj <- ln.data_objects,
        has_control?(dobj),
        into: %{} do
      do_ref = "#{ld.ld_name || ld.name}/#{ln.name}.#{dobj.name}"

      cm =
        case Enum.find(dobj.data_attributes, &(&1.name == "ctlModel")) do
          %{mms_value: %MmsValue{value: v}} when is_integer(v) -> ControlModel.from_int(v)
          _ -> :direct_normal
        end

      {do_ref, %ControlObject{do_ref: do_ref, ctl_model: cm}}
    end
  end

  def handle_sbo_read(controls, do_ref, cid) do
    case Map.get(controls, do_ref) do
      nil ->
        {{:error, 10}, controls}

      %ControlObject{ctl_model: m} = ctl when m in [:sbo_normal, :sbo_enhanced] ->
        ctl = expire(ctl)

        cond do
          ctl.state == :selected and ctl.selected_by != cid ->
            {{:ok, MmsValue.new_visible_string("")}, controls}

          check_ok?(ctl, MmsValue.new_boolean(true), false) ->
            {{:ok, MmsValue.new_visible_string(do_ref)},
             Map.put(controls, do_ref, %{
               ctl
               | state: :selected,
                 selected_by: cid,
                 selected_at_ms: System.monotonic_time(:millisecond)
             })}

          true ->
            {{:ok, MmsValue.new_visible_string("")}, controls}
        end

      _ ->
        {{:error, 9}, controls}
    end
  end

  def handle_write(controls, do_ref, svc_attr, %MmsValue{} = payload, cid, telemetry_context \\ %{}) do
    case Map.get(controls, do_ref) do
      nil ->
        {{:error, 10}, controls, []}

      %ControlObject{ctl_model: :status_only} ->
        {{:error, 9}, controls, []}

      %ControlObject{} = ctl ->
        do_write(expire(ctl), controls, do_ref, svc_attr, payload, cid, telemetry_context)
    end
  end

  defp do_write(ctl, controls, do_ref, "SBOw", payload, cid, _ctx) do
    if ctl.ctl_model in [:sbo_normal, :sbo_enhanced] do
      val = extract_val(payload)
      t? = extract_test(payload)

      cond do
        ctl.state == :selected and ctl.selected_by != cid ->
          {{:error, 2}, controls, []}

        check_ok?(ctl, val, t?) ->
          {:ok,
           Map.put(controls, do_ref, %{
             ctl
             | state: :selected,
               selected_by: cid,
               selected_at_ms: System.monotonic_time(:millisecond)
           }), []}

        true ->
          {{:error, 11}, controls, []}
      end
    else
      {{:error, 9}, controls, []}
    end
  end

  defp do_write(ctl, controls, do_ref, "Oper", payload, cid, ctx) do
    val = extract_val(payload)
    t? = extract_test(payload)
    sbo? = ctl.ctl_model in [:sbo_normal, :sbo_enhanced]
    enh? = ctl.ctl_model in [:direct_enhanced, :sbo_enhanced]

    cond do
      sbo? and (ctl.state != :selected or ctl.selected_by != cid) ->
        {{:error, 9}, controls,
         if(enh?,
           do: [
             {:command_termination, cid, do_ref, false,
              ControlAddCause.to_int(:object_not_selected)}
           ],
           else: []
         )}

      not check_ok?(ctl, val, t?) ->
        {{:error, 11}, controls, []}

      true ->
        res =
          if is_function(ctl.control_handler, 3),
            do: ctl.control_handler.(do_ref, val, t?),
            else: :ok

        Telemetry.execute(
          [:ex_iec61850, :server, :control, :executed],
          %{count: 1},
          Telemetry.merge_context(ctx, %{
            object_reference: do_ref,
            result: res
          })
        )

        upd = %{ctl | state: :unselected, selected_by: nil}

        case res do
          :ok ->
            {:ok, Map.put(controls, do_ref, upd),
             [{:update_status, do_ref, val}] ++
               if(enh?,
                 do: [{:command_termination, cid, do_ref, true, ControlAddCause.to_int(:none)}],
                 else: []
               )}

          _ ->
            {{:error, 11}, Map.put(controls, do_ref, upd),
             if(enh?,
               do: [{:command_termination, cid, do_ref, false, ControlAddCause.to_int(:unknown)}],
               else: []
             )}
        end
    end
  end

  defp do_write(ctl, controls, do_ref, "Cancel", _payload, cid, _ctx) do
    if ctl.state == :selected and ctl.selected_by == cid,
      do: {:ok, Map.put(controls, do_ref, %{ctl | state: :unselected, selected_by: nil}), []},
      else: {{:error, 9}, controls, []}
  end

  defp do_write(_, controls, _, _, _, _, _), do: {{:error, 9}, controls, []}

  defp expire(%ControlObject{state: :selected} = c),
    do:
      if(System.monotonic_time(:millisecond) - c.selected_at_ms > c.sbo_timeout_ms,
        do: %{c | state: :unselected, selected_by: nil},
        else: c
      )

  defp expire(c), do: c
  defp check_ok?(%{perform_check_handler: nil}, _, _), do: true
  defp check_ok?(%{perform_check_handler: f, do_ref: r}, v, t), do: f.(r, v, t) == :ok
  defp extract_val(%MmsValue{type: :structure, value: [v | _]}), do: v
  defp extract_val(v), do: v

  defp extract_test(%MmsValue{type: :structure, value: items}) when length(items) >= 5,
    do: match?(%MmsValue{type: :boolean, value: true}, Enum.at(items, 4))

  defp extract_test(_), do: false

  defp has_control?(dobj),
    do:
      Enum.any?(dobj.data_attributes, &(&1.name == "ctlModel")) or
        Enum.any?(dobj.data_objects, &(&1.name == "Oper"))
end
