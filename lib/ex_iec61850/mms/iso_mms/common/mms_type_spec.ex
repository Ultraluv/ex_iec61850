defmodule ExIEC61850.Mms.IsoMms.Common.MmsTypeSpec do
  @moduledoc "MMS variable type specification representation and BER codec."

  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}

  defstruct [:type, :name, :size, :elements, :element_type_spec]
  @type t :: %__MODULE__{}

  def encode(%__MODULE__{type: :structure, elements: elems}) do
    comp_list =
      IO.iodata_to_binary(
        Enum.map(elems || [], fn el ->
          name_tlv =
            if el.name,
              do: BerEncoder.encode_tlv(:context_specific, false, 0, el.name),
              else: <<>>

          type_tlv = BerEncoder.encode_tlv(:context_specific, true, 1, encode(el))
          BerEncoder.encode_tlv(:universal, true, 16, <<name_tlv::binary, type_tlv::binary>>)
        end)
      )

    BerEncoder.encode_tlv(
      :context_specific,
      true,
      2,
      BerEncoder.encode_tlv(:context_specific, true, 1, comp_list)
    )
  end

  def encode(%__MODULE__{type: :boolean}),
    do: BerEncoder.encode_tlv(:context_specific, false, 3, <<>>)

  def encode(%__MODULE__{type: :bit_string, size: s}),
    do: BerEncoder.encode_tlv(:context_specific, false, 4, BerEncoder.encode_integer(s || 13))

  def encode(%__MODULE__{type: :integer, size: s}),
    do: BerEncoder.encode_tlv(:context_specific, false, 5, BerEncoder.encode_integer(s || 32))

  def encode(%__MODULE__{type: :unsigned, size: s}),
    do: BerEncoder.encode_tlv(:context_specific, false, 6, BerEncoder.encode_integer(s || 32))

  def encode(%__MODULE__{type: :float}) do
    fmt = BerEncoder.encode_tlv(:context_specific, false, 0, BerEncoder.encode_unsigned(32))
    exp = BerEncoder.encode_tlv(:context_specific, false, 1, BerEncoder.encode_unsigned(8))
    BerEncoder.encode_tlv(:context_specific, true, 7, <<fmt::binary, exp::binary>>)
  end

  def encode(%__MODULE__{type: :octet_string, size: s}),
    do: BerEncoder.encode_tlv(:context_specific, false, 9, BerEncoder.encode_integer(s || 64))

  def encode(%__MODULE__{type: :visible_string, size: s}),
    do: BerEncoder.encode_tlv(:context_specific, false, 10, BerEncoder.encode_integer(s || 255))

  def encode(%__MODULE__{type: :utc_time}),
    do: BerEncoder.encode_tlv(:context_specific, false, 17, <<>>)

  def encode(_),
    do: BerEncoder.encode_tlv(:context_specific, false, 10, BerEncoder.encode_integer(255))

  def decode(%{tag: 2, value: body}) do
    with {:ok, %{tag: 1, value: comps}, _} <- BerDecode.decode_tlv(body),
         {:ok, seqs} <- BerDecode.decode_all(comps) do
      elements =
        Enum.map(seqs, fn %{value: sbody} ->
          {:ok, fields} = BerDecode.decode_all(sbody)

          name =
            case Enum.find(fields, &(&1.tag == 0)) do
              %{value: v} -> v
              _ -> nil
            end

          sub =
            case Enum.find(fields, &(&1.tag == 1)) do
              %{value: v} ->
                {:ok, sub_tlv, _} = BerDecode.decode_tlv(v)
                decode(sub_tlv)

              _ ->
                %__MODULE__{type: :visible_string}
            end

          %{sub | name: name}
        end)

      %__MODULE__{type: :structure, elements: elements}
    else
      _ -> %__MODULE__{type: :structure, elements: []}
    end
  end

  def decode(%{tag: 3}), do: %__MODULE__{type: :boolean}

  def decode(%{tag: 4, value: v}),
    do: %__MODULE__{type: :bit_string, size: BerDecode.decode_integer(v)}

  def decode(%{tag: 5, value: v}),
    do: %__MODULE__{type: :integer, size: BerDecode.decode_integer(v)}

  def decode(%{tag: 6, value: v}),
    do: %__MODULE__{type: :unsigned, size: BerDecode.decode_integer(v)}

  def decode(%{tag: 7}), do: %__MODULE__{type: :float, size: 32}

  def decode(%{tag: 9, value: v}),
    do: %__MODULE__{type: :octet_string, size: BerDecode.decode_integer(v)}

  def decode(%{tag: 10, value: v}),
    do: %__MODULE__{type: :visible_string, size: BerDecode.decode_integer(v)}

  def decode(%{tag: 17}), do: %__MODULE__{type: :utc_time}
  def decode(_), do: %__MODULE__{type: :visible_string}
end
