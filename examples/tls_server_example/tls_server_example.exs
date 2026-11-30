# Example: tls server example
# Usage: mix run examples/tls_server_example/tls_server_example.exs [port]

alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
alias ExIEC61850.IEC61850.Server.Impl.IedServer

port = System.argv() |> List.first("3782") |> String.to_integer()
model = DynamicModel.create_ied_model("simpleIO")
{model, ld} = DynamicModel.create_logical_device("GenericIO", model)
{ld, ln} = DynamicModel.create_logical_node("GGIO1", ld)
{ln, _} = Cdc.mv_create("AnIn1", ln)
ld = %{ld | logical_nodes: [ln]}
model = %{model | logical_devices: [ld]}

tls_options = [
  certfile: Path.join(__DIR__, "server_CA1_1.pem"),
  keyfile: Path.join(__DIR__, "server_CA1_1.key"),
  cacertfile: Path.join(__DIR__, "root_CA1.pem"),
  verify: :verify_none
]

{:ok, server} = IedServer.create(model, tls_options: tls_options)
:ok = IedServer.start(server, port)
IO.puts("tls_server_example listening (TLS) on port #{port}")
Process.sleep(:infinity)
