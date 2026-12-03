defmodule ExIEC61850.ClientServerEnhancementsTest do
  use ExUnit.Case, async: false

  alias ExIEC61850.IEC61850.Client.{ClientReport, ClientReportControl, IedConnection, ReconnectWorker}
  alias ExIEC61850.IEC61850.Common.{ReportOptions, TriggerOptions}
  alias ExIEC61850.IEC61850.Server.Impl.IedServerConfig
  alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
  alias ExIEC61850.Mms.IsoCotp.{Cotp, Tpkt}
  alias ExIEC61850.Mms.IsoMms.Client.MmsClientConnection, as: Client
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue
  alias ExIEC61850.Mms.IsoMms.Server.{MmsInformationReport, MmsServer}
  alias ExIEC61850.Mms.IsoPresentation
  alias ExIEC61850.Mms.IsoServer.IsoServer
  alias ExIEC61850.Mms.IsoSession
  alias ExIEC61850.Telemetry

  setup do
    handler = make_ref()
    :ok = :telemetry.attach_many(handler, Telemetry.events(), &__MODULE__.forward_event/4, self())
    on_exit(fn -> :telemetry.detach(handler) end)
  end

  def forward_event(event, measurements, metadata, owner) do
    send(owner, {event, measurements, metadata})
  end

  # =========================================================================
  # ISSUE-01: Built-in BRCB segment reassembly & telemetry
  # =========================================================================

  describe "ISSUE-01: client BRCB segment reassembly" do
    test "single-frame report passes through immediately without delay" do
      {server, client, session} = connected_peer()
      parent = self()

      :ok =
        IedConnection.install_report_handler(
          client,
          "LD/LN.BR.brcb01",
          "brcb01",
          &send(parent, {:report, &1}),
          reassemble_segments: true,
          error_handler: &send(parent, {:report_error, &1, &2})
        )

      send_segment(server, "brcb01", <<1::64>>, 10, 0, false, [{0, true}, {2, false}])

      assert_receive {:report, %ClientReport{} = rpt}, 1_000
      assert rpt.sub_seq_num == 0
      assert rpt.more_segments_follow == false
      assert Enum.map(rpt.indexed_values, fn {i, %MmsValue{value: v}} -> {i, v} end) == [
               {0, true},
               {2, false}
             ]

      assert_receive {[:ex_iec61850, :client, :report, :segment], %{count: 1, segments: 1},
                      %{
                        connection_id: ^client,
                        session_id: ^session,
                        rcb_reference: "LD/LN.BR.brcb01",
                        entry_id: <<1::64>>,
                        outcome: :complete,
                        reason: nil
                      } = meta}

      refute Map.has_key?(meta, :indexed_values)
      refute_receive {:report_error, _, _}, 50
    end

    test "multi-segment sequential arrival (0 -> 1 -> 2) merges members in ascending order" do
      {server, client, session} = connected_peer()
      parent = self()

      :ok =
        IedConnection.install_report_handler(
          client,
          "LD/LN.BR.brcb01",
          "brcb01",
          &send(parent, {:report, &1}),
          reassemble_segments: true,
          error_handler: &send(parent, {:report_error, &1, &2})
        )

      eid = <<42::64>>
      send_segment(server, "brcb01", eid, 1, 0, true, [{3, true}])
      refute_receive {:report, _}, 50

      assert_receive {[:ex_iec61850, :client, :report, :segment], %{count: 1, segments: 1},
                      %{session_id: ^session, outcome: :pending, reason: nil, entry_id: ^eid}}

      send_segment(server, "brcb01", eid, 1, 1, true, [{1, false}])
      refute_receive {:report, _}, 50

      assert_receive {[:ex_iec61850, :client, :report, :segment], %{count: 1, segments: 2},
                      %{session_id: ^session, outcome: :pending, reason: nil, entry_id: ^eid}}

      send_segment(server, "brcb01", eid, 1, 2, false, [{0, true}])

      assert_receive {:report, %ClientReport{} = rpt}, 1_000
      assert rpt.sub_seq_num == 0
      assert rpt.more_segments_follow == false
      assert rpt.entry_id == eid

      assert Enum.map(rpt.indexed_values, fn {i, %MmsValue{value: v}} -> {i, v} end) == [
               {0, true},
               {1, false},
               {3, true}
             ]

      assert_receive {[:ex_iec61850, :client, :report, :segment], %{count: 1, segments: 3},
                      %{session_id: ^session, outcome: :complete, reason: nil, entry_id: ^eid}}

      refute_receive {:report_error, _, _}, 50
    end

    test "identical duplicate segment is ignored idempotently; conflicting duplicate triggers :segment_conflict" do
      {server, client, _session} = connected_peer()
      parent = self()

      :ok =
        IedConnection.install_report_handler(
          client,
          "LD/LN.BR.brcb01",
          "brcb01",
          &send(parent, {:report, &1}),
          reassemble_segments: true,
          error_handler: &send(parent, {:report_error, &1, &2})
        )

      eid = <<7::64>>
      send_segment(server, "brcb01", eid, 1, 0, true, [{0, true}])
      # Identical duplicate of segment 0 -> ignored idempotently
      send_segment(server, "brcb01", eid, 1, 0, true, [{0, true}])
      send_segment(server, "brcb01", eid, 1, 1, false, [{1, false}])

      assert_receive {:report, %ClientReport{} = rpt}, 1_000
      assert length(rpt.indexed_values) == 2
      refute_receive {:report_error, _, _}, 50

      # Now test conflicting duplicate segment
      eid2 = <<8::64>>
      send_segment(server, "brcb01", eid2, 2, 0, true, [{0, true}])
      send_segment(server, "brcb01", eid2, 2, 0, true, [{0, false}])

      assert_receive {:report_error, :segment_conflict,
                      %{rcb_reference: "LD/LN.BR.brcb01", entry_id: ^eid2}},
                     1_000

      assert_receive {[:ex_iec61850, :client, :report, :segment], %{count: 1},
                      %{outcome: :error, reason: :segment_conflict}}
    end

    test "missing segment, overlap, limits, missing first segment, identity mismatch, timeout, and disconnect" do
      {server, client, _session} = connected_peer()
      parent = self()

      :ok =
        IedConnection.install_report_handler(
          client,
          "LD/LN.BR.brcb01",
          "brcb01",
          &send(parent, {:report, &1}),
          reassemble_segments: true,
          segment_limits: [max_segments: 2, max_members: 3, timeout_ms: 80],
          error_handler: &send(parent, {:report_error, &1, &2})
        )

      # Missing first segment
      send_segment(server, "brcb01", <<1::64>>, 1, 1, false, [{0, true}])
      assert_receive {:report_error, :missing_first_segment, _}, 1_000

      # Missing segment (0 -> 2)
      send_segment(server, "brcb01", <<2::64>>, 2, 0, true, [{0, true}])
      send_segment(server, "brcb01", <<2::64>>, 2, 2, false, [{1, true}])
      assert_receive {:report_error, :missing_segment, _}, 1_000

      # Member overlap
      send_segment(server, "brcb01", <<3::64>>, 3, 0, true, [{1, true}])
      send_segment(server, "brcb01", <<3::64>>, 3, 1, false, [{1, false}])
      assert_receive {:report_error, :segment_member_overlap, _}, 1_000

      # Identity mismatch
      send_segment(server, "brcb01", <<4::64>>, 4, 0, true, [{0, true}])
      send_segment(server, "brcb01", <<5::64>>, 5, 1, false, [{1, true}])
      assert_receive {:report_error, :segment_identity_mismatch, _}, 1_000

      # Segment limit exceeded (max_segments: 2 -> segment 1 with more_segments_follow: true exceeds)
      send_segment(server, "brcb01", <<6::64>>, 6, 0, true, [{0, true}])
      send_segment(server, "brcb01", <<6::64>>, 6, 1, true, [{1, true}])
      assert_receive {:report_error, :segment_limit, _}, 1_000

      # Timeout after first segment
      send_segment(server, "brcb01", <<7::64>>, 7, 0, true, [{0, true}])
      assert_receive {:report_error, :segment_timeout, %{entry_id: <<7::64>>}}, 1_000

      assert_receive {[:ex_iec61850, :client, :report, :segment], %{count: 1, segments: 1},
                      %{outcome: :timeout, reason: :segment_timeout, entry_id: <<7::64>>}}

      # Disconnect during pending assembly
      send_segment(server, "brcb01", <<8::64>>, 8, 0, true, [{0, true}])
      assert_receive {[:ex_iec61850, :client, :report, :segment], _,
                      %{outcome: :pending, entry_id: <<8::64>>}},
                     1_000

      :ok = IsoServer.stop_listening(server)

      assert_receive {:report_error, :connection_lost, %{entry_id: <<8::64>>}}, 1_000

      assert_receive {[:ex_iec61850, :client, :report, :segment], _,
                      %{outcome: :error, reason: :connection_lost, entry_id: <<8::64>>}}
    end
  end

  # =========================================================================
  # ISSUE-02: session_id and stale session report isolation
  # =========================================================================

  describe "ISSUE-02: session_id & stale session isolation" do
    test "ReconnectWorker supports 2-arity on_connected(conn, session_id) and isolates stale reports" do
      {server, _unused_client, _unused_session} = connected_peer()
      {:ok, port} = :inet.port(:sys.get_state(server).listen_socket)
      parent = self()

      worker =
        start_supervised!(
          {ReconnectWorker,
           host: "127.0.0.1",
           port: port,
           initial_backoff_ms: 20,
           on_connected: fn conn, sid ->
             send(parent, {:connected, conn, sid})
           end}
        )

      assert_receive {:connected, conn, sid1}, 1_000
      assert IedConnection.session_id(conn) == sid1
      assert ReconnectWorker.session_id(worker) == sid1

      # Register report handler under session 1
      :ok =
        IedConnection.install_report_handler(
          conn,
          "LD/LN.RP.urcb01",
          "urcb01",
          &send(parent, {:s1_report, &1})
        )

      # Capture the raw socket & iso before disconnect to simulate an in-flight late TCP frame
      old_iso = :sys.get_state(conn).iso
      old_sock = old_iso.socket

      # Disconnect & reconnect -> session 2
      :ok = IsoServer.stop_listening(server)
      Process.sleep(40)
      :ok = IsoServer.start_listening(server, port)
      assert_receive {:connected, ^conn, sid2}, 2_000
      assert sid2 != sid1

      # 1) A report arriving on the NEW session before S2 re-registers must NOT hit S1's handler
      send_segment(server, "urcb01", <<1::64>>, 1, 0, false, [{0, true}])
      refute_receive {:s1_report, _}, 100

      assert_receive {[:ex_iec61850, :client, :report, :disposition], %{count: 1},
                      %{
                        connection_id: ^conn,
                        session_id: ^sid2,
                        disposition: :stale_session,
                        result: :stale_session,
                        rpt_id: "urcb01"
                      }},
                     1_000

      # 2) A late TCP packet from the OLD socket arriving after reconnect must NOT hit any handler
      #    and must emit disposition: :stale_session with old session_id
      mms_pdu =
        MmsInformationReport.encode("RPT", [
          MmsValue.new_visible_string("urcb01"),
          MmsValue.new_bit_string(10, 0),
          MmsValue.new_bit_string(1, 1),
          MmsValue.new_boolean(true)
        ])

      tpkt_frame = wrap_iso_tpkt(mms_pdu)
      send(conn, {:tcp, old_sock, tpkt_frame})

      refute_receive {:s1_report, _}, 100

      assert_receive {[:ex_iec61850, :client, :report, :disposition], %{count: 1},
                      %{
                        connection_id: ^conn,
                        session_id: ^sid1,
                        disposition: :stale_session,
                        result: :stale_session,
                        rpt_id: "urcb01"
                      }},
                     1_000
    end
  end

  # =========================================================================
  # ISSUE-03: enable_file_service / enable_dynamic_data_set_service flags
  # =========================================================================

  describe "ISSUE-03: server service disable flags" do
    test "disabling file service and dynamic data sets rejects those MMS services while reads and static reports still work" do
      model = DynamicModel.create_ied_model("simpleIO")
      {model, ld} = DynamicModel.create_logical_device("GenericIO", model)
      {ld, ln} = DynamicModel.create_logical_node("GGIO1", ld)
      {ln, _} = Cdc.mv_create("AnIn1", ln)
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

      model = %{model | logical_devices: [%{ld | logical_nodes: [ln]}]}
      cfg = IedServerConfig.create(enable_file_service: false, enable_dynamic_data_set_service: false)

      {:ok, server} = ExIEC61850.start_server(model, port: 0, config: cfg, files: %{"a.txt" => "hello"})
      on_exit(fn -> if Process.alive?(server), do: ExIEC61850.stop_server(server) end)

      mms_srv = :sys.get_state(server).mms_server
      {:ok, port} = :inet.port(:sys.get_state(mms_srv).listen_socket)
      {:ok, conn} = ExIEC61850.connect("127.0.0.1", port)
      on_exit(fn -> if Process.alive?(conn), do: ExIEC61850.disconnect(conn) end)

      # File services rejected with confirmed error
      assert {:error, :confirmed_error} = IedConnection.get_file_directory(conn, "")
      assert {:error, :confirmed_error} = IedConnection.get_file(conn, "a.txt")
      assert {:error, :confirmed_error} = IedConnection.delete_file(conn, "a.txt")
      assert {:error, :confirmed_error} = IedConnection.set_file(conn, "src.txt", "dst.txt")

      # Dynamic data set creation / deletion rejected with confirmed error
      assert {:error, :confirmed_error} =
               IedConnection.create_data_set(conn, "simpleIOGenericIO/GGIO1.DynDS", [
                 {"simpleIOGenericIO/GGIO1.AnIn1.mag.f", :mx}
               ])

      assert {:error, :confirmed_error} =
               IedConnection.delete_data_set(conn, "simpleIOGenericIO/GGIO1.DynDS")

      # Regular reads, static data set directory, and static URCB reports continue to work
      assert {:ok, ["simpleIOGenericIO"]} = IedConnection.get_logical_device_list(conn)

      assert {:ok, %MmsValue{}} =
               IedConnection.read_object(conn, "simpleIOGenericIO/GGIO1.AnIn1.mag.f", :mx)

      assert {:ok, %{entries: [_]}} =
               IedConnection.get_data_set_directory(conn, "simpleIOGenericIO/GGIO1$Events")

      parent = self()
      rcb_ref = "simpleIOGenericIO/GGIO1.RP.EventsRCB"
      {:ok, rcb} = IedConnection.get_rcb_values(conn, rcb_ref)

      :ok =
        IedConnection.install_report_handler(conn, rcb_ref, rcb.rpt_id, &send(parent, {:urcb, &1}))

      :ok = IedConnection.set_rcb_values(conn, ClientReportControl.set_rpt_ena(rcb, true), [:rpt_ena])
      :ok = ExIEC61850.update_value(server, "simpleIOGenericIO/GGIO1.AnIn1.mag.f", 42.5)
      assert_receive {:urcb, %ClientReport{}}, 1_000
    end
  end

  # =========================================================================
  # ISSUE-06: telemetry_context passthrough without overwriting native fields
  # =========================================================================

  describe "ISSUE-06: telemetry_context passthrough" do
    test "client and server merge telemetry_context without letting it overwrite native fields" do
      icd_path = Path.expand("../../tools/model_generator/sample_model.icd", __DIR__)

      {:ok, server} =
        ExIEC61850.start_server(icd_path,
          port: 0,
          telemetry_context: %{channel_id: "srv1", config_revision: 9, result: :spoofed}
        )

      on_exit(fn -> if Process.alive?(server), do: ExIEC61850.stop_server(server) end)

      assert_receive {[:ex_iec61850, :server, :start], _,
                      %{channel_id: "srv1", config_revision: 9}},
                     1_000

      mms_srv = :sys.get_state(server).mms_server
      {:ok, port} = :inet.port(:sys.get_state(mms_srv).listen_socket)

      {:ok, conn} =
        ExIEC61850.connect("127.0.0.1", port,
          telemetry_context: %{channel_id: "ch1", config_revision: 3, result: :spoofed}
        )

      on_exit(fn -> if Process.alive?(conn), do: ExIEC61850.disconnect(conn) end)

      assert_receive {[:ex_iec61850, :client, :connection, :attempt], _,
                      %{channel_id: "ch1", config_revision: 3, result: :ok}},
                     1_000

      assert {:ok, _} = IedConnection.get_logical_device_list(conn)

      assert_receive {[:ex_iec61850, :client, :request, :stop], _,
                      %{
                        channel_id: "ch1",
                        config_revision: 3,
                        operation: :get_logical_device_list,
                        result: :ok
                      }},
                     1_000

      assert_receive {[:ex_iec61850, :mms, :request, :stop], _,
                      %{channel_id: "ch1", config_revision: 3, result: :ok}},
                     1_000
    end
  end

  # =========================================================================
  # Helpers
  # =========================================================================

  defp connected_peer do
    parent = self()

    server =
      start_supervised!(
        {IsoServer,
         on_associate: &MmsServer.handle_associate/1,
         on_message: fn socket, _pdu ->
           send(parent, {:request, socket})
           :noreply
         end}
      )

    :ok = IsoServer.start_listening(server, 0)
    {:ok, port} = :inet.port(:sys.get_state(server).listen_socket)
    client = start_supervised!({Client, []})
    :ok = Client.connect(client, "127.0.0.1", port)

    assert_receive {[:ex_iec61850, :client, :connection, :attempt], _,
                    %{connection_id: ^client, session_id: session, result: :ok}}

    {server, client, session}
  end

  defp send_segment(server, rpt_id, entry_id, seq_num, sub_seq_num, more?, indexed_bools) do
    options =
      ReportOptions.seq_num() + ReportOptions.entry_id() + ReportOptions.conf_rev() +
        ReportOptions.segmentation()

    mask = Enum.reduce(indexed_bools, 0, fn {idx, _}, acc -> Bitwise.bor(acc, Bitwise.bsl(1, idx)) end)
    bit_size = Enum.reduce(indexed_bools, 1, fn {idx, _}, acc -> max(acc, idx + 1) end)
    sorted_vals = indexed_bools |> Enum.sort() |> Enum.map(fn {_, v} -> MmsValue.new_boolean(v) end)

    values =
      [
        MmsValue.new_visible_string(rpt_id),
        MmsValue.new_bit_string(10, options),
        MmsValue.new_unsigned(seq_num),
        MmsValue.new_octet_string(entry_id),
        MmsValue.new_unsigned(1),
        MmsValue.new_unsigned(sub_seq_num),
        MmsValue.new_boolean(more?),
        MmsValue.new_bit_string(bit_size, mask)
      ] ++ sorted_vals

    MmsServer.send_information_report(server, :all, "RPT", values)
  end

  defp wrap_iso_tpkt(mms_pdu) do
    mms_pdu
    |> then(&IsoPresentation.encode_user_data(3, &1))
    |> IsoSession.encode_data()
    |> Cotp.encode_dt()
    |> Tpkt.encode()
  end
end
