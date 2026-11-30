# Example: sv subscriber
# Usage: mix run examples/sv_subscriber/sv_subscriber_example.exs
alias ExIEC61850.SampledValues.SvSubscriber

{:ok, rx} = SvSvSubscriber.SvReceiver.create("eth0")

sub =
  SvSubscriber.create("svpub1", fn asdu ->
    IO.inspect(asdu, label: "SV ASDU Received")
  end)

:ok = SvSvSubscriber.SvReceiver.add_subscriber(rx, sub)
:ok = SvSvSubscriber.SvReceiver.start(rx)
IO.puts("sv_subscriber_example listening...")
Process.sleep(:infinity)
