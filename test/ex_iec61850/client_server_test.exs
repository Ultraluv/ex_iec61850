defmodule ExIEC61850.ClientServerTest do
  use ExUnit.Case, async: false

  alias ExIEC61850.IEC61850.Client.{
    ClientControl,
    ClientReport,
    ClientReportControl,
    IedConnection
  }

  alias ExIEC61850.IEC61850.Common.{ReportOptions, TriggerOptions}
  alias ExIEC61850.IEC61850.Server.Impl.IedServer
  alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue

  defp build_test_model do
    model = DynamicModel.create_ied_model("simpleIO")
    {model, ld} = DynamicModel.create_logical_device("GenericIO", model)
    {ld, ln} = DynamicModel.create_logical_node("GGIO1", ld)
    {ln, _} = Cdc.mv_create("AnIn1", ln)
    {ln, _} = Cdc.spc_create("SPCSO1", ln)
    {ln, ds} = DynamicModel.create_data_set("Events", ln, "simpleIOGenericIO")
    ds = DynamicModel.create_data_set_entry(ds, "simpleIOGenericIO/GGIO1.AnIn1.mag.f")
    ln = %{ln | data_sets: [ds]}

    {ln, _} =
      DynamicModel.create_report_control_block(
        "EventsRCB",
        ln,
        "simpleIOGenericIO/GGIO1$RP$EventsRCB",
        false,
        "simpleIOGenericIO/GGIO1$Events",
        1,
        TriggerOptions.data_changed() + TriggerOptions.gi(),
        ReportOptions.seq_num() + ReportOptions.data_set()
      )

    %{model | logical_devices: [%{ld | logical_nodes: [ln]}]}
  end

  defp free_ephemeral_port(opts \\ []) do
    {:ok, probe} = :gen_tcp.listen(0, opts)
    {:ok, port} = :inet.port(probe)
    :ok = :gen_tcp.close(probe)
    port
  end

  test "legacy server calls still listen on all IPv4 interfaces" do
    port = free_ephemeral_port()

    {:ok, server} = IedServer.create(build_test_model())
    assert :ok = IedServer.start(server, port)
    {:ok, client} = IedConnection.create()
    assert :ok = IedConnection.connect(client, "127.0.0.2", port)
    assert {:ok, ["simpleIOGenericIO"]} = IedConnection.get_logical_device_list(client)
    assert :ok = IedConnection.close(client)
    assert :ok = IedServer.stop(server)
  end

  test "bind_ip restricts TCP listening to the specified IPv4 address" do
    port = free_ephemeral_port(ip: {127, 0, 0, 1})

    {:ok, server} = IedServer.create(build_test_model(), bind_ip: {127, 0, 0, 1})
    assert :ok = IedServer.start(server, port)

    {:ok, client} = IedConnection.create()
    assert :ok = IedConnection.connect(client, "127.0.0.1", port)
    assert {:ok, ["simpleIOGenericIO"]} = IedConnection.get_logical_device_list(client)
    assert :ok = IedConnection.close(client)

    {:ok, other_client} = IedConnection.create()
    assert {:error, _reason} = IedConnection.connect(other_client, "127.0.0.2", port)
    assert :ok = IedConnection.close(other_client)

    assert :ok = IedServer.stop(server)
  end

  test "bind_ip option works through ExIEC61850.start_server/2" do
    port = free_ephemeral_port(ip: {127, 0, 0, 1})

    {:ok, server} =
      ExIEC61850.start_server(build_test_model(), port: port, bind_ip: {127, 0, 0, 1})

    {:ok, conn} = ExIEC61850.connect("127.0.0.1", port)
    assert {:ok, ["simpleIOGenericIO"]} = ExIEC61850.logical_devices(conn)
    assert :ok = ExIEC61850.disconnect(conn)
    assert :ok = ExIEC61850.stop_server(server)
  end

  test "create rejects invalid bind_ip values" do
    model = build_test_model()

    assert {:error, :invalid_bind_ip} = IedServer.create(model, bind_ip: "127.0.0.1")
    assert {:error, :invalid_bind_ip} = IedServer.create(model, bind_ip: {0, 0, 0, 0, 0, 0, 0, 1})
    assert {:error, :invalid_bind_ip} = IedServer.create(model, bind_ip: :invalid)
  end

  test "end-to-end directory, read/write, dataset, reporting, control, and async API" do
    {:ok, server} = IedServer.create(build_test_model())
    assert :ok = IedServer.start(server, 10102)
    test_pid = self()

    :ok =
      IedServer.set_control_handler(server, "simpleIOGenericIO/GGIO1.SPCSO1", fn ref, val, t? ->
        send(test_pid, {:ctl, ref, val, t?})
        :ok
      end)

    {:ok, client} = IedConnection.create()
    assert :ok = IedConnection.connect(client, "127.0.0.1", 10102)
    assert {:ok, ["simpleIOGenericIO"]} = IedConnection.get_logical_device_list(client)

    :ok =
      IedServer.update_float_attribute_value(server, "simpleIOGenericIO/GGIO1.AnIn1.mag.f", 230.5)

    assert {:ok, val} =
             IedConnection.read_float_value(client, "simpleIOGenericIO/GGIO1.AnIn1.mag.f", :mx)

    assert_in_delta val, 230.5, 0.01

    assert {:ok, %MmsValue{type: :structure}} =
             IedConnection.read_object(client, "simpleIOGenericIO/GGIO1.AnIn1", :mx)

    assert {:ok, %{type: :structure}} =
             IedConnection.get_variable_specification(
               client,
               "simpleIOGenericIO/GGIO1.AnIn1",
               :mx
             )

    assert {:ok, %{entries: [_]}} =
             IedConnection.get_data_set_directory(client, "simpleIOGenericIO/GGIO1.Events")

    assert {:ok, ds} =
             IedConnection.read_data_set_values(client, "simpleIOGenericIO/GGIO1.Events")

    assert MmsValue.get_type(ds.values) == :array

    :ok =
      IedConnection.install_report_handler(
        client,
        "simpleIOGenericIO/GGIO1.RP.EventsRCB",
        nil,
        &send(test_pid, {:rpt, &1})
      )

    assert {:ok, rcb} =
             IedConnection.get_rcb_values(client, "simpleIOGenericIO/GGIO1.RP.EventsRCB")

    assert :ok =
             IedConnection.set_rcb_values(client, ClientReportControl.set_rpt_ena(rcb, true), [
               :rpt_ena
             ])

    :ok =
      IedServer.update_float_attribute_value(server, "simpleIOGenericIO/GGIO1.AnIn1.mag.f", 231.0)

    assert_receive {:rpt, %ClientReport{rpt_id: "simpleIOGenericIO/GGIO1$RP$EventsRCB"}}, 2000

    {:ok, ctl} = ClientControl.create("simpleIOGenericIO/GGIO1.SPCSO1", client)
    assert :ok = ClientControl.operate(ctl, MmsValue.new_boolean(true))
    assert_receive {:ctl, "simpleIOGenericIO/GGIO1.SPCSO1", %MmsValue{value: true}, false}, 2000

    assert {:ok, true} =
             IedConnection.read_boolean_value(client, "simpleIOGenericIO/GGIO1.SPCSO1.stVal", :st)

    {:ok, ref} =
      IedConnection.read_object_async(
        client,
        "simpleIOGenericIO/GGIO1.AnIn1.mag.f",
        :mx,
        &send(test_pid, {:async, &1, &2})
      )

    assert_receive {:async, ^ref, {:ok, %MmsValue{type: :float}}}, 2000

    :ok = IedConnection.close(client)
    :ok = IedServer.stop(server)
  end
end
