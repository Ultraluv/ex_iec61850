# Changelog

## 0.1.0

### Added
- Full pure-Elixir IEC 61850 protocol stack across 71 modules (`mms/`, `iec61850/`, `goose/`, `sampled_values/`, `r_session/`, `logging/`, `sntp/`, `hal/`, `common/`).
- Complete ASN.1 BER, TPKT, COTP, ISO Session, ISO Presentation, ACSE (with password authentication), and MMS client/server services.
- All 36 IEC 61850 Common Data Classes (CDCs), dynamic model builder, `.cfg` parser, SCL (`.icd`/`.scd`/`.cid`) XML parser, and Mix model/config generators.
- Control state machine (Direct, SBO, SBOw, Cancel), BRCB/URCB reporting, Setting Group Control Blocks, file transfer, and journal storage.
- GOOSE, Sampled Values (9-2), R-GOOSE/R-SV with AES-128/256-GCM encryption and HMAC-SHA256 verification, SNTP client, and Linux `AF_PACKET` Ethernet L2 transport.
- Built-in `:telemetry ~> 1.4` instrumentation across client, server, MMS, GOOSE, SV, and R-Session layers.
- 48 example scripts, end-to-end substation demo, and decoder fuzzing harness.
