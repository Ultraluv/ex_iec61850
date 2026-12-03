# Changelog

## 0.1.4

### Added

- Built-in bounded BRCB segmented report reassembly (`ExIEC61850.IEC61850.Client.ReportSegments`) via optional `reassemble_segments: true`, `segment_limits`, `member_count`, and `error_handler` on `IedConnection.install_report_handler/5`, plus `[:ex_iec61850, :client, :report, :segment]` telemetry.
- Stable `session_id/1` API on `IedConnection`, `MmsClientConnection`, and `ReconnectWorker`, optional 2-arity `on_connected(conn, session_id)` callback, and stale-session report isolation with `disposition: :stale_session` on `[:ex_iec61850, :client, :report, :disposition]`.
- Optional `telemetry_context` metadata passthrough across client and server APIs without allowing caller context to overwrite native library keys.

### Fixed

- Enforced `IedServerConfig` `enable_file_service: false` and `enable_dynamic_data_set_service: false` flags in `MmsServer`, returning MMS `ConfirmedError` when disabled while keeping reads and static URCB/BRCB reporting unaffected.

## 0.1.3

### Added

- Optional `:bind_ip` IPv4 tuple option on `ExIEC61850.IEC61850.Server.Impl.IedServer.create/2` and `ExIEC61850.start_server/2` to bind TCP/TLS MMS listeners to a specific IPv4 interface while preserving existing default listening behavior when omitted.
- Validation in `IsoServer` returning `{:error, :invalid_bind_ip}` when `:bind_ip` is not `nil` or a valid IPv4 tuple.

## 0.1.1

### Added

- Session-correlated telemetry for connection attempts, disconnects, reconnect backoff, and MMS request outcomes.
- RCB configuration outcomes, report parsing and dispatch telemetry, and BRCB generation, buffering, replay, and socket send events.

### Fixed

- MMS requests with no response are removed from the pending set after 10 seconds and return `{:error, :timeout}`. Late responses are reported separately.
- Reports expose dataset member indices and decode optional segmentation headers and BRCB overflow flags.

## 0.1.0

### Added
- Full pure-Elixir IEC 61850 protocol stack across 71 modules (`mms/`, `iec61850/`, `goose/`, `sampled_values/`, `r_session/`, `logging/`, `sntp/`, `hal/`, `common/`).
- Complete ASN.1 BER, TPKT, COTP, ISO Session, ISO Presentation, ACSE (with password authentication), and MMS client/server services.
- All 36 IEC 61850 Common Data Classes (CDCs), dynamic model builder, `.cfg` parser, SCL (`.icd`/`.scd`/`.cid`) XML parser, and Mix model/config generators.
- Control state machine (Direct, SBO, SBOw, Cancel), BRCB/URCB reporting, Setting Group Control Blocks, file transfer, and journal storage.
- GOOSE, Sampled Values (9-2), R-GOOSE/R-SV with AES-128/256-GCM encryption and HMAC-SHA256 verification, SNTP client, and Linux `AF_PACKET` Ethernet L2 transport.
- Built-in `:telemetry ~> 1.4` instrumentation across client, server, MMS, GOOSE, SV, and R-Session layers.
- 48 example scripts, end-to-end substation demo, and decoder fuzzing harness.
