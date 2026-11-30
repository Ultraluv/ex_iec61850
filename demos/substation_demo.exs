# End-to-end substation bay demonstration.
# Full substation bay IED + HMI client + Telemetry observability demo
# Run with: mix run demos/substation_demo.exs

alias ExIEC61850.IEC61850.Client.{ClientControl, ClientReportControl, IedConnection}
alias ExIEC61850.IEC61850.Common.{ReportOptions, TriggerOptions}
alias ExIEC61850.IEC61850.Server.Impl.IedServer
alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
alias ExIEC61850.Mms.IsoMms.Common.MmsValue

ExIEC61850.Telemetry.attach_default_logger(level: :info)

model = DynamicModel.create_ied_model("SubstationBay1")
{model, ld} = DynamicModel.create_logical_device("PROT", model)
{ld, lln0} = DynamicModel.create_logical_node("LLN0", ld)
{lln0, _} = DynamicModel.create_setting_group_control_block(lln0, 1, 4)
{ld, xcb} = DynamicModel.create_logical_node("XCBR1", ld)
{xcb, _} = Cdc.dpc_create("Pos", xcb)
{ld, mmxu} = DynamicModel.create_logical_node("MMXU1", ld)
{mmxu, _} = Cdc.mv_create("TotW", mmxu)
{lln0, ds} = DynamicModel.create_data_set("BayMeas", lln0, "SubstationBay1PROT")
ds = DynamicModel.create_data_set_entry(ds, "SubstationBay1PROT/MMXU1.TotW.mag.f")
lln0 = %{lln0 | data_sets: [ds]}

{lln0, _} =
  DynamicModel.create_report_control_block(
    "brcb01",
    lln0,
    "Bay1Rpt",
    true,
    "SubstationBay1PROT/LLN0$BayMeas",
    1,
    TriggerOptions.data_changed(),
    ReportOptions.seq_num()
  )

model = %{model | logical_devices: [%{ld | logical_nodes: [lln0, xcb, mmxu]}]}

{:ok, server} = IedServer.create(model)
:ok = IedServer.start(server, 10209)

{:ok, hmi} = IedConnection.create()
:ok = IedConnection.connect(hmi, "127.0.0.1", 10209)

IedConnection.install_report_handler(
  hmi,
  "SubstationBay1PROT/LLN0.BR.brcb01",
  nil,
  &IO.inspect(&1, label: "[HMI Report]")
)

{:ok, rcb} = IedConnection.get_rcb_values(hmi, "SubstationBay1PROT/LLN0.BR.brcb01")
:ok = IedConnection.set_rcb_values(hmi, ClientReportControl.set_rpt_ena(rcb, true), [:rpt_ena])

:ok = IedServer.update_float_attribute_value(server, "SubstationBay1PROT/MMXU1.TotW.mag.f", 48.75)
{:ok, ctl} = ClientControl.create("SubstationBay1PROT/XCBR1.Pos", hmi)
:ok = ClientControl.operate(ctl, MmsValue.new_boolean(true))

Process.sleep(300)
:ok = IedConnection.close(hmi)
:ok = IedServer.stop(server)
IO.puts("Substation demo completed cleanly.")
