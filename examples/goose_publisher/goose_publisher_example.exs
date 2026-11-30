# Example: goose publisher
# Run with: mix run examples/goose_publisher/goose_publisher_example.exs

alias ExIEC61850.IEC61850.Common.PhyComAddress
alias ExIEC61850.Goose.GoosePublisher
alias ExIEC61850.Mms.IsoMms.Common.MmsValue

pub =
  GoosePublisher.create(%PhyComAddress{app_id: 0x1000})
  |> GoosePublisher.set_go_cb_ref("simpleIOGenericIO/LLN0$GO$gcbAnalogValues")
  |> GoosePublisher.set_data_set_ref("simpleIOGenericIO/LLN0$AnalogValues")
  |> GoosePublisher.set_go_id("simpleIO_G1")

{:ok, _pub, frame} =
  GoosePublisher.publish(pub, [MmsValue.new_integer(1234), MmsValue.new_boolean(true)])

IO.puts("Encoded GOOSE frame (#{byte_size(frame)} bytes)")
