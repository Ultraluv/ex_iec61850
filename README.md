# ExIEC61850

Pure Elixir implementation of the **IEC 61850** protocol stack (MMS, GOOSE, Sampled Values, R-GOOSE/R-SV, SNTP, SCL/CFG Parser, Data Model, 36 CDCs) with built-in `:telemetry ~> 1.4` instrumentation.

## Installation

Add `ex_iec61850` to your `mix.exs` dependencies. It depends on `:telemetry ~> 1.4`.

```elixir
def deps do
  [
    {:ex_iec61850, "~> 0.1.4"}
  ]
end
```

## Quick Start

```elixir
# Start a server directly from an SCL (.icd/.cid/.scd) or .cfg file
{:ok, server} = ExIEC61850.start_server("tools/model_generator/sample_model.icd", port: 10102, name: :my_ied)
:ok = ExIEC61850.update_value(:my_ied, "simpleIOGenericIO/GGIO1.SPCSO1.stVal", true)

# Connect a client (supports :tls, :password, :name, :closed_handler)
{:ok, conn} = ExIEC61850.connect("127.0.0.1", 10102, name: :my_client)
{:ok, lds} = ExIEC61850.logical_devices(:my_client)
{:ok, val} = ExIEC61850.read(:my_client, "simpleIOGenericIO/GGIO1.SPCSO1.stVal", :st)

:ok = ExIEC61850.disconnect(conn)
:ok = ExIEC61850.stop_server(server)
```

## Architecture & Modules

| Layer / Feature | Directory / Modules |
|---|---|
| Stack Configuration | `config/config.exs`, `ExIEC61850.Config` |
| Binary Conversions | `ExIEC61850.Common.Conversions` |
| Ethernet L2 HAL | `ExIEC61850.Hal.Ethernet` (Linux `AF_PACKET` via `:socket`) |
| ASN.1 BER | `ExIEC61850.Mms.Asn1.{BerInteger, BerEncoder, BerDecode}` |
| ISO Transport (TPKT/COTP) | `ExIEC61850.Mms.IsoCotp.{Tpkt, Cotp}` |
| ISO Session / Presentation / ACSE | `ExIEC61850.Mms.{IsoSession, IsoPresentation, IsoAcse.Acse}` |
| ISO Client / Server | `ExIEC61850.Mms.{IsoCommon.IsoConnectionParameters, IsoClient.IsoClientConnection, IsoServer.{IsoServer, IsoConnection}}` |
| MMS Common | `ExIEC61850.Mms.IsoMms.Common.{MmsValue, MmsTypeSpec, MmsCommonMsg}` |
| MMS Client Services | `ExIEC61850.Mms.IsoMms.Client.*` (11 service modules) |
| MMS Server Services | `ExIEC61850.Mms.IsoMms.Server.*` (12 service modules) |
| IEC 61850 Common Types | `ExIEC61850.IEC61850.Common.*` |
| IEC 61850 Client | `ExIEC61850.IEC61850.Client.{IedConnection, ReconnectWorker, ClientControl, ClientReport, ClientReportControl, ReportSegments, ClientGooseControl, ClientSvControl, ClientDataSet}` |
| Data Model & 36 CDCs | `ExIEC61850.IEC61850.Server.Model.{Model, DynamicModel, Cdc, ConfigFileParser, SclParser}` |
| MMS Mapping / Control / Reporting | `ExIEC61850.IEC61850.Server.MmsMapping.{MmsMapping, Control, Reporting, MmsGoose, MmsSv}` |
| IED Server | `ExIEC61850.IEC61850.Server.Impl.{IedServer, IedServerConfig}` |
| GOOSE | `ExIEC61850.Goose.{GoosePublisher, GooseSubscriber, GooseReceiver}` |
| Sampled Values (9-2) | `ExIEC61850.SampledValues.{SvPublisher, SvSubscriber}` |
| R-Session (R-GOOSE / R-SV) | `ExIEC61850.RSession.{RSession, RSessionCrypto}` (AES-128/256-GCM + HMAC-SHA256) |
| Journal / Log Storage | `ExIEC61850.Logging.{LogStorage, Drivers.MemoryLogStorage}` |
| Time Synchronization | `ExIEC61850.Sntp.SntpClient` |
| Model & Config Generators | `tools/model_generator/sample_model.icd`, `mix iec61850.gen.{model,config}` |
| Examples, Demos & Fuzzing | `examples/<name>/<file>.exs` (48 examples), `demos/substation_demo.exs`, `fuzz/fuzz_decoders.exs` |

