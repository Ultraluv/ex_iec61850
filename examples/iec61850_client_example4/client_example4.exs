# Example: iec61850 client example4
# Usage: mix run examples/iec61850_client_example4/client_example4.exs [host] [port]
alias ExIEC61850.IEC61850.Client.IedConnection

{host, port} =
  case System.argv() do
    [h, p | _] -> {h, String.to_integer(p)}
    [h] -> {h, 102}
    [] -> {"127.0.0.1", 102}
  end

{:ok, conn} = IedConnection.create()
:ok = IedConnection.connect(conn, host, port)

:ok =
  IedConnection.create_data_set(conn, "simpleIOGenericIO/LLN0.DynDS", [
    {"simpleIOGenericIO/GGIO1.AnIn1.mag.f", :mx}
  ])

{:ok, ds} = IedConnection.read_data_set_values(conn, "simpleIOGenericIO/LLN0.DynDS")
IO.inspect(ds, label: "Dynamic DataSet")
:ok = IedConnection.delete_data_set(conn, "simpleIOGenericIO/LLN0.DynDS")
:ok = IedConnection.close(conn)
