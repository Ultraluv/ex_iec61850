# Example: server example threadless
# Usage: mix run examples/server_example_threadless/server_example_threadless.exs [port]

alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
alias ExIEC61850.IEC61850.Server.Impl.IedServer
alias ExIEC61850.Mms.IsoMms.Common.MmsValue

port = Enum.at(System.argv(), 0, "102") |> String.to_integer()

model = DynamicModel.create_ied_model("simpleIO")
{model, ld} = DynamicModel.create_logical_device("GenericIO", model)
{ld, ln} = DynamicModel.create_logical_node("GGIO1", ld)
{ln, _} = Cdc.mv_create("AnIn1", ln)
{ln, _} = Cdc.spc_create("SPCSO1", ln)
ld = %{ld | logical_nodes: [ln]}
model = %{model | logical_devices: [ld]}

{:ok, server} = IedServer.create(model)

:ok =
  IedServer.set_control_handler(server, "simpleIOGenericIO/GGIO1.SPCSO1", fn _action,
                                                                             val,
                                                                             _test ->
    IO.puts("Received binary control command: #{inspect(val)}")
    IedServer.update_attribute_value(server, "simpleIOGenericIO/GGIO1.SPCSO1.stVal", val)
    :ok
  end)

:ok = IedServer.start(server, port)
IO.puts("server_example_threadless listening on port #{port}")

Enum.each(Stream.iterate(0.0, &(&1 + 0.1)), fn t ->
  IedServer.update_attribute_value(
    server,
    "simpleIOGenericIO/GGIO1.AnIn1.mag.f",
    MmsValue.new_float(:math.sin(t))
  )

  Process.sleep(100)
end)
