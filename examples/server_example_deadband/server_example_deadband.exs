# Example: server example deadband
# Usage: mix run examples/server_example_deadband/server_example_deadband.exs [port]

alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
alias ExIEC61850.IEC61850.Server.Impl.IedServer
alias ExIEC61850.Mms.IsoMms.Common.MmsValue

port = Enum.at(System.argv(), 0, "102") |> String.to_integer()

model = DynamicModel.create_ied_model("testmodel")
{model, ld} = DynamicModel.create_logical_device("GenericIO", model)
{ld, ln} = DynamicModel.create_logical_node("GGIO1", ld)
{ln, _} = Cdc.mv_create("AnIn1", ln)
ld = %{ld | logical_nodes: [ln]}
model = %{model | logical_devices: [ld]}

{:ok, server} = IedServer.create(model)
:ok = IedServer.start(server, port)
IO.puts("server_example_deadband listening on port #{port}")

deadband = 0.05

Enum.reduce(1..1000, 0.0, fn step, last_reported ->
  val = :math.sin(step * 0.1)

  next_reported =
    if abs(val - last_reported) >= deadband do
      IedServer.update_attribute_value(
        server,
        "testmodelGenericIO/GGIO1.AnIn1.mag.f",
        MmsValue.new_float(val)
      )

      val
    else
      last_reported
    end

  Process.sleep(200)
  next_reported
end)
