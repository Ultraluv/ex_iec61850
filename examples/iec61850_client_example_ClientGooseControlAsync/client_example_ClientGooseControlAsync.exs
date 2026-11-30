# Example: iec61850 client example ClientGooseControlAsync
# Usage: mix run examples/iec61850_client_example_ClientGooseControlAsync/client_example_ClientGooseControlAsync.exs [host] [port]

alias ExIEC61850.IEC61850.Client.{ClientGooseControl, IedConnection}

host = Enum.at(System.argv(), 0, "127.0.0.1")
port = Enum.at(System.argv(), 1, "102") |> String.to_integer()

{:ok, conn} = IedConnection.create()

case IedConnection.connect(conn, host, port) do
  :ok ->
    gocb_ref = "simpleIOGenericIO/LLN0.gcbAnalogValues"
    parent = self()

    Task.start(fn ->
      send(parent, {:gocb_values, ClientGooseControl.get_gocb_values(conn, gocb_ref)})
    end)

    receive do
      {:gocb_values, {:ok, gocb}} ->
        IO.puts("Access to GoCB:")
        IO.puts("  GoEna: #{gocb.go_ena}")
        IO.puts("  GoID: #{inspect(gocb.go_id)}")
        IO.puts("  DatSet: #{inspect(gocb.dat_set)}")

        Task.start(fn ->
          send(parent, {:gocb_set, ClientGooseControl.set_go_ena(conn, gocb_ref, true)})
        end)

        receive do
          {:gocb_set, res} -> IO.puts("Set GoEna async result: #{inspect(res)}")
        after
          5_000 -> IO.puts("Timed out waiting for SetGoEna")
        end

      {:gocb_values, {:error, err}} ->
        IO.puts("Failed to get GoCB values: #{inspect(err)}")
    after
      5_000 -> IO.puts("Timed out waiting for GetGoCBValues")
    end

    IedConnection.close(conn)

  {:error, reason} ->
    IO.puts("Failed to connect to #{host}:#{port}: #{inspect(reason)}")
end
