# Example: iec61850 client example rcbAsync
# Usage: mix run examples/iec61850_client_example_rcbAsync/client_example_rcbAsync.exs [host] [port]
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
  IedConnection.get_rcb_values_async(conn, "simpleIOGenericIO/GGIO1.RP.EventsRCB", nil, fn _ref,
                                                                                           res ->
    IO.inspect(res, label: "Async RCB")
    send(parent, :done)
  end)

receive do
  :done -> :ok
after
  3000 -> :ok
end

:ok = IedConnection.close(conn)
