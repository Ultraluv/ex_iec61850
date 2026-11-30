# Example: iec61850 client example ClientGooseControl
# Usage: mix run examples/iec61850_client_example_ClientGooseControl/client_example_ClientGooseControl.exs [host] [port]
alias ExIEC61850.IEC61850.Client.IedConnection

{host, port} =
  case System.argv() do
    [h, p | _] -> {h, String.to_integer(p)}
    [h] -> {h, 102}
    [] -> {"127.0.0.1", 102}
  end

{:ok, conn} = IedConnection.create()
:ok = IedConnection.connect(conn, host, port)

IO.inspect(IedConnection.read_object(conn, "simpleIOGenericIO/LLN0.gcbAnalogValues", :go),
  label: "GoCB"
)

:ok = IedConnection.close(conn)
