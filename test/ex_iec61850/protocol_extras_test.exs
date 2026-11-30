defmodule ExIEC61850.ProtocolExtrasTest do
  use ExUnit.Case, async: true

  alias ExIEC61850.Hal.Ethernet
  alias ExIEC61850.IEC61850.Client.IedConnection
  alias ExIEC61850.IEC61850.Server.Impl.IedServer
  alias ExIEC61850.IEC61850.Server.Model
  alias ExIEC61850.IEC61850.Server.Model.{Cdc, ConfigFileParser, DynamicModel, SclParser}
  alias ExIEC61850.Mms.IsoCommon.IsoConnectionParameters
  alias ExIEC61850.RSession.RSession
  alias ExIEC61850.RSession.RSession.PayloadElement
  alias ExIEC61850.Sntp.SntpClient

  test "RSession SPDU encode/decode with AES-128-GCM and HMAC-SHA256" do
    key = :crypto.strong_rand_bytes(16)
    el = %PayloadElement{app_id: 0x1001, payload_type: 0x81, payload: <<1, 2, 3, 4>>}
    spdu = RSession.encode_spdu([el], 7, :aes_128_gcm, :hmac_sha256_128, 42, key)

    assert {:ok, %{spdu_number: 7, key_id: 42, elements: [dec]}} =
             RSession.decode_spdu(spdu, %{42 => key})

    assert dec.app_id == 0x1001
    assert dec.payload == <<1, 2, 3, 4>>

    # Tampering with the trailing HMAC byte must be rejected
    tampered =
      binary_part(spdu, 0, byte_size(spdu) - 1) <> <<Bitwise.bxor(:binary.last(spdu), 0xFF)>>

    assert {:error, :invalid_signature} = RSession.decode_spdu(tampered, %{42 => key})
  end

  test "SNTP request encode and response decode" do
    assert byte_size(SntpClient.encode_request()) == 48
    ntp_sec = 1_700_000_000 + 2_208_988_800
    resp = <<0x24, 1, 6, 0, 0::32, 0::32, 0::32, 0::64, 0::64, 0::64, ntp_sec::32, 0::32>>
    assert {:ok, %{unix_ms: 1_700_000_000_000, stratum: 1}} = SntpClient.decode_response(resp)
  end

  test "SclParser parses ICD/SCD XML into IedModel" do
    scl =
      ~s(<?xml version="1.0"?><SCL><IED name="TestIED"><AccessPoint name="AP1"><Server><LDevice inst="LD0"><LN0 lnClass="LLN0" inst="" lnType="T1"/></LDevice></Server></AccessPoint></IED><DataTypeTemplates><LNodeType id="T1" lnClass="LLN0"><DO name="Mod" type="D1"/></LNodeType><DOType id="D1" cdc="INC"><DA name="stVal" bType="INT32" fc="ST"/></DOType></DataTypeTemplates></SCL>)

    assert {:ok, %Model.IedModel{name: "TestIED"} = model} = SclParser.parse_string(scl)

    assert %Model.DataAttribute{type: :int32, fc: :st} =
             Model.get_model_node_by_object_reference(model, "TestIEDLD0/LLN0.Mod.stVal")
  end

  test "Ethernet L2 frame encode/decode with 802.1Q VLAN tag" do
    dst = <<0x01, 0x0C, 0xCD, 0x01, 0x00, 0x01>>
    src = <<0x00, 0x11, 0x22, 0x33, 0x44, 0x55>>

    frame =
      Ethernet.encode_frame(dst, src, Ethernet.ethertype_goose(), <<0xAA, 0xBB>>,
        vlan_id: 100,
        vlan_priority: 4
      )

    assert {:ok,
            %{
              dst_mac: ^dst,
              src_mac: ^src,
              vlan_id: 100,
              ethertype: 0x88B8,
              payload: <<0xAA, 0xBB>>
            }} = Ethernet.decode_frame(frame)
  end

  test "ConfigFileParser parses examples/server_example_config_file/model.cfg" do
    cfg_path = Path.expand("../../examples/server_example_config_file/model.cfg", __DIR__)

    assert {:ok, %Model.IedModel{logical_devices: [_ | _]}} =
             ConfigFileParser.create_model_from_config_file(cfg_path)
  end

  test "TLS IedServer <-> IedConnection handshake and logical device list" do
    cert_dir = Path.expand("../../examples/tls_server_example", __DIR__)
    port = 13_782

    model = DynamicModel.create_ied_model("tlsIED")
    {model, ld} = DynamicModel.create_logical_device("GenericIO", model)
    {ld, ln} = DynamicModel.create_logical_node("GGIO1", ld)
    {ln, _} = Cdc.mv_create("AnIn1", ln)
    model = %{model | logical_devices: [%{ld | logical_nodes: [ln]}]}

    tls_server_opts = [
      certfile: Path.join(cert_dir, "server_CA1_1.pem"),
      keyfile: Path.join(cert_dir, "server_CA1_1.key"),
      cacertfile: Path.join(cert_dir, "root_CA1.pem"),
      verify: :verify_none
    ]

    {:ok, server} = IedServer.create(model, tls_options: tls_server_opts)
    assert :ok = IedServer.start(server, port)

    on_exit(fn ->
      if Process.alive?(server), do: IedServer.stop(server)
    end)

    params = %IsoConnectionParameters{
      hostname: "127.0.0.1",
      tcp_port: port,
      auth_mechanism: :tls,
      tls_options: [verify: :verify_none]
    }

    {:ok, conn} = IedConnection.create_ex(params)
    assert :ok = IedConnection.connect(conn, "127.0.0.1", port)
    assert {:ok, ["tlsIEDGenericIO"]} = IedConnection.get_logical_device_list(conn)
    assert :ok = IedConnection.close(conn)
  end

  test "ACSE password authentication accepts valid password and rejects invalid password" do
    port = 13_783

    model = DynamicModel.create_ied_model("authIED")
    {model, ld} = DynamicModel.create_logical_device("GenericIO", model)
    {ld, ln} = DynamicModel.create_logical_node("GGIO1", ld)
    {ln, _} = Cdc.mv_create("AnIn1", ln)
    model = %{model | logical_devices: [%{ld | logical_nodes: [ln]}]}

    {:ok, server} = IedServer.create(model, authenticator: fn pw -> pw == "secret123" end)
    assert :ok = IedServer.start(server, port)

    on_exit(fn ->
      if Process.alive?(server), do: IedServer.stop(server)
    end)

    # Wrong password must be rejected
    bad_params = %IsoConnectionParameters{
      hostname: "127.0.0.1",
      tcp_port: port,
      password: "wrong"
    }

    {:ok, bad_conn} = IedConnection.create_ex(bad_params)
    assert {:error, :authentication_failed} = IedConnection.connect(bad_conn, "127.0.0.1", port)

    # Correct password must succeed
    good_params = %IsoConnectionParameters{
      hostname: "127.0.0.1",
      tcp_port: port,
      password: "secret123"
    }

    {:ok, good_conn} = IedConnection.create_ex(good_params)
    assert :ok = IedConnection.connect(good_conn, "127.0.0.1", port)
    assert {:ok, ["authIEDGenericIO"]} = IedConnection.get_logical_device_list(good_conn)
    assert :ok = IedConnection.close(good_conn)
  end

  test "IedConnection notifies connection_closed_handler on disconnect and supports reconnect on same pid" do
    port = 13_784

    model = DynamicModel.create_ied_model("reconnIED")
    {model, ld} = DynamicModel.create_logical_device("GenericIO", model)
    {ld, ln} = DynamicModel.create_logical_node("GGIO1", ld)
    {ln, _} = Cdc.mv_create("AnIn1", ln)
    model = %{model | logical_devices: [%{ld | logical_nodes: [ln]}]}

    {:ok, server} = IedServer.create(model)
    assert :ok = IedServer.start(server, port)

    on_exit(fn ->
      if Process.alive?(server), do: IedServer.stop(server)
    end)

    {:ok, conn} = IedConnection.create()
    parent = self()

    assert :ok =
             IedConnection.install_connection_closed_handler(conn, fn reason ->
               send(parent, {:closed, reason})
             end)

    assert :ok = IedConnection.connect(conn, "127.0.0.1", port)
    assert :connected = IedConnection.get_state(conn)

    # Stop server to trigger passive disconnect
    assert :ok = IedServer.stop(server)
    assert_receive {:closed, :connection_lost}, 2_000
    assert :closed = IedConnection.get_state(conn)

    # Restart server and reconnect using the same conn pid
    assert :ok = IedServer.start(server, port)
    assert :ok = IedConnection.connect(conn, "127.0.0.1", port)
    assert {:ok, ["reconnIEDGenericIO"]} = IedConnection.get_logical_device_list(conn)
    assert :ok = IedConnection.close(conn)
  end

  test "Top-level ExIEC61850 facade with SCL file, IedServerConfig, and registered :name" do
    icd_path = Path.expand("../../tools/model_generator/sample_model.icd", __DIR__)
    port = 13_786
    cfg = ExIEC61850.server_config(authenticator: fn pw -> pw == "facade_pw" end)

    {:ok, server} =
      ExIEC61850.start_server(icd_path, port: port, config: cfg, name: :facade_test_server)

    on_exit(fn ->
      if Process.alive?(server), do: ExIEC61850.stop_server(server)
    end)

    assert :ok =
             ExIEC61850.update_value(
               :facade_test_server,
               "simpleIOGenericIO/GGIO1.SPCSO1.stVal",
               true
             )

    assert {:ok, _conn} =
             ExIEC61850.connect("127.0.0.1", port,
               password: "facade_pw",
               name: :facade_test_client
             )

    assert {:ok, ["simpleIOGenericIO"]} = ExIEC61850.logical_devices(:facade_test_client)

    assert {:ok, %{type: :boolean, value: true}} =
             ExIEC61850.read(:facade_test_client, "simpleIOGenericIO/GGIO1.SPCSO1.stVal", :st)

    assert :ok = ExIEC61850.disconnect(:facade_test_client)
  end

  test "max_mms_connections limit and ETS concurrent reads" do
    icd_path = Path.expand("../../tools/model_generator/sample_model.icd", __DIR__)
    port = 13_787
    cfg = ExIEC61850.server_config(max_mms_connections: 1)

    {:ok, server} = ExIEC61850.start_server(icd_path, port: port, config: cfg)

    on_exit(fn ->
      if Process.alive?(server), do: ExIEC61850.stop_server(server)
    end)

    {:ok, c1} = ExIEC61850.connect("127.0.0.1", port)
    :ok = ExIEC61850.update_value(server, "simpleIOGenericIO/GGIO1.SPCSO1.stVal", true)

    # 2nd client exceeds max_mms_connections: 1 and must fail to connect
    assert {:error, _} = ExIEC61850.connect("127.0.0.1", port)

    # 1st client continues reading via ETS fast path
    assert {:ok, %{type: :boolean, value: true}} =
             ExIEC61850.read(c1, "simpleIOGenericIO/GGIO1.SPCSO1.stVal", :st)

    assert :ok = ExIEC61850.disconnect(c1)
  end

  test "MmsGoose exponential backoff retransmission doubles from min_time to max_time" do
    alias ExIEC61850.IEC61850.Server.MmsMapping.MmsGoose
    alias ExIEC61850.Mms.IsoMms.Common.MmsValue

    model = DynamicModel.create_ied_model("gIED")
    {model, ld} = DynamicModel.create_logical_device("LD0", model)
    {ld, lln0} = DynamicModel.create_logical_node("LLN0", ld)
    {lln0, _} = DynamicModel.create_data_set("DS1", lln0, "gIEDLD0")

    {lln0, _} =
      DynamicModel.create_gse_control_block(
        "gcb01",
        lln0,
        "gIED_G1",
        "gIEDLD0/LLN0$DS1",
        1,
        false,
        4,
        20
      )

    {ld, ggio} = DynamicModel.create_logical_node("GGIO1", ld)
    {ggio, _} = Cdc.sps_create("Ind1", ggio)
    model = %{model | logical_devices: [%{ld | logical_nodes: [lln0, ggio]}]}

    pubs = MmsGoose.init_publishers(model, nil)
    vals1 = %{"gIEDLD0/GGIO1.Ind1.stVal" => MmsValue.new_boolean(false)}

    # Initial publish resets interval to min_time (4ms)
    {pubs, delay1} = MmsGoose.publish_on_change(pubs, model, vals1)
    assert delay1 == 4

    # Heartbeat ticks double: 4 -> 8 -> 16 -> 20 (clamped at max_time)
    {pubs, delay2} = MmsGoose.publish_all(pubs, model, vals1)
    assert delay2 == 8
    {pubs, delay3} = MmsGoose.publish_all(pubs, model, vals1)
    assert delay3 == 16
    {pubs, delay4} = MmsGoose.publish_all(pubs, model, vals1)
    assert delay4 == 20
    assert is_map(pubs)
  end

  test "ReconnectWorker automatically reconnects after server restart" do
    alias ExIEC61850.IEC61850.Client.ReconnectWorker

    icd_path = Path.expand("../../tools/model_generator/sample_model.icd", __DIR__)
    port = 13_788
    parent = self()

    {:ok, server} = ExIEC61850.start_server(icd_path, port: port)

    on_exit(fn ->
      if Process.alive?(server), do: ExIEC61850.stop_server(server)
    end)

    {:ok, worker} =
      ExIEC61850.start_reconnect_client(
        host: "127.0.0.1",
        port: port,
        initial_backoff_ms: 50,
        max_backoff_ms: 200,
        on_connected: fn _conn -> send(parent, :worker_connected) end,
        on_disconnected: fn reason -> send(parent, {:worker_disconnected, reason}) end
      )

    assert_receive :worker_connected, 2_000
    assert ReconnectWorker.connected?(worker)

    # Stop server -> worker detects disconnect
    assert :ok = ExIEC61850.stop_server(server)
    assert_receive {:worker_disconnected, :connection_lost}, 2_000

    # Restart server -> worker automatically reconnects without manual intervention
    assert :ok = IedServer.start(server, port)
    assert_receive :worker_connected, 2_000
    assert ReconnectWorker.connected?(worker)
    assert :ok = GenServer.stop(worker)
  end
end
