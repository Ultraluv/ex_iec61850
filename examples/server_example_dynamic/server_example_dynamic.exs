# Example: server example dynamic
# Usage: mix run examples/server_example_dynamic/server_example_dynamic.exs [port]
alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
alias ExIEC61850.IEC61850.Server.Impl.IedServer

port = System.argv() |> List.first("102") |> String.to_integer()
model = DynamicModel.create_ied_model("dynamicIO")
{model, ld} = DynamicModel.create_logical_device("LD0", model)
{ld, lln0} = DynamicModel.create_logical_node("LLN0", ld)
{lln0, _} = Cdc.lpl_create("NamPlt", lln0)
{lln0, _} = Cdc.mv_create("AnIn1", lln0, Cdc.option_desc())
ld = %{ld | logical_nodes: [lln0]}
model = %{model | logical_devices: [ld]}

{:ok, server} = IedServer.create(model)
:ok = IedServer.start(server, port)
IO.puts("server_example_dynamic listening on port #{port}")
Process.sleep(:infinity)
