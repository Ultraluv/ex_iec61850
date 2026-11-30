# Example: server example setting groups
# Usage: mix run examples/server_example_setting_groups/server_example_sg.exs [port]
alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
alias ExIEC61850.IEC61850.Server.Impl.IedServer

port = System.argv() |> List.first("102") |> String.to_integer()
model = DynamicModel.create_ied_model("simpleIO")
{model, ld} = DynamicModel.create_logical_device("GenericIO", model)
{ld, lln0} = DynamicModel.create_logical_node("LLN0", ld)
{lln0, _} = DynamicModel.create_setting_group_control_block(lln0, 1, 5)
{lln0, _} = Cdc.asg_create("SetMag1", lln0)
ld = %{ld | logical_nodes: [lln0]}
model = %{model | logical_devices: [ld]}

{:ok, server} = IedServer.create(model)

IedServer.set_active_setting_group_changed_handler(
  server,
  "simpleIOGenericIO/LLN0$SP$SGCB",
  fn _ref, sg ->
    IO.puts("[SGCB] Active SG changed to #{sg}")
    :ok
  end
)

:ok = IedServer.start(server, port)
IO.puts("server_example_setting_groups listening on port #{port}")
Process.sleep(:infinity)
