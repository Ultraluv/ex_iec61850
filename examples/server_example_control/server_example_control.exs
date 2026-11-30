# Example: server example control
# Usage: mix run examples/server_example_control/server_example_control.exs [port]
alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
alias ExIEC61850.IEC61850.Server.Impl.IedServer

port = System.argv() |> List.first("102") |> String.to_integer()
model = DynamicModel.create_ied_model("simpleIO")
{model, ld} = DynamicModel.create_logical_device("GenericIO", model)
{ld, ln} = DynamicModel.create_logical_node("GGIO1", ld)
{ln, _} = Cdc.spc_create("SPCSO1", ln)
{ln, _} = Cdc.dpc_create("DPCSO1", ln)
ld = %{ld | logical_nodes: [ln]}
model = %{model | logical_devices: [ld]}

{:ok, server} = IedServer.create(model)

IedServer.set_control_handler(server, "simpleIOGenericIO/GGIO1.SPCSO1", fn ref, val, test? ->
  IO.puts("[Control] #{ref} val=#{inspect(val)} test=#{test?}")
  :ok
end)

:ok = IedServer.start(server, port)
IO.puts("server_example_control listening on port #{port}")
Process.sleep(:infinity)
