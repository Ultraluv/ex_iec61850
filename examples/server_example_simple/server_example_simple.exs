# Example: server example simple
# Usage: mix run examples/server_example_simple/server_example_simple.exs [port]
alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
alias ExIEC61850.IEC61850.Server.Impl.IedServer

port = System.argv() |> List.first("102") |> String.to_integer()
model = DynamicModel.create_ied_model("simpleIO")
{model, ld} = DynamicModel.create_logical_device("GenericIO", model)
{ld, ln} = DynamicModel.create_logical_node("GGIO1", ld)
{ln, _} = Cdc.mv_create("AnIn1", ln)
{ln, _} = Cdc.sps_create("Ind1", ln)
ld = %{ld | logical_nodes: [ln]}
model = %{model | logical_devices: [ld]}

{:ok, server} = IedServer.create(model)
:ok = IedServer.start(server, port)
IO.puts("server_example_simple listening on port #{port}")
Process.sleep(:infinity)
