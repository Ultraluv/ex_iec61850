# Example: goose subscriber
# Usage: mix run examples/goose_subscriber/goose_subscriber_example.exs
alias ExIEC61850.Goose.{GooseReceiver, GooseSubscriber}

{:ok, rx} = GooseReceiver.create("eth0")

sub =
  GooseSubscriber.create("simpleIOGenericIO/LLN0$GO$gcbAnalogValues", [], fn s ->
    IO.inspect(s, label: "GOOSE Received")
  end)

:ok = GooseReceiver.add_subscriber(rx, sub)
:ok = GooseReceiver.start(rx)
IO.puts("goose_subscriber_example listening...")
Process.sleep(:infinity)
