# Example: sv publisher
# Run with: mix run examples/sv_publisher/sv_publisher_example.exs

alias ExIEC61850.IEC61850.Common.PhyComAddress
alias ExIEC61850.SampledValues.SvPublisher

pub = SvPublisher.create(%PhyComAddress{app_id: 0x4000})
{pub, asdu} = SvPublisher.add_asdu(pub, "svpub1")
asdu = asdu |> SvPublisher.ASDU.add_int32(1000) |> SvPublisher.ASDU.add_int32(2000)
pub = %{pub | asdus: [asdu]}

{:ok, frame} = SvPublisher.publish(pub)
IO.puts("Encoded SV frame (#{byte_size(frame)} bytes)")
