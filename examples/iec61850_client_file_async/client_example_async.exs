# Example: iec61850 client file async
# Usage: mix run examples/iec61850_client_file_async/client_example_async.exs [host] [port]
alias ExIEC61850.IEC61850.Client.IedConnection

{host, port} =
  case System.argv() do
    [h, p | _] -> {h, String.to_integer(p)}
    [h] -> {h, 102}
    [] -> {"127.0.0.1", 102}
  end

parent = self()
{:ok, conn} = IedConnection.create()
:ok = IedConnection.connect(conn, host, port)

{:ok, _} =
  IedConnection.get_file_directory_async(conn, "", fn _ref, res ->
    IO.inspect(res, label: "Async File Dir")
    send(parent, :done)
  end)

receive do
  :done -> :ok
after
  3000 -> :ok
end

:ok = IedConnection.close(conn)
