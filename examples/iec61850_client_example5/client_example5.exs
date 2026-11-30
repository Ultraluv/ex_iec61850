# Example: iec61850 client example5
# Usage: mix run examples/iec61850_client_example5/client_example5.exs [host] [port]
alias ExIEC61850.IEC61850.Client.IedConnection

{host, port} =
  case System.argv() do
    [h, p | _] -> {h, String.to_integer(p)}
    [h] -> {h, 102}
    [] -> {"127.0.0.1", 102}
  end

{:ok, conn} = IedConnection.create()
:ok = IedConnection.connect(conn, host, port)
{:ok, dir} = IedConnection.get_data_set_directory(conn, "simpleIOGenericIO/LLN0.Events")
IO.inspect(dir, label: "DataSet Directory")
:ok = IedConnection.close(conn)
