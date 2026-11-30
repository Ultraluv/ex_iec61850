# Example: tls client example
# Usage: mix run examples/tls_client_example/tls_client_example.exs [host] [port]
alias ExIEC61850.IEC61850.Client.IedConnection
alias ExIEC61850.Mms.IsoCommon.IsoConnectionParameters

{host, port} =
  case System.argv() do
    [h, p | _] -> {h, String.to_integer(p)}
    [h] -> {h, 3782}
    [] -> {"127.0.0.1", 3782}
  end

params = %IsoConnectionParameters{
  hostname: host,
  tcp_port: port,
  auth_mechanism: :tls,
  tls_options: [verify: :verify_none]
}

{:ok, conn} = IedConnection.create_ex(params)
:ok = IedConnection.connect(conn, host, port)
{:ok, lds} = IedConnection.get_logical_device_list(conn)
IO.inspect(lds, label: "TLS Logical Devices")
:ok = IedConnection.close(conn)
