# Example: iec61850 client example files
# Usage: mix run examples/iec61850_client_example_files/file-tool.exs [host] [port]
alias ExIEC61850.IEC61850.Client.IedConnection

{host, port} =
  case System.argv() do
    [h, p | _] -> {h, String.to_integer(p)}
    [h] -> {h, 102}
    [] -> {"127.0.0.1", 102}
  end

{:ok, conn} = IedConnection.create()
:ok = IedConnection.connect(conn, host, port)

{:ok, entries} = IedConnection.get_file_directory(conn, "")
IO.inspect(entries, label: "File Directory")

if entries != [] do
  first = hd(entries).name
  {:ok, content} = IedConnection.get_file(conn, first)
  IO.puts("Downloaded #{first} (#{byte_size(content)} bytes)")
end

:ok = IedConnection.close(conn)
