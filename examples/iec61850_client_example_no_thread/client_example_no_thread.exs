# Example: iec61850 client example no thread
# Usage: mix run examples/iec61850_client_example_no_thread/client_example_no_thread.exs [host] [port]

alias ExIEC61850.IEC61850.Client.IedConnection

host = Enum.at(System.argv(), 0, "127.0.0.1")
port = Enum.at(System.argv(), 1, "102") |> String.to_integer()

{:ok, conn} = IedConnection.create()

case IedConnection.connect(conn, host, port) do
  :ok ->
    parent = self()
    ref = "simpleIOGenericIO/GGIO1.AnIn1.mag.f"

    {:ok, _} =
      IedConnection.read_object_async(conn, ref, :mx, fn _id, res ->
        send(parent, {:read_done, ref, res})
      end)

    {:ok, _} =
      IedConnection.read_data_set_values_async(conn, "simpleIOGenericIO/LLN0.Events", fn _id,
                                                                                         res ->
        send(parent, {:ds_done, res})
      end)

    for _ <- 1..2 do
      receive do
        {:read_done, name, res} -> IO.puts("#{name}: #{inspect(res)}")
        {:ds_done, res} -> IO.puts("DataSet Events: #{inspect(res)}")
      after
        5_000 -> IO.puts("Async operation timed out")
      end
    end

    IedConnection.close(conn)

  {:error, reason} ->
    IO.puts("Failed to connect to #{host}:#{port}: #{inspect(reason)}")
end
