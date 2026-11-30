# Example: iec61850 client example control
# Run with: mix run examples/iec61850_client_example_control/client_example_control.exs [host] [port]

alias ExIEC61850.IEC61850.Client.{ClientControl, IedConnection}
alias ExIEC61850.Mms.IsoMms.Common.MmsValue

{host, port} =
  case System.argv() do
    [h, p | _] -> {h, String.to_integer(p)}
    [h] -> {h, 102}
    [] -> {"127.0.0.1", 102}
  end

{:ok, conn} = IedConnection.create()
:ok = IedConnection.connect(conn, host, port)

{:ok, ctl} = ClientControl.create("simpleIOGenericIO/GGIO1.SPCSO1", conn)
ctl = ClientControl.set_origin(ctl, 3, "ElixirClient")
:ok = ClientControl.operate(ctl, MmsValue.new_boolean(true))
IO.puts("Control operate succeeded!")

:ok = IedConnection.close(conn)
