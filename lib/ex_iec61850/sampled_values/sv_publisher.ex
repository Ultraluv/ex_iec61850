defmodule ExIEC61850.SampledValues.SvPublisher do
  @moduledoc "IEC 61850-9-2 Sampled Values (SV) APDU encoder and publisher."

  alias ExIEC61850.Hal.Ethernet
  alias ExIEC61850.IEC61850.Common.PhyComAddress
  alias ExIEC61850.Mms.Asn1.BerEncoder
  alias ExIEC61850.Telemetry

  defmodule ASDU do
    defstruct [
      :sv_id,
      :dat_set,
      conf_rev: 1,
      smp_cnt: 0,
      smp_synch: 0,
      smp_mod: 0,
      smp_rate: 80,
      ref_frame: 0,
      data_buffer: <<>>
    ]

    def set_smp_cnt(a, c), do: %{a | smp_cnt: c}
    def increase_smp_cnt(a), do: %{a | smp_cnt: rem(a.smp_cnt + 1, 65536)}

    def add_int32(%__MODULE__{data_buffer: b} = a, v),
      do: %{a | data_buffer: <<b::binary, v::signed-big-32>>}

    def add_uint32(%__MODULE__{data_buffer: b} = a, v),
      do: %{a | data_buffer: <<b::binary, v::unsigned-big-32>>}

    def add_float(%__MODULE__{data_buffer: b} = a, v),
      do: %{a | data_buffer: <<b::binary, v::float-big-32>>}
  end

  defstruct [
    :interface,
    :socket,
    :src_mac,
    :transport_fn,
    address: %PhyComAddress{app_id: 0x4000},
    asdus: []
  ]

  @type t :: %__MODULE__{}

  def create(
        %PhyComAddress{} = address \\ %PhyComAddress{app_id: 0x4000},
        interface \\ nil,
        opts \\ []
      ) do
    {sock, mac} =
      if is_binary(interface) and Keyword.get(opts, :transport_fn) == nil do
        case {Ethernet.open_socket(interface), Ethernet.get_interface_mac(interface)} do
          {{:ok, s}, {:ok, m}} -> {s, m}
          _ -> {nil, <<0::48>>}
        end
      else
        {nil, <<0::48>>}
      end

    %__MODULE__{
      address: address,
      interface: interface,
      socket: sock,
      src_mac: mac,
      transport_fn: Keyword.get(opts, :transport_fn)
    }
  end

  def add_asdu(%__MODULE__{} = pub, sv_id, dat_set \\ nil, conf_rev \\ 1) do
    a = %ASDU{sv_id: sv_id, dat_set: dat_set, conf_rev: conf_rev}
    {%{pub | asdus: pub.asdus ++ [a]}, a}
  end

  def publish(%__MODULE__{} = pub) do
    apdu = encode_apdu(pub)

    frame =
      <<pub.address.app_id::unsigned-big-16, byte_size(apdu) + 8::unsigned-big-16, 0::16, 0::16,
        apdu::binary>>

    Telemetry.execute([:ex_iec61850, :sv, :publish], %{bytes: byte_size(frame)}, %{
      asdu_count: length(pub.asdus)
    })

    cond do
      is_function(pub.transport_fn, 1) ->
        pub.transport_fn.(frame)

      pub.socket != nil ->
        _ =
          Ethernet.send_frame(
            pub.socket,
            Ethernet.encode_frame(
              pub.address.dst_address,
              pub.src_mac || <<0::48>>,
              Ethernet.ethertype_sv(),
              frame
            )
          )

      true ->
        :ok
    end

    {:ok, frame}
  end

  def encode_apdu(%__MODULE__{asdus: asdus}) do
    no =
      BerEncoder.encode_tlv(
        :context_specific,
        false,
        0,
        BerEncoder.encode_unsigned(length(asdus))
      )

    seq =
      IO.iodata_to_binary(
        Enum.map(asdus, fn a ->
          body = <<
            BerEncoder.encode_tlv(:context_specific, false, 0, a.sv_id || "")::binary,
            BerEncoder.encode_tlv(:context_specific, false, 2, <<a.smp_cnt::unsigned-big-16>>)::binary,
            BerEncoder.encode_tlv(:context_specific, false, 3, <<a.conf_rev::unsigned-big-32>>)::binary,
            BerEncoder.encode_tlv(:context_specific, false, 5, <<a.smp_synch::unsigned-8>>)::binary,
            BerEncoder.encode_tlv(:context_specific, false, 7, a.data_buffer)::binary
          >>

          BerEncoder.encode_tlv(:universal, true, 16, body)
        end)
      )

    BerEncoder.encode_tlv(
      :application,
      true,
      0,
      <<no::binary, BerEncoder.encode_tlv(:context_specific, true, 2, seq)::binary>>
    )
  end
end
