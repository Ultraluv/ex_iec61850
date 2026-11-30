# Example: server example service tracking
# Usage: mix run examples/server_example_service_tracking/server_example_service_tracking.exs [port]
alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
alias ExIEC61850.IEC61850.Server.Impl.IedServer

port = System.argv() |> List.first("102") |> String.to_integer()
model = DynamicModel.create_ied_model("simpleIO")
{model, ld} = DynamicModel.create_logical_device("GenericIO", model)
{ld, ln} = DynamicModel.create_logical_node("LTRK1", ld)
{ln, _} = Cdc.spv_create("Spv1", ln)
{ln, _} = Cdc.cte_create("Cte1", ln)
ld = %{ld | logical_nodes: [ln]}
model = %{model | logical_devices: [ld]}

{:ok, server} = IedServer.create(model)
:ok = IedServer.start(server, port)
IO.puts("server_example_service_tracking listening on port #{port}")
Process.sleep(:infinity)
