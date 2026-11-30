# Example: server example complex array
# Usage: mix run examples/server_example_complex_array/server_example_ca.exs [port]
alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
alias ExIEC61850.IEC61850.Server.Impl.IedServer

port = System.argv() |> List.first("102") |> String.to_integer()
model = DynamicModel.create_ied_model("simpleIO")
{model, ld} = DynamicModel.create_logical_device("GenericIO", model)
{ld, ln} = DynamicModel.create_logical_node("MMXU1", ld)
{ln, _} = Cdc.wye_create("PhV", ln)
{ln, _} = Cdc.del_create("PPV", ln)
{ln, _} = Cdc.hst_create("Hst1", ln, 0, 16)
ld = %{ld | logical_nodes: [ln]}
model = %{model | logical_devices: [ld]}

{:ok, server} = IedServer.create(model)
:ok = IedServer.start(server, port)
IO.puts("server_example_complex_array listening on port #{port}")
Process.sleep(:infinity)
