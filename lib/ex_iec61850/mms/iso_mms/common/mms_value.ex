defmodule ExIEC61850.Mms.IsoMms.Common.MmsValue do
  @moduledoc "MMS data value representation and ASN.1 BER codec."

  alias ExIEC61850.IEC61850.Common.Timestamp
  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}

  @type mms_type ::
          :array
          | :structure
          | :boolean
          | :bit_string
          | :integer
          | :unsigned
          | :float
          | :octet_string
          | :visible_string
          | :generalized_time
          | :binary_time
          | :bcd
          | :obj_id
          | :string
          | :utc_time
          | :data_access_error

  defstruct [:type, :value, :bit_size, :float_size]
  @type t :: %__MODULE__{}

  def new_boolean(val) when is_boolean(val), do: %__MODULE__{type: :boolean, value: val}
  def new_integer(val) when is_integer(val), do: %__MODULE__{type: :integer, value: val}

  def new_unsigned(val) when is_integer(val) and val >= 0,
    do: %__MODULE__{type: :unsigned, value: val}

  def new_float(val) when is_number(val),
    do: %__MODULE__{type: :float, value: val / 1, float_size: 32}

  def new_double(val) when is_number(val),
    do: %__MODULE__{type: :float, value: val / 1, float_size: 64}

  def new_bit_string(bit_size, val \\ 0)

  def new_bit_string(bit_size, val) when is_integer(val),
    do: %__MODULE__{type: :bit_string, value: val, bit_size: bit_size}

  def new_bit_string(bit_size, bin) when is_binary(bin) do
    %__MODULE__{
      type: :bit_string,
      value: if(bin == <<>>, do: 0, else: :binary.decode_unsigned(bin, :big)),
      bit_size: bit_size
    }
  end

  def new_octet_string(val) when is_binary(val), do: %__MODULE__{type: :octet_string, value: val}

  def new_visible_string(val) when is_binary(val),
    do: %__MODULE__{type: :visible_string, value: val}

  def new_mms_string(val) when is_binary(val), do: %__MODULE__{type: :string, value: val}

  def new_utc_time(%Timestamp{} = ts), do: %__MODULE__{type: :utc_time, value: ts}

  def new_utc_time(ms) when is_integer(ms),
    do: %__MODULE__{type: :utc_time, value: Timestamp.from_ms(ms)}

  def new_utc_time(bin) when is_binary(bin) and byte_size(bin) == 8,
    do: %__MODULE__{type: :utc_time, value: Timestamp.from_binary(bin)}

  def new_binary_time(ms) when is_integer(ms), do: %__MODULE__{type: :binary_time, value: ms}
  def new_array(elements) when is_list(elements), do: %__MODULE__{type: :array, value: elements}

  def new_structure(elements) when is_list(elements),
    do: %__MODULE__{type: :structure, value: elements}

  def new_data_access_error(err), do: %__MODULE__{type: :data_access_error, value: err}

  def get_type(%__MODULE__{type: t}), do: t
  def get_array_size(%__MODULE__{type: t, value: l}) when t in [:array, :structure], do: length(l)

  def get_element(%__MODULE__{type: t, value: l}, idx) when t in [:array, :structure],
    do: Enum.at(l, idx)

  def set_element(%__MODULE__{type: t, value: l} = v, idx, %__MODULE__{} = el)
      when t in [:array, :structure] do
    %{v | value: List.replace_at(l, idx, el)}
  end

  def to_boolean(%__MODULE__{type: :boolean, value: v}), do: v
  def to_integer(%__MODULE__{type: t, value: v}) when t in [:integer, :unsigned], do: v
  def to_float(%__MODULE__{type: :float, value: v}), do: v
  def to_string(%__MODULE__{type: t, value: v}) when t in [:visible_string, :string], do: v
  def to_bit_string_integer(%__MODULE__{type: :bit_string, value: v}), do: v

  def get_utc_time_in_ms(%__MODULE__{type: :utc_time, value: %Timestamp{} = ts}),
    do: Timestamp.to_ms(ts)

  def equals(%__MODULE__{} = a, %__MODULE__{} = b), do: a == b

  def encode_ber(%__MODULE__{type: :array, value: items}),
    do:
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        1,
        IO.iodata_to_binary(Enum.map(items, &encode_ber/1))
      )

  def encode_ber(%__MODULE__{type: :structure, value: items}),
    do:
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        2,
        IO.iodata_to_binary(Enum.map(items, &encode_ber/1))
      )

  def encode_ber(%__MODULE__{type: :boolean, value: val}),
    do: BerEncoder.encode_tlv(:context_specific, false, 3, BerEncoder.encode_boolean(val))

  def encode_ber(%__MODULE__{type: :bit_string, value: val, bit_size: bit_size}) do
    bits = bit_size || 0
    byte_len = div(bits + 7, 8)
    unused = rem(8 - rem(bits, 8), 8)

    raw =
      if byte_len == 0,
        do: <<>>,
        else: <<Bitwise.bsl(val, unused)::unsigned-big-size(byte_len * 8)>>

    BerEncoder.encode_tlv(:context_specific, false, 4, <<unused, raw::binary>>)
  end

  def encode_ber(%__MODULE__{type: :integer, value: val}),
    do: BerEncoder.encode_tlv(:context_specific, false, 5, BerEncoder.encode_integer(val))

  def encode_ber(%__MODULE__{type: :unsigned, value: val}),
    do: BerEncoder.encode_tlv(:context_specific, false, 6, BerEncoder.encode_unsigned(val))

  def encode_ber(%__MODULE__{type: :float, value: val, float_size: 64}),
    do: BerEncoder.encode_tlv(:context_specific, false, 7, <<11, val::float-big-64>>)

  def encode_ber(%__MODULE__{type: :float, value: val}),
    do: BerEncoder.encode_tlv(:context_specific, false, 7, <<8, val::float-big-32>>)

  def encode_ber(%__MODULE__{type: :octet_string, value: val}),
    do: BerEncoder.encode_tlv(:context_specific, false, 9, val)

  def encode_ber(%__MODULE__{type: :visible_string, value: val}),
    do: BerEncoder.encode_tlv(:context_specific, false, 10, val)

  def encode_ber(%__MODULE__{type: :binary_time, value: ms}),
    do:
      BerEncoder.encode_tlv(
        :context_specific,
        false,
        12,
        <<rem(ms, 86_400_000)::unsigned-big-32, div(ms, 86_400_000)::unsigned-big-16>>
      )

  def encode_ber(%__MODULE__{type: :string, value: val}),
    do: BerEncoder.encode_tlv(:context_specific, false, 16, val)

  def encode_ber(%__MODULE__{type: :utc_time, value: %Timestamp{} = ts}),
    do: BerEncoder.encode_tlv(:context_specific, false, 17, Timestamp.to_binary(ts))

  def decode_ber(bin) when is_binary(bin) do
    with {:ok, %{class: :context_specific, tag: tag, value: val}, rest} <-
           BerDecode.decode_tlv(bin),
         {:ok, mms_val} <- decode_data_tag(tag, val) do
      {:ok, mms_val, rest}
    end
  end

  defp decode_data_tag(1, bin),
    do: with({:ok, items} <- decode_ber_list(bin), do: {:ok, new_array(items)})

  defp decode_data_tag(2, bin),
    do: with({:ok, items} <- decode_ber_list(bin), do: {:ok, new_structure(items)})

  defp decode_data_tag(3, bin), do: {:ok, new_boolean(BerDecode.decode_boolean(bin))}

  defp decode_data_tag(4, <<unused, raw::binary>>) do
    bit_size = max(byte_size(raw) * 8 - unused, 0)
    val = if raw == <<>>, do: 0, else: Bitwise.bsr(:binary.decode_unsigned(raw, :big), unused)
    {:ok, new_bit_string(bit_size, val)}
  end

  defp decode_data_tag(5, bin), do: {:ok, new_integer(BerDecode.decode_integer(bin))}
  defp decode_data_tag(6, bin), do: {:ok, new_unsigned(BerDecode.decode_unsigned(bin))}
  defp decode_data_tag(7, <<8, f::float-big-32>>), do: {:ok, new_float(f)}
  defp decode_data_tag(7, <<11, f::float-big-64>>), do: {:ok, new_double(f)}
  defp decode_data_tag(9, bin), do: {:ok, new_octet_string(bin)}
  defp decode_data_tag(10, bin), do: {:ok, new_visible_string(bin)}

  defp decode_data_tag(12, <<ms_day::unsigned-big-32, days::unsigned-big-16>>),
    do: {:ok, new_binary_time(days * 86_400_000 + ms_day)}

  defp decode_data_tag(16, bin), do: {:ok, new_mms_string(bin)}
  defp decode_data_tag(17, bin) when byte_size(bin) == 8, do: {:ok, new_utc_time(bin)}
  defp decode_data_tag(tag, _), do: {:error, {:unsupported_mms_data_tag, tag}}

  defp decode_ber_list(bin), do: decode_ber_list(bin, [])
  defp decode_ber_list(<<>>, acc), do: {:ok, Enum.reverse(acc)}

  defp decode_ber_list(bin, acc) do
    case decode_ber(bin) do
      {:ok, val, rest} -> decode_ber_list(rest, [val | acc])
      err -> err
    end
  end
end
