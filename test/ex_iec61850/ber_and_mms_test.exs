defmodule ExIEC61850.BerAndMmsTest do
  use ExUnit.Case, async: true

  alias ExIEC61850.IEC61850.Common.Timestamp
  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}
  alias ExIEC61850.Mms.IsoAcse.Acse
  alias ExIEC61850.Mms.IsoCotp.{Cotp, Tpkt}
  alias ExIEC61850.Mms.IsoMms.Client.MmsClientInitiate
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue
  alias ExIEC61850.Mms.IsoPresentation
  alias ExIEC61850.Mms.IsoSession

  test "BER TLV roundtrip" do
    bin = BerEncoder.encode_tlv(:context_specific, false, 5, BerEncoder.encode_integer(-42))

    assert {:ok, %{class: :context_specific, constructed?: false, tag: 5, value: val}, <<>>} =
             BerDecode.decode_tlv(bin)

    assert BerDecode.decode_integer(val) == -42
  end

  test "MmsValue BER roundtrip" do
    v =
      MmsValue.new_structure([
        MmsValue.new_boolean(true),
        MmsValue.new_integer(1234),
        MmsValue.new_unsigned(42),
        MmsValue.new_float(3.5),
        MmsValue.new_visible_string("IEC61850"),
        MmsValue.new_bit_string(13, 0b1000000000001),
        MmsValue.new_utc_time(Timestamp.from_ms(1_700_000_000_123))
      ])

    assert {:ok, dec, <<>>} = MmsValue.decode_ber(MmsValue.encode_ber(v))
    assert MmsValue.to_boolean(MmsValue.get_element(dec, 0)) == true
    assert MmsValue.to_integer(MmsValue.get_element(dec, 1)) == 1234
    assert_in_delta MmsValue.to_float(MmsValue.get_element(dec, 3)), 3.5, 0.001
    assert MmsValue.to_string(MmsValue.get_element(dec, 4)) == "IEC61850"
  end

  test "ISO TPKT + COTP + Session + Presentation + ACSE roundtrip" do
    tpkt =
      MmsClientInitiate.encode_request()
      |> Acse.encode_aarq()
      |> IsoPresentation.encode_connect()
      |> IsoSession.encode_connect()
      |> Cotp.encode_dt()
      |> Tpkt.encode()

    assert {:ok, cotp_dec, <<>>} = Tpkt.decode(tpkt)
    assert {:ok, %{type: :dt, payload: spdu_dec}} = Cotp.decode(cotp_dec)
    assert {:ok, %{type: :connect, user_data: ppdu_dec}} = IsoSession.decode(spdu_dec)
    assert {:ok, %{payload: aarq_dec}} = IsoPresentation.decode_user_data(ppdu_dec)
    assert {:ok, %{type: :aarq, mms_payload: mms_dec}} = Acse.decode(aarq_dec)
    assert byte_size(mms_dec) > 0
  end
end
