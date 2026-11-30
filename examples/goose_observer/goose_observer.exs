# Example: goose observer
# Usage: mix run examples/goose_observer/goose_observer.exs [interface]
alias ExIEC61850.Goose.{GooseReceiver, GooseSubscriber}

iface = System.argv() |> List.first("eth0")
{:ok, rx} = GooseReceiver.create(iface)
sub = GooseSubscriber.create("", [], fn s -> IO.inspect(s, label: "GOOSE Observed") end)
:ok = GooseReceiver.add_subscriber(rx, sub)
:ok = GooseReceiver.start(rx)
IO.puts("goose_observer listening on #{iface}...")
Process.sleep(:infinity)
