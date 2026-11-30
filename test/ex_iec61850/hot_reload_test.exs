defmodule ExIEC61850.HotReloadTest do
  use ExUnit.Case, async: false

  alias ExIEC61850.IEC61850.Client.IedConnection
  alias ExIEC61850.IEC61850.Server.Impl.IedServer
  alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
  alias ExIEC61850.Mms.IsoMms.Client.MmsClientConnection
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue
  alias ExIEC61850.Mms.IsoMms.Server.MmsServer
  alias ExIEC61850.Mms.IsoServer.{IsoConnection, IsoServer}

  test "Supervisor start_link and double BEAM hot code reload keep live connections alive" do
    port = 13_785

    model = DynamicModel.create_ied_model("hotIED")
    {model, ld} = DynamicModel.create_logical_device("GenericIO", model)
    {ld, ln} = DynamicModel.create_logical_node("GGIO1", ld)
    {ln, _} = Cdc.mv_create("AnIn1", ln)
    model = %{model | logical_devices: [%{ld | logical_nodes: [ln]}]}

    # Verify OTP Supervisor integration via start_link/1 & child_spec/1
    server = start_supervised!({IedServer, {model, []}})
    assert :ok = IedServer.start(server, port)

    :ok =
      IedServer.update_attribute_value(
        server,
        "hotIEDGenericIO/GGIO1.AnIn1.mag.f",
        MmsValue.new_float(12.5)
      )

    {:ok, conn} = MmsClientConnection.start_link()
    assert :ok = IedConnection.connect(conn, "127.0.0.1", port)

    assert {:ok, 12.5} =
             IedConnection.read_float_value(conn, "hotIEDGenericIO/GGIO1.AnIn1.mag.f", :mx)

    # Reload 1: load new versions of server/connection/client modules
    for mod <- [IedServer, MmsServer, IsoServer, IsoConnection, MmsClientConnection] do
      assert {:module, ^mod} = :code.load_file(mod)
    end

    # Traffic between reloads advances active loops onto the new module version
    assert {:ok, 12.5} =
             IedConnection.read_float_value(conn, "hotIEDGenericIO/GGIO1.AnIn1.mag.f", :mx)

    # Reload 2: soft_purge must succeed (no lingering old closures/frames) for IedServer, MmsServer, IsoConnection, MmsClientConnection
    for mod <- [IedServer, MmsServer, IsoConnection, MmsClientConnection] do
      assert true == :code.soft_purge(mod)
      assert {:module, ^mod} = :code.load_file(mod)
    end

    assert Process.alive?(server)
    assert Process.alive?(conn)
    assert :connected == IedConnection.get_state(conn)

    :ok =
      IedServer.update_attribute_value(
        server,
        "hotIEDGenericIO/GGIO1.AnIn1.mag.f",
        MmsValue.new_float(99.25)
      )

    assert {:ok, 99.25} =
             IedConnection.read_float_value(conn, "hotIEDGenericIO/GGIO1.AnIn1.mag.f", :mx)

    assert :ok = IedConnection.close(conn)
  end
end
