# Example: iec61850 client example reporting
# Run with: mix run examples/iec61850_client_example_reporting/client_example_reporting.exs

alias ExIEC61850.IEC61850.Client.{IedConnection, ClientReportControl}

{:ok, conn} = IedConnection.create()
:ok = IedConnection.connect(conn, "127.0.0.1", 10102)

IedConnection.install_report_handler(conn, "simpleIOGenericIO/GGIO1.RP.EventsRCB", nil, fn rpt ->
  IO.inspect(rpt, label: "Report Received")
end)

{:ok, rcb} = IedConnection.get_rcb_values(conn, "simpleIOGenericIO/GGIO1.RP.EventsRCB")
rcb = ClientReportControl.set_rpt_ena(rcb, true)
:ok = IedConnection.set_rcb_values(conn, rcb, [:rpt_ena])

Process.sleep(5000)
:ok = IedConnection.close(conn)
