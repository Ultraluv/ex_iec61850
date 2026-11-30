# Example: server example logging
# Usage: mix run examples/server_example_logging/server_example_logging.exs [port]
alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
alias ExIEC61850.IEC61850.Server.Impl.IedServer

port = System.argv() |> List.first("102") |> String.to_integer()
model = DynamicModel.create_ied_model("simpleIO")
{model, ld} = DynamicModel.create_logical_device("GenericIO", model)
{ld, lln0} = DynamicModel.create_logical_node("LLN0", ld)
{lln0, _} = Cdc.mv_create("AnIn1", lln0)
{lln0, _} = DynamicModel.create_log("GeneralLog", lln0)

{lln0, _} =
  DynamicModel.create_log_control_block(
    "LogCB1",
    lln0,
    "simpleIOGenericIO/LLN0$DS1",
    "simpleIOGenericIO/LLN0$GeneralLog",
    1,
    0,
    true,
    true
  )

ld = %{ld | logical_nodes: [lln0]}
model = %{model | logical_devices: [ld]}

{:ok, server} = IedServer.create(model)
:ok = IedServer.start(server, port)
IO.puts("server_example_logging listening on port #{port}")

Stream.interval(2000)
|> Enum.each(fn i ->
  IedServer.update_float_attribute_value(server, "simpleIOGenericIO/LLN0.AnIn1.mag.f", i * 1.5)
end)
