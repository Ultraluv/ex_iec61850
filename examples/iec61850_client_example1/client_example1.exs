# Example: iec61850 client example1
# Run with: mix run examples/iec61850_client_example1/client_example1.exs [host] [port]

alias ExIEC61850.IEC61850.Client.IedConnection

{host, port} =
  case System.argv() do
    [h, p | _] -> {h, String.to_integer(p)}
    [h] -> {h, 102}
    [] -> {"127.0.0.1", 102}
  end

{:ok, conn} = IedConnection.create()
:ok = IedConnection.connect(conn, host, port)

{:ok, lds} = IedConnection.get_logical_device_list(conn)
IO.inspect(lds, label: "Logical Devices")

{:ok, val} = IedConnection.read_float_value(conn, "simpleIOGenericIO/GGIO1.AnIn1.mag.f", :mx)
IO.puts("AnIn1.mag.f = #{val}")

:ok = IedConnection.close(conn)
