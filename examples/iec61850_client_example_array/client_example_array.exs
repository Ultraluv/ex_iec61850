# Example: iec61850 client example array
# Usage: mix run examples/iec61850_client_example_array/client_example_array.exs [host] [port]
alias ExIEC61850.IEC61850.Client.IedConnection

{host, port} =
  case System.argv() do
    [h, p | _] -> {h, String.to_integer(p)}
    [h] -> {h, 102}
    [] -> {"127.0.0.1", 102}
  end

{:ok, conn} = IedConnection.create()
:ok = IedConnection.connect(conn, host, port)

IO.inspect(IedConnection.get_variable_specification(conn, "simpleIOGenericIO/GGIO1.AnIn1", :mx),
  label: "Array/DO Spec"
)

:ok = IedConnection.close(conn)
