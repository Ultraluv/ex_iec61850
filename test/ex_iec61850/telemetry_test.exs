defmodule ExIEC61850.TelemetryTest do
  use ExUnit.Case, async: false

  alias ExIEC61850.IEC61850.Client.{IedConnection, ReconnectWorker}
  alias ExIEC61850.IEC61850.Common.{ReportOptions, TriggerOptions}
  alias ExIEC61850.IEC61850.Server.MmsMapping.Reporting
  alias ExIEC61850.IEC61850.Server.Model.DynamicModel
  alias ExIEC61850.Mms.IsoCommon.IsoConnectionParameters
  alias ExIEC61850.Mms.IsoMms.Client.MmsClientConnection, as: Client
  alias ExIEC61850.Mms.IsoMms.Common.{MmsCommonMsg, MmsValue}
  alias ExIEC61850.Mms.IsoMms.Server.MmsServer
  alias ExIEC61850.Mms.IsoServer.IsoServer
  alias ExIEC61850.Telemetry

  setup do
    handler = make_ref()

    :ok = :telemetry.attach_many(handler, Telemetry.events(), &__MODULE__.forward_event/4, self())
    on_exit(fn -> :telemetry.detach(handler) end)
  end

  def forward_event(event, measurements, metadata, owner) do
    send(owner, {event, measurements, metadata})
  end

  test "connection telemetry separates TCP, TLS and ISO failures" do
    {:ok, listener} = :gen_tcp.listen(0, [:binary, active: false])
    {:ok, port} = :inet.port(listener)

    peer =
      Task.async(fn ->
        for _ <- 1..2 do
          {:ok, socket} = :gen_tcp.accept(listener, 2_000)
          :gen_tcp.close(socket)
        end
      end)

    plain = start_supervised!({Client, []}, id: :plain)
    tls_params = %IsoConnectionParameters{tls_options: [verify: :verify_none]}
    tls = start_supervised!({Client, [params: tls_params]}, id: :tls)

    assert {:error, _} = Client.connect(tls, "127.0.0.1", port)

    assert_receive {[:ex_iec61850, :client, :connection, :attempt], _,
                    %{connection_id: ^tls, stage: :tls, transport: :tls, result: :error}}

    assert {:error, _} = Client.connect(plain, "127.0.0.1", port)

    assert_receive {[:ex_iec61850, :client, :connection, :attempt], _,
                    %{connection_id: ^plain, stage: :iso_association, result: :error}}

    Task.await(peer)
    :gen_tcp.close(listener)

    assert {:error, :econnrefused} = Client.connect(plain, "127.0.0.1", port)

    assert_receive {[:ex_iec61850, :client, :connection, :attempt], _,
                    %{connection_id: ^plain, stage: :tcp, reason: :econnrefused}}
  end

  test "reconnect scheduling links the previous session to the next attempt" do
    {server, _client, _session} = connected_peer()
    {:ok, port} = :inet.port(:sys.get_state(server).listen_socket)

    worker =
      start_supervised!({ReconnectWorker, host: "127.0.0.1", port: port, initial_backoff_ms: 20})

    connection = ReconnectWorker.get_connection(worker)

    assert_receive {[:ex_iec61850, :client, :connection, :attempt], _,
                    %{connection_id: ^connection, session_id: old_session, result: :ok}}

    :ok = IsoServer.stop_listening(server)

    assert_receive {[:ex_iec61850, :client, :reconnect, :scheduled], %{delay_ms: 20},
                    %{
                      connection_id: ^connection,
                      session_id: ^old_session,
                      attempt: 1,
                      reason: :connection_lost
                    }},
                   1_000

    :ok = IsoServer.start_listening(server, port)

    assert_receive {[:ex_iec61850, :client, :connection, :attempt], _,
                    %{connection_id: ^connection, session_id: new_session, result: :ok}},
                   1_000

    assert new_session != old_session
  end

  test "an unanswered request expires once and a late response is counted separately" do
    {server, client, session} = connected_peer()
    task = Task.async(fn -> Client.identify(client) end)

    assert_receive {:request, socket}, 1_000
    assert_receive {[:ex_iec61850, :mms, :pdu, :sent], _, %{invoke_id: id, session_id: ^session}}
    assert {:error, :timeout} = Task.await(task, 11_000)
    assert :sys.get_state(client).pending == %{}

    assert_receive {[:ex_iec61850, :mms, :request, :stop], %{duration: duration},
                    %{invoke_id: ^id, session_id: ^session, result: :timeout}}

    assert System.convert_time_unit(duration, :native, :millisecond) >= 9_900
    IsoServer.send_unconfirmed(server, socket, MmsCommonMsg.encode_confirmed_error(id, 4))

    assert_receive {[:ex_iec61850, :mms, :response, :unmatched], _,
                    %{invoke_id: ^id, session_id: ^session, reason: :late, service_error_code: 4}},
                   1_000

    refute_receive {[:ex_iec61850, :mms, :request, :stop], _, %{invoke_id: ^id}}
  end

  test "local close drains in-flight requests and retains session correlation" do
    {_server, client, session} = connected_peer()
    task = Task.async(fn -> Client.identify(client) end)
    assert_receive {:request, _socket}, 1_000

    assert :ok = Client.close(client)
    assert {:error, :local_close} = Task.await(task)

    assert_receive {[:ex_iec61850, :client, :connection, :closed], %{pending_count: 1},
                    %{session_id: ^session, reason: :local_close}}

    assert_receive {[:ex_iec61850, :mms, :request, :stop], _,
                    %{session_id: ^session, result: :disconnected, reason: :local_close}}
  end

  test "registered segmented report is counted once when both handlers run" do
    {server, client, session} = connected_peer()
    parent = self()
    :ok = Client.set_report_handler(client, &send(parent, {:global, &1}))

    :ok =
      IedConnection.install_report_handler(client, "rcb", "report", &send(parent, {:report, &1}))

    assert {:error, :report_id_conflict} =
             IedConnection.install_report_handler(client, "other", "report", fn _ -> :ok end)

    assert_receive {[:ex_iec61850, :client, :rcb, :result], _,
                    %{session_id: ^session, operation: :register, reason: :report_id_conflict}}

    options = ReportOptions.segmentation() + ReportOptions.buffer_overflow()

    MmsServer.send_information_report(server, :all, "RPT", [
      MmsValue.new_visible_string("report"),
      MmsValue.new_bit_string(10, options),
      MmsValue.new_boolean(false),
      MmsValue.new_unsigned(2),
      MmsValue.new_boolean(true),
      MmsValue.new_bit_string(4, 8),
      MmsValue.new_boolean(true)
    ])

    assert_receive {:global, _}, 1_000
    assert_receive {:report, %{indexed_values: [{3, _}]}}

    assert_receive {[:ex_iec61850, :client, :report, :received],
                    %{member_count: 1, member_failure_count: 0},
                    %{
                      session_id: ^session,
                      result: :ok,
                      sub_seq_num: 2,
                      more_segments_follow: true,
                      buf_ovfl: false
                    } = metadata}

    refute Map.has_key?(metadata, :seq_num)
    refute_receive {[:ex_iec61850, :client, :report, :received], _, %{session_id: ^session}}
  end

  test "disabled BRCB buffers reports, then links replay selection to socket sends" do
    {server, _client, _session} = connected_peer()
    model = DynamicModel.create_ied_model("IED")
    {model, ld} = DynamicModel.create_logical_device("LD", model)
    {ld, ln} = DynamicModel.create_logical_node("LLN0", ld)
    {ln, ds} = DynamicModel.create_data_set("events", ln, "IEDLD")
    ds = DynamicModel.create_data_set_entry(ds, "IEDLD/LLN0.status")
    ln = %{ln | data_sets: [ds]}
    model = %{model | logical_devices: [%{ld | logical_nodes: [ln]}]}

    ref = "IEDLD/LLN0$BR$events"
    overflow = ReportOptions.buffer_overflow()

    rcb = %Reporting.ReportInstance{
      rcb_ref: ref,
      rpt_id: "buffered",
      data_set_name: "events",
      buffered?: true,
      armed?: true,
      trg_ops: TriggerOptions.data_changed(),
      opt_flds: overflow
    }

    rcbs =
      Enum.reduce(1..101, %{ref => rcb}, fn _, rcbs ->
        {rcbs, []} =
          Reporting.notify_attribute_update(rcbs, "IEDLD/LLN0.status", :data_changed, model, %{})

        rcbs
      end)

    assert_receive {[:ex_iec61850, :server, :report, :generated], _,
                    %{rcb_ref: ^ref, enabled: false}}

    assert_receive {[:ex_iec61850, :server, :report, :buffered], %{buffer_depth: 100},
                    %{rcb_ref: ^ref}}

    assert_receive {[:ex_iec61850, :server, :report, :evicted], %{count: 1}, %{rcb_ref: ^ref}}
    refute_receive {[:ex_iec61850, :server, :report, :send_result], _, %{rcb_ref: ^ref}}

    assert {{:error, 11}, ^rcbs, []} =
             Reporting.write_rcb(
               rcbs,
               ref <> "$EntryID",
               MmsValue.new_octet_string(<<1::64>>),
               :all,
               model,
               %{}
             )

    assert_receive {[:ex_iec61850, :server, :report, :cursor], _,
                    %{rcb_ref: ^ref, result: :error, reason: 11}}

    # Resume from the oldest retained entry.
    assert {:ok, rcbs, []} =
             Reporting.write_rcb(
               rcbs,
               ref <> "$EntryID",
               MmsValue.new_octet_string(<<0::64>>),
               :all,
               model,
               %{}
             )

    assert {:ok, _, [{:all, report, metadata} | _]} =
             Reporting.write_rcb(
               rcbs,
               ref <> "$RptEna",
               MmsValue.new_boolean(true),
               :all,
               model,
               %{}
             )

    assert_receive {[:ex_iec61850, :server, :report, :replay_selected], %{replay_count: 100},
                    %{rcb_ref: ^ref, replay_id: batch, first_overflow: true}}

    assert [%MmsValue{}, %MmsValue{}, %MmsValue{type: :boolean, value: true} | _] = report
    MmsServer.send_information_report(server, :all, "RPT", report, metadata)

    assert_receive {[:ex_iec61850, :server, :report, :send_result], _,
                    %{rcb_ref: ^ref, replay_id: ^batch, delivery: :replay, result: :ok}}
  end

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
                    %{
                      connection_id: ^client,
                      transport: :tcp,
                      stage: :associated,
                      session_id: session
                    }}

    {server, client, session}
  end
end
