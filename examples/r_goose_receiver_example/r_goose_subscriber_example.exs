# Example: r goose receiver example
# Usage: mix run examples/r_goose_receiver_example/r_goose_subscriber_example.exs [port]
alias ExIEC61850.RSession.RSession

port = System.argv() |> List.first("102") |> String.to_integer()
{:ok, rs} = RSession.create(local_port: port)
:ok = RSession.set_message_handler(rs, fn msg -> IO.inspect(msg, label: "R-GOOSE Received") end)
:ok = RSession.start(rs)
IO.puts("r_goose_receiver_example listening on UDP port #{port}")
Process.sleep(:infinity)
