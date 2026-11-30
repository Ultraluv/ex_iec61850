# Example: server example access control
# Usage: mix run examples/server_example_access_control/server_example_access_control.exs [port]
alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
alias ExIEC61850.IEC61850.Server.Impl.IedServer

port = System.argv() |> List.first("102") |> String.to_integer()
model = DynamicModel.create_ied_model("simpleIO")
{model, ld} = DynamicModel.create_logical_device("GenericIO", model)
{ld, ln} = DynamicModel.create_logical_node("GGIO1", ld)
{ln, _} = Cdc.ing_create("IntSet1", ln)
ld = %{ld | logical_nodes: [ln]}
model = %{model | logical_devices: [ld]}

{:ok, server} = IedServer.create(model)

IedServer.set_write_access_handler(server, "simpleIOGenericIO/GGIO1.IntSet1.setVal", fn ref,
                                                                                        val ->
  IO.puts("[WriteAccess] #{ref} = #{inspect(val)}")
  :ok
end)

:ok = IedServer.start(server, port)
IO.puts("server_example_access_control listening on port #{port}")
Process.sleep(:infinity)
