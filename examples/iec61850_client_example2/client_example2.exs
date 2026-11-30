# Example: iec61850 client example2
# Usage: mix run examples/iec61850_client_example2/client_example2.exs [host] [port]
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

Enum.each(lds, fn ld ->
  IO.puts("LD: #{ld}")
  {:ok, lns} = IedConnection.get_logical_device_directory(conn, ld)

  Enum.each(lns, fn ln ->
    IO.puts("  LN: #{ln}")
    {:ok, dos} = IedConnection.get_logical_node_directory(conn, "#{ld}/#{ln}", :data_object)
    Enum.each(dos, &IO.puts("    DO/DA: #{&1}"))
  end)
end)

:ok = IedConnection.close(conn)
