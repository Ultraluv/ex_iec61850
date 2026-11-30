defmodule ExIEC61850.GooseAndSvTest do
  use ExUnit.Case, async: true

  alias ExIEC61850.Goose.{GoosePublisher, GooseReceiver, GooseSubscriber}
  alias ExIEC61850.IEC61850.Common.PhyComAddress
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue
  alias ExIEC61850.SampledValues.{SvPublisher, SvSubscriber}

  test "GOOSE publisher -> receiver -> subscriber" do
    test_pid = self()
    {:ok, rx} = GooseReceiver.create()

    sub =
      GooseSubscriber.create(
        "simpleIOGenericIO/LLN0$GO$gcbAnalogValues",
        [],
        &send(test_pid, {:goose, &1})
      )

    :ok = GooseReceiver.add_subscriber(rx, sub)
    :ok = GooseReceiver.start(rx)

    pub =
      GoosePublisher.create(%PhyComAddress{app_id: 0x1000})
      |> GoosePublisher.set_go_cb_ref("simpleIOGenericIO/LLN0$GO$gcbAnalogValues")
      |> GoosePublisher.set_data_set_ref("simpleIOGenericIO/LLN0$AnalogValues")
      |> GoosePublisher.set_go_id("simpleIO_G1")

    {:ok, _, frame} =
      GoosePublisher.publish(pub, [MmsValue.new_integer(42), MmsValue.new_boolean(true)])

    :ok = GooseReceiver.handle_packet(rx, frame)
    assert_receive {:goose, %GooseSubscriber{valid: true, st_num: 1, data_set_values: [_, _]}}
  end

  test "SV publisher -> receiver -> subscriber" do
    test_pid = self()
    {:ok, rx} = SvSubscriber.SvReceiver.create()
    sub = SvSubscriber.create("MSVCB01", &send(test_pid, {:sv, &1}))
    :ok = SvSubscriber.SvReceiver.add_subscriber(rx, sub)
    :ok = SvSubscriber.SvReceiver.start(rx)

    pub = SvPublisher.create(%PhyComAddress{app_id: 0x4000})
    {pub, asdu} = SvPublisher.add_asdu(pub, "MSVCB01")
    asdu = asdu |> SvPublisher.ASDU.add_int32(1000) |> SvPublisher.ASDU.add_int32(-500)
    {:ok, frame} = SvPublisher.publish(%{pub | asdus: [asdu]})
    :ok = SvSubscriber.SvReceiver.handle_packet(rx, frame)

    assert_receive {:sv, %SvSubscriber.ASDU{sv_id: "MSVCB01"} = a}
    assert SvSubscriber.ASDU.get_int32(a, 0) == 1000
    assert SvSubscriber.ASDU.get_int32(a, 1) == -500
  end
end
