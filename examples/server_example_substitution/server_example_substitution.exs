# Example: server example substitution
# Usage: mix run examples/server_example_substitution/server_example_substitution.exs [port]

alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
alias ExIEC61850.IEC61850.Server.Impl.IedServer
alias ExIEC61850.Mms.IsoMms.Common.MmsValue

port = Enum.at(System.argv(), 0, "102") |> String.to_integer()

model = DynamicModel.create_ied_model("simpleIO")
{model, ld} = DynamicModel.create_logical_device("GenericIO", model)
{ld, ln} = DynamicModel.create_logical_node("GGIO1", ld)
{ln, _} = Cdc.mv_create("AnIn1", ln)
{ln, _} = Cdc.sps_create("Ind1", ln)
ld = %{ld | logical_nodes: [ln]}
model = %{model | logical_devices: [ld]}

{:ok, server} = IedServer.create(model)

:ok =
  IedServer.set_write_access_handler(server, "simpleIOGenericIO/GGIO1.AnIn1.subEna", fn _ref,
                                                                                        val ->
    IO.puts("Substitution state changed for AnIn1: #{inspect(val)}")
    :ok
  end)

:ok = IedServer.start(server, port)
IO.puts("server_example_substitution listening on port #{port}")

Enum.each(Stream.iterate(0, &(&1 + 1)), fn i ->
  IedServer.update_attribute_value(
    server,
    "simpleIOGenericIO/GGIO1.AnIn1.mag.f",
    MmsValue.new_float(:math.sin(i * 0.2))
  )

  Process.sleep(500)
end)
