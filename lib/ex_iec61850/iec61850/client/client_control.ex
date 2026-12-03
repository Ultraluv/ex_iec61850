defmodule ExIEC61850.IEC61850.Client.ClientControl do
  @moduledoc "IEC 61850 client control object helper (Direct, SBO, SBOw, Cancel)."

  alias ExIEC61850.IEC61850.Client.IedConnection
  alias ExIEC61850.IEC61850.Common.{ControlModel, Timestamp}
  alias ExIEC61850.Mms.IsoMms.Client.MmsClientConnection
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue
  alias ExIEC61850.Telemetry

  defstruct [
    :connection,
    :object_reference,
    ctl_model: :status_only,
    ctl_num: 0,
    or_cat: 0,
    or_ident: "",
    test_mode: false,
    interlock_check: false,
    synchro_check: false,
    command_termination_handler: nil
  ]

  @type t :: %__MODULE__{}

  def create(object_reference, connection) do
    ctl_model =
      case IedConnection.read_int32_value(connection, "#{object_reference}.ctlModel", :cf) do
        {:ok, int_val} -> ControlModel.from_int(int_val)
        _ -> :direct_normal
      end

    {:ok,
     %__MODULE__{connection: connection, object_reference: object_reference, ctl_model: ctl_model}}
  end

  def get_control_model(%__MODULE__{ctl_model: m}), do: m
  def set_origin(%__MODULE__{} = ctl, cat, ident), do: %{ctl | or_cat: cat, or_ident: ident}
  def set_ctl_num(%__MODULE__{} = ctl, num), do: %{ctl | ctl_num: num}
  def set_test_mode(%__MODULE__{} = ctl, t?), do: %{ctl | test_mode: t?}
  def set_interlock_check(%__MODULE__{} = ctl, c?), do: %{ctl | interlock_check: c?}
  def set_synchro_check(%__MODULE__{} = ctl, c?), do: %{ctl | synchro_check: c?}

  def select(%__MODULE__{} = ctl) do
    ctx = MmsClientConnection.get_telemetry_context(ctl.connection)

    Telemetry.execute(
      [:ex_iec61850, :client, :control, :select],
      %{count: 1},
      Telemetry.merge_context(ctx, %{object_reference: ctl.object_reference})
    )

    case IedConnection.read_object(ctl.connection, "#{ctl.object_reference}.SBO", :co) do
      {:ok, _} -> {:ok, true}
      err -> err
    end
  end

  def select_with_value(%__MODULE__{} = ctl, %MmsValue{} = val) do
    ctx = MmsClientConnection.get_telemetry_context(ctl.connection)

    Telemetry.execute(
      [:ex_iec61850, :client, :control, :select],
      %{count: 1},
      Telemetry.merge_context(ctx, %{object_reference: ctl.object_reference})
    )

    case IedConnection.write_object(
           ctl.connection,
           "#{ctl.object_reference}.SBOw",
           :co,
           build_payload(ctl, val, 0)
         ) do
      :ok -> {:ok, true}
      err -> err
    end
  end

  def operate(%__MODULE__{} = ctl, %MmsValue{} = val, oper_time \\ 0) do
    ctx = MmsClientConnection.get_telemetry_context(ctl.connection)

    Telemetry.execute(
      [:ex_iec61850, :client, :control, :operate],
      %{count: 1},
      Telemetry.merge_context(ctx, %{
        object_reference: ctl.object_reference,
        ctl_num: ctl.ctl_num
      })
    )

    IedConnection.write_object(
      ctl.connection,
      "#{ctl.object_reference}.Oper",
      :co,
      build_payload(ctl, val, oper_time)
    )
  end

  def cancel(%__MODULE__{} = ctl) do
    ctx = MmsClientConnection.get_telemetry_context(ctl.connection)

    Telemetry.execute(
      [:ex_iec61850, :client, :control, :cancel],
      %{count: 1},
      Telemetry.merge_context(ctx, %{object_reference: ctl.object_reference})
    )

    IedConnection.write_object(
      ctl.connection,
      "#{ctl.object_reference}.Cancel",
      :co,
      build_payload(ctl, MmsValue.new_boolean(false), 0)
    )
  end

  defp build_payload(ctl, ctl_val, oper_time) do
    ts = if oper_time == 0, do: Timestamp.now(), else: Timestamp.from_ms(oper_time)

    origin =
      MmsValue.new_structure([
        MmsValue.new_integer(ctl.or_cat),
        MmsValue.new_octet_string(ctl.or_ident)
      ])

    check =
      Bitwise.bor(if(ctl.synchro_check, do: 2, else: 0), if(ctl.interlock_check, do: 1, else: 0))

    MmsValue.new_structure([
      ctl_val,
      origin,
      MmsValue.new_unsigned(ctl.ctl_num),
      MmsValue.new_utc_time(ts),
      MmsValue.new_boolean(ctl.test_mode),
      MmsValue.new_bit_string(2, check)
    ])
  end
end
