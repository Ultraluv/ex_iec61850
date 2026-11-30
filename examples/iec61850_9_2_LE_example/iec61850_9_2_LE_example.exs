# Example: iec61850 9 2 LE example
# Usage: mix run examples/iec61850_9_2_LE_example/iec61850_9_2_LE_example.exs [interface]
alias ExIEC61850.IEC61850.Common.PhyComAddress
alias ExIEC61850.SampledValues.SvPublisher

iface = System.argv() |> List.first("eth0")

pub =
  SvPublisher.create(
    %PhyComAddress{app_id: 0x4000, dst_address: <<0x01, 0x0C, 0xCD, 0x04, 0x00, 0x01>>},
    iface
  )

{pub, asdu} = SvPublisher.add_asdu(pub, "4000", nil, 1)

asdu =
  Enum.reduce(1..8, asdu, fn i, acc ->
    acc |> SvPublisher.ASDU.add_int32(i * 100) |> SvPublisher.ASDU.add_int32(0)
  end)

pub = %{pub | asdus: [asdu]}
{:ok, frame} = SvPublisher.publish(pub)
IO.puts("9-2LE SV frame published (#{byte_size(frame)} bytes)")
