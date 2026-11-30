# Example: server example basic io
# Run with: mix run examples/server_example_basic_io/server_example_basic_io.exs

ExIEC61850.Telemetry.attach_default_logger(level: :info)

alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
alias ExIEC61850.IEC61850.Common.{ReportOptions, TriggerOptions}
alias ExIEC61850.IEC61850.Server.Impl.IedServer

model = DynamicModel.create_ied_model("simpleIO")
{model, ld} = DynamicModel.create_logical_device("GenericIO", model)
{ld, ln} = DynamicModel.create_logical_node("GGIO1", ld)
{ln, _} = Cdc.mv_create("AnIn1", ln)
{ln, _} = Cdc.spc_create("SPCSO1", ln)

{ln, ds} = DynamicModel.create_data_set("Events", ln, "simpleIOGenericIO")
ds = DynamicModel.create_data_set_entry(ds, "simpleIOGenericIO/GGIO1.AnIn1.mag.f")
ln = %{ln | data_sets: [ds]}

{ln, _} =
  DynamicModel.create_report_control_block(
    "EventsRCB",
    ln,
    "simpleIOGenericIO/GGIO1$RP$EventsRCB",
    false,
    "simpleIOGenericIO/GGIO1$Events",
    1,
    TriggerOptions.data_changed() + TriggerOptions.gi(),
    ReportOptions.seq_num() + ReportOptions.data_set()
  )

ld = %{ld | logical_nodes: [ln]}
model = %{model | logical_devices: [ld]}

port = System.argv() |> List.first("102") |> String.to_integer()
{:ok, server} = IedServer.create(model)
:ok = IedServer.start(server, port)
IO.puts("IEC 61850 Server started on port #{port}")

IedServer.set_control_handler(server, "simpleIOGenericIO/GGIO1.SPCSO1", fn ref, val, _test ->
  IO.puts("Control command received for #{ref}: #{inspect(val)}")
  :ok
end)

Stream.interval(1000)
|> Enum.each(fn i ->
  IedServer.update_float_attribute_value(
    server,
    "simpleIOGenericIO/GGIO1.AnIn1.mag.f",
    220.0 + :math.sin(i / 5)
  )
end)
