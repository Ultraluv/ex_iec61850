defmodule ExIEC61850.AdvancedServicesTest do
  use ExUnit.Case, async: false

  alias ExIEC61850.IEC61850.Client.IedConnection
  alias ExIEC61850.IEC61850.Server.Impl.IedServer
  alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel, LogicalDevice}

  test "all 36 CDCs can be instantiated" do
    {_, ln} = DynamicModel.create_logical_node("TEST", %LogicalDevice{name: "LD0"})

    funs = [
      &Cdc.sps_create/2,
      &Cdc.dps_create/2,
      &Cdc.ins_create/2,
      &Cdc.ens_create/2,
      &Cdc.bcr_create/2,
      &Cdc.vss_create/2,
      &Cdc.sec_create/2,
      &Cdc.mv_create/2,
      &Cdc.cmv_create/2,
      &Cdc.sav_create/2,
      &Cdc.lpl_create/2,
      &Cdc.dpl_create/2,
      &Cdc.hst_create/2,
      &Cdc.acd_create/2,
      &Cdc.act_create/2,
      &Cdc.spg_create/2,
      &Cdc.vsg_create/2,
      &Cdc.eng_create/2,
      &Cdc.ing_create/2,
      &Cdc.asg_create/2,
      &Cdc.wye_create/2,
      &Cdc.del_create/2,
      &Cdc.spc_create/2,
      &Cdc.dpc_create/2,
      &Cdc.inc_create/2,
      &Cdc.enc_create/2,
      &Cdc.bsc_create/2,
      &Cdc.isc_create/2,
      &Cdc.apc_create/2,
      &Cdc.bac_create/2,
      &Cdc.spv_create/2,
      &Cdc.stv_create/2,
      &Cdc.cmd_create/2,
      &Cdc.alm_create/2,
      &Cdc.cte_create/2,
      &Cdc.tms_create/2
    ]

    ln =
      funs
      |> Enum.with_index(1)
      |> Enum.reduce(ln, fn {f, i}, acc -> elem(f.("DO#{i}", acc), 0) end)

    assert length(ln.data_objects) == 36
  end

  test "end-to-end Setting Group, File Transfer, and Logging services" do
    model = DynamicModel.create_ied_model("advIED")
    {model, ld} = DynamicModel.create_logical_device("LD0", model)
    {ld, ln} = DynamicModel.create_logical_node("LLN0", ld)
    {ln, _} = Cdc.mv_create("AnIn1", ln)
    {ln, _} = DynamicModel.create_setting_group_control_block(ln, 1, 4)
    {ln, _} = DynamicModel.create_log("Log1", ln)

    {ln, _} =
      DynamicModel.create_log_control_block(
        "Lcb1",
        ln,
        "advIEDLD0/LLN0$DS1",
        "advIEDLD0/LLN0$Log1",
        1,
        0,
        true,
        true
      )

    model = %{model | logical_devices: [%{ld | logical_nodes: [ln]}]}

    {:ok, server} = IedServer.create(model)
    :ok = IedServer.put_file(server, "COMTRADE/event1.cfg", "STATION_A,1,50Hz")
    assert :ok = IedServer.start(server, 10103)

    {:ok, client} = IedConnection.create()
    assert :ok = IedConnection.connect(client, "127.0.0.1", 10103)

    assert {:ok, %{act_sg: 1, num_of_sgs: 4}} =
             IedConnection.get_sgcb_values(client, "advIEDLD0/LLN0.SGCB")

    assert :ok = IedConnection.select_active_sg(client, "advIEDLD0/LLN0.SGCB", 2)
    assert IedServer.get_active_setting_group(server, "advIEDLD0/LLN0$SP$SGCB") == 2
    assert :ok = IedConnection.select_edit_sg(client, "advIEDLD0/LLN0.SGCB", 3)
    assert :ok = IedConnection.confirm_edit_sg_values(client, "advIEDLD0/LLN0.SGCB")

    assert {:ok, [%{name: "COMTRADE/event1.cfg", size: _}]} =
             IedConnection.get_file_directory(client, "")

    assert {:ok, "STATION_A,1,50Hz"} = IedConnection.get_file(client, "COMTRADE/event1.cfg")
    assert :ok = IedConnection.delete_file(client, "COMTRADE/event1.cfg")
    assert {:ok, []} = IedConnection.get_file_directory(client, "")

    :ok = IedServer.update_float_attribute_value(server, "advIEDLD0/LLN0.AnIn1.mag.f", 123.45)
    assert {:ok, [_ | _]} = IedConnection.query_log_by_time(client, "advIEDLD0/LLN0.Log1", 0, 0)

    :ok = IedConnection.close(client)
    :ok = IedServer.stop(server)
  end
end
