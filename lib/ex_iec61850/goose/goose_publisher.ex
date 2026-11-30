defmodule ExIEC61850.Goose.GoosePublisher do
  @moduledoc "IEC 61850 GOOSE (Generic Object Oriented Substation Event) frame encoder and publisher."

  alias ExIEC61850.Hal.Ethernet
  alias ExIEC61850.IEC61850.Common.{PhyComAddress, Timestamp}
  alias ExIEC61850.Mms.Asn1.BerEncoder
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue
  alias ExIEC61850.Telemetry

  defstruct [
    :interface,
    :socket,
    :src_mac,
    :go_id,
    :go_cb_ref,
    :data_set_ref,
    :transport_fn,
    address: %PhyComAddress{},
    conf_rev: 1,
    time_allowed_to_live: 1000,
    st_num: 1,
    sq_num: 0,
    simulation: false,
    nds_com: false
  ]

  @type t :: %__MODULE__{}

  def create(%PhyComAddress{} = address \\ %PhyComAddress{}, interface \\ nil, opts \\ []) do
    {sock, mac} =
      if is_binary(interface) and Keyword.get(opts, :transport_fn) == nil do
        case {Ethernet.open_socket(interface), Ethernet.get_interface_mac(interface)} do
          {{:ok, s}, {:ok, m}} -> {s, m}
          _ -> {nil, <<0, 0, 0, 0, 0, 0>>}
        end
      else
        {nil, <<0, 0, 0, 0, 0, 0>>}
      end

    %__MODULE__{
      address: address,
      interface: interface,
      socket: sock,
      src_mac: mac,
      transport_fn: Keyword.get(opts, :transport_fn)
    }
  end

  def set_go_id(p, v), do: %{p | go_id: v}
  def set_go_cb_ref(p, v), do: %{p | go_cb_ref: v}
  def set_data_set_ref(p, v), do: %{p | data_set_ref: v}
  def set_conf_rev(p, v), do: %{p | conf_rev: v}
  def set_time_allowed_to_live(p, v), do: %{p | time_allowed_to_live: v}
  def set_simulation(p, v), do: %{p | simulation: v}
  def set_needs_commission(p, v), do: %{p | nds_com: v}
  def set_st_num(p, v), do: %{p | st_num: v}
  def set_sq_num(p, v), do: %{p | sq_num: v}
  def increase_st_num(p), do: %{p | st_num: p.st_num + 1, sq_num: 0}

  def publish(%__MODULE__{} = pub, vals) when is_list(vals) do
    apdu = encode_apdu(pub, vals)

    frame =
      <<pub.address.app_id::unsigned-big-16, byte_size(apdu) + 8::unsigned-big-16, 0::16, 0::16,
        apdu::binary>>

    Telemetry.execute([:ex_iec61850, :goose, :publish], %{bytes: byte_size(frame)}, %{
      go_cb_ref: pub.go_cb_ref,
      st_num: pub.st_num,
      sq_num: pub.sq_num
    })

    cond do
      is_function(pub.transport_fn, 1) ->
        pub.transport_fn.(frame)

      pub.socket != nil ->
        vlan =
          if pub.address.vlan_id > 0,
            do: [vlan_id: pub.address.vlan_id, vlan_priority: pub.address.vlan_priority],
            else: []

        _ =
          Ethernet.send_frame(
            pub.socket,
            Ethernet.encode_frame(
              pub.address.dst_address,
              pub.src_mac || <<0::48>>,
              Ethernet.ethertype_goose(),
              frame,
              vlan
            )
          )

      true ->
        :ok
    end

    {:ok, %{pub | sq_num: pub.sq_num + 1}, frame}
  end

  def encode_apdu(%__MODULE__{} = pub, vals) do
    all_data = IO.iodata_to_binary(Enum.map(vals, &MmsValue.encode_ber/1))

    fields = <<
      BerEncoder.encode_tlv(:context_specific, false, 0, pub.go_cb_ref || "")::binary,
      BerEncoder.encode_tlv(
        :context_specific,
        false,
        1,
        BerEncoder.encode_unsigned(pub.time_allowed_to_live)
      )::binary,
      BerEncoder.encode_tlv(:context_specific, false, 2, pub.data_set_ref || "")::binary,
      BerEncoder.encode_tlv(:context_specific, false, 3, pub.go_id || "")::binary,
      BerEncoder.encode_tlv(:context_specific, false, 4, Timestamp.to_binary(Timestamp.now()))::binary,
      BerEncoder.encode_tlv(:context_specific, false, 5, BerEncoder.encode_unsigned(pub.st_num))::binary,
      BerEncoder.encode_tlv(:context_specific, false, 6, BerEncoder.encode_unsigned(pub.sq_num))::binary,
      BerEncoder.encode_tlv(
        :context_specific,
        false,
        7,
        BerEncoder.encode_boolean(pub.simulation)
      )::binary,
      BerEncoder.encode_tlv(:context_specific, false, 8, BerEncoder.encode_unsigned(pub.conf_rev))::binary,
      BerEncoder.encode_tlv(:context_specific, false, 9, BerEncoder.encode_boolean(pub.nds_com))::binary,
      BerEncoder.encode_tlv(
        :context_specific,
        false,
        10,
        BerEncoder.encode_unsigned(length(vals))
      )::binary,
      BerEncoder.encode_tlv(:context_specific, true, 11, all_data)::binary
    >>

    BerEncoder.encode_tlv(:application, true, 1, fields)
  end
end