## Telemetry

```elixir
ExIEC61850.Telemetry.attach_default_logger(level: :info)
```

Use `ExIEC61850.Telemetry.events/0` to list emitted events. All paths below begin with `:ex_iec61850`.

| Path | What it records |
|---|---|
| `[:client, :connection, :attempt]`, `[:client, :connection, :closed]` | Association outcome, TCP/TLS/ISO failure stage, close reason, and in-flight count at disconnect. |
| `[:client, :reconnect, :scheduled]` | Retry attempt, backoff delay in milliseconds, and the preceding failure reason. |
| `[:mms, :request, :stop]`, `[:mms, :response, :unmatched]` | Request duration and outcome, access or service error codes when available, and late or unknown invoke IDs. |
| `[:client, :rcb, :result]` | RCB reads, writes by attribute, and report handler registration or removal, including `RptID` conflicts. |
| `[:client, :report, :received]`, `[:client, :report, :disposition]`, `[:client, :report, :segment]` | One event per registered report even with both callbacks enabled, stale-session / unregistered report dispositions (`disposition: :stale_session`), and bounded BRCB segment reassembly progress/outcomes (`:pending`, `:complete`, `:timeout`, `:error`) without leaking raw payload values. |
| `[:server, :report, :generated]`, `[:server, :report, :buffered]`, `[:server, :report, :evicted]` | Report generation, BRCB buffer admission, and eviction. |
| `[:server, :report, :replay_selected]`, `[:server, :report, :cursor]`, `[:server, :report, :buffer_cleared]`, `[:server, :report, :send_result]` | Replay selection, cursor outcome, buffer clearing, and local socket send result. |

Correlate client events by `:connection_id` and `:session_id`, and MMS requests within a
session by `:invoke_id`. Durations use native monotonic time units. An MMS request that
receives no response within 10 seconds returns `{:error, :timeout}` and is removed from
the pending requests. Its late response can be reported separately.

The legacy `[:server, :report, :sent]` event still records generation after an attribute
update. Use `[:server, :report, :send_result]` to measure acceptance by the local TCP/TLS
socket and `:replay_id` to associate those results with the selected replay batch.

### Client Reliability & Server Security Options

- **Bounded BRCB Segment Reassembly**: Pass `reassemble_segments: true` (with optional `segment_limits: [max_segments: 64, max_members: 4096, max_bytes: 262_144, timeout_ms: 5_000]`, `member_count:`, and `error_handler: fn reason, meta -> ... end`) to `IedConnection.install_report_handler/5`.
- **Session Isolation**: Retrieve the active session reference via `IedConnection.session_id/1` or `ReconnectWorker.session_id/1`, or pass a 2-arity `on_connected: fn conn, session_id -> ... end` callback to `ReconnectWorker`. Late reports from closed or replaced sessions are dropped and reported with `disposition: :stale_session`.
- **Service Disable Flags**: `IedServerConfig.create(enable_file_service: false, enable_dynamic_data_set_service: false)` is enforced in `MmsServer`, rejecting MMS file and dynamic dataset write requests with a confirmed error while leaving reads and static reports unaffected.
- **Telemetry Context**: Pass optional `telemetry_context: %{...}` (flat scalar map) to `ExIEC61850.connect/3`, `IedConnection.create/1`, `ReconnectWorker.start_link/1`, `IedServer.create/2`, or `ExIEC61850.start_server/2`. Native library metadata keys are never overwritten by caller context.

## Running Tests, Fuzzing, Demos & Examples

```bash
mix deps.get
mix compile --warnings-as-errors
mix test
mix test test/ex_iec61850/telemetry_test.exs
mix run fuzz/fuzz_decoders.exs 500
mix run demos/substation_demo.exs

# Client/Server example:
mix run examples/server_example_basic_io/server_example_basic_io.exs 10102
mix run examples/iec61850_client_example2/client_example2.exs 127.0.0.1 10102
```
