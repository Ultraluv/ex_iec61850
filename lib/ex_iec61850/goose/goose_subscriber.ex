defmodule ExIEC61850.Goose.GooseSubscriber do
  @moduledoc "IEC 61850 GOOSE APDU decoder and subscriber filter."

  alias ExIEC61850.IEC61850.Common.Timestamp
  alias ExIEC61850.Mms.Asn1.BerDecode
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue

  defstruct [
    :go_cb_ref,
    :go_id,
    :data_set_ref,
    :app_id,
    :dst_mac,
    :listener,
    :timestamp,
    st_num: 0,
    sq_num: 0,
    conf_rev: 0,
    time_allowed_to_live: 0,
    simulation: false,
    nds_com: false,
    valid: false,
    data_set_values: []
  ]

  @type t :: %__MODULE__{}

  def create(ref, vals \\ [], listener \\ nil),
    do: %__MODULE__{go_cb_ref: ref, data_set_values: vals, listener: listener}

  def set_app_id(s, id), do: %{s | app_id: id}
  def set_dst_mac(s, mac), do: %{s | dst_mac: mac}
  def set_listener(s, fun), do: %{s | listener: fun}

  def decode_apdu(<<_::binary-size(8), 0x61, _::binary>> = frame),
    do: decode_apdu(binary_part(frame, 8, byte_size(frame) - 8))

  def decode_apdu(apdu) when is_binary(apdu) do
    with {:ok, %{class: :application, tag: 1, value: body}, _} <- BerDecode.decode_tlv(apdu),
         {:ok, items} <- BerDecode.decode_all(body) do
      parsed =
        Enum.reduce(items, %{data_set_values: []}, fn %{tag: tag, value: val}, acc ->
          case tag do
            0 -> Map.put(acc, :go_cb_ref, val)
            1 -> Map.put(acc, :time_allowed_to_live, BerDecode.decode_unsigned(val))
            2 -> Map.put(acc, :data_set_ref, val)
            3 -> Map.put(acc, :go_id, val)
            4 -> Map.put(acc, :timestamp, Timestamp.from_binary(val))
            5 -> Map.put(acc, :st_num, BerDecode.decode_unsigned(val))
            6 -> Map.put(acc, :sq_num, BerDecode.decode_unsigned(val))
            7 -> Map.put(acc, :simulation, BerDecode.decode_boolean(val))
            8 -> Map.put(acc, :conf_rev, BerDecode.decode_unsigned(val))
            9 -> Map.put(acc, :nds_com, BerDecode.decode_boolean(val))
            11 -> Map.put(acc, :data_set_values, decode_all_data(val, []))
            _ -> acc
          end
        end)

      {:ok, parsed}
    end
  end

  defp decode_all_data(<<>>, acc), do: Enum.reverse(acc)

  defp decode_all_data(bin, acc),
    do:
      case(MmsValue.decode_ber(bin),
        do: (
          {:ok, v, r} -> decode_all_data(r, [v | acc])
          _ -> Enum.reverse(acc)
        )
      )
end
