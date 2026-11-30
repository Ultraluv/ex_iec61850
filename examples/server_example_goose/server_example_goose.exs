# Example: server example goose
# Usage: mix run examples/server_example_goose/server_example_goose.exs [interface] [port]
alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
alias ExIEC61850.IEC61850.Common.PhyComAddress
alias ExIEC61850.IEC61850.Server.Impl.IedServer

{iface, port} =
  case System.argv() do
    [i, p | _] -> {i, String.to_integer(p)}
    [i] -> {i, 102}
    [] -> {"eth0", 102}
  end

model = DynamicModel.create_ied_model("simpleIO")
{model, ld} = DynamicModel.create_logical_device("GenericIO", model)
{ld, lln0} = DynamicModel.create_logical_node("LLN0", ld)
{lln0, _} = Cdc.sps_create("Ind1", lln0)
{lln0, ds} = DynamicModel.create_data_set("GooseDS", lln0, "simpleIOGenericIO")
ds = DynamicModel.create_data_set_entry(ds, "simpleIOGenericIO/LLN0.Ind1.stVal")
lln0 = %{lln0 | data_sets: [ds]}

{lln0, _} =
  DynamicModel.create_gse_control_block(
    "gcb01",
    lln0,
    "simpleIO_G1",
    "simpleIOGenericIO/LLN0$GooseDS",
    1,
    false,
    10,
    5000,
    %PhyComAddress{app_id: 0x1000}
  )

ld = %{ld | logical_nodes: [lln0]}
model = %{model | logical_devices: [ld]}

{:ok, server} = IedServer.create(model)
:ok = IedServer.set_goose_interface_id(server, iface)
:ok = IedServer.enable_goose_publishing(server)
:ok = IedServer.start(server, port)
IO.puts("server_example_goose listening on port #{port}, interface #{iface}")
Process.sleep(:infinity)
