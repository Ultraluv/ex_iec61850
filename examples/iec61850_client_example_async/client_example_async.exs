# Example: iec61850 client example async
# Usage: mix run examples/iec61850_client_example_async/client_example_async.exs [host] [port]
alias ExIEC61850.IEC61850.Client.IedConnection

{host, port} =
  case System.argv() do
    [h, p | _] -> {h, String.to_integer(p)}
    [h] -> {h, 102}
    [] -> {"127.0.0.1", 102}
  end

parent = self()
{:ok, conn} = IedConnection.create()

{:ok, _} =
  IedConnection.connect_async(conn, host, port, fn _ref, res -> send(parent, {:conn, res}) end)

receive do
  {:conn, :ok} ->
    {:ok, _} =
      IedConnection.read_object_async(conn, "simpleIOGenericIO/GGIO1.AnIn1.mag.f", :mx, fn _ref,
                                                                                           res ->
        IO.inspect(res, label: "Async Read")
        send(parent, :done)
      end)

    receive do
      :done -> :ok
    after
      3000 -> :ok
    end
after
  5000 -> IO.puts("Connect timeout")
end

:ok = IedConnection.close(conn)
