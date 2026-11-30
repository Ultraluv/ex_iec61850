# Example: iec61850 client example log
# Usage: mix run examples/iec61850_client_example_log/client_example_log.exs [host] [port]
alias ExIEC61850.IEC61850.Client.IedConnection

{host, port} =
  case System.argv() do
    [h, p | _] -> {h, String.to_integer(p)}
    [h] -> {h, 102}
    [] -> {"127.0.0.1", 102}
  end

{:ok, conn} = IedConnection.create()
:ok = IedConnection.connect(conn, host, port)

{:ok, entries} = IedConnection.query_log_by_time(conn, "simpleIOGenericIO/LLN0.GeneralLog", 0, 0)
IO.inspect(entries, label: "Log Entries")

:ok = IedConnection.close(conn)
