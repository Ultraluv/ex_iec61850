# Protocol decoder fuzzing harness.
# Hammers BER, TPKT, COTP, Session, Presentation, ACSE, MmsValue, GOOSE, SV, R-Session, and SNTP decoders with random binaries.
# Run with: mix run fuzz/fuzz_decoders.exs [iterations]

alias ExIEC61850.Goose.GooseSubscriber
alias ExIEC61850.Hal.Ethernet
alias ExIEC61850.Mms.Asn1.BerDecode
alias ExIEC61850.Mms.IsoAcse.Acse
alias ExIEC61850.Mms.IsoCotp.{Cotp, Tpkt}
alias ExIEC61850.Mms.IsoMms.Common.MmsValue
alias ExIEC61850.Mms.IsoPresentation
alias ExIEC61850.Mms.IsoSession
alias ExIEC61850.RSession.RSession
alias ExIEC61850.SampledValues.SvSubscriber
alias ExIEC61850.Sntp.SntpClient

iters = System.argv() |> List.first("500") |> String.to_integer()

decoders = [
  {:ber, &BerDecode.decode_tlv/1},
  {:tpkt, &Tpkt.decode/1},
  {:cotp, &Cotp.decode/1},
  {:session, &IsoSession.decode/1},
  {:presentation, &IsoPresentation.decode_user_data/1},
  {:acse, &Acse.decode/1},
  {:mms_value, &MmsValue.decode_ber/1},
  {:goose, &GooseSubscriber.decode_apdu/1},
  {:sv, &SvSubscriber.decode_apdu/1},
  {:r_session, &RSession.decode_spdu/1},
  {:sntp, &SntpClient.decode_response/1},
  {:ethernet, &Ethernet.decode_frame/1}
]

for _ <- 1..iters do
  len = :rand.uniform(128) - 1
  bin = :crypto.strong_rand_bytes(len)

  Enum.each(decoders, fn {name, fun} ->
    try do
      _ = fun.(bin)
    rescue
      e ->
        IO.puts("CRASH in #{name} on #{inspect(bin)}: #{Exception.message(e)}")
        System.halt(1)
    end
  end)
end

IO.puts(
  "Fuzzing passed: #{iters} iterations x #{length(decoders)} decoders = #{iters * length(decoders)} fuzz cases with 0 crashes!"
)
