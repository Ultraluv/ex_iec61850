# Example: server example 61400 25
# Usage: mix run examples/server_example_61400_25/server_example_61400_25.exs [port]
alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
alias ExIEC61850.IEC61850.Server.Impl.IedServer

port = System.argv() |> List.first("102") |> String.to_integer()
model = DynamicModel.create_ied_model("WTUR")
{model, ld} = DynamicModel.create_logical_device("WTUR1", model)
{ld, ln} = DynamicModel.create_logical_node("WTUR1", ld)
{ln, _} = Cdc.mv_create("W", ln)
{ln, _} = Cdc.ins_create("TurSt", ln)
ld = %{ld | logical_nodes: [ln]}
model = %{model | logical_devices: [ld]}

{:ok, server} = IedServer.create(model)
:ok = IedServer.start(server, port)
IO.puts("server_example_61400_25 listening on port #{port}")
Process.sleep(:infinity)
