defmodule ExIEC61850.Mms.IsoPresentation do
  @moduledoc "ISO 8823 Presentation layer CP, CPA, and User-Data PPDU codec."

  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}

  @acse_oid [2, 2, 1, 0, 1]
  @mms_oid [1, 0, 9506, 2, 1]
  @ber_transfer_syntax [2, 1, 1]

  def encode_connect(acse_apdu, opts \\ []) when is_binary(acse_apdu) do
    calling_psel = Keyword.get(opts, :calling_psel, <<0x00, 0x00, 0x00, 0x01>>)
    called_psel = Keyword.get(opts, :called_psel, <<0x00, 0x00, 0x00, 0x01>>)

    mode =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        0,
        BerEncoder.encode_tlv(:context_specific, false, 0, <<1>>)
      )

    ctx_list =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        4,
        <<encode_ctx(1, @acse_oid)::binary, encode_ctx(3, @mms_oid)::binary>>
      )

    ud = encode_user_data(1, acse_apdu)

    normal =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        2,
        <<BerEncoder.encode_tlv(:context_specific, false, 1, calling_psel)::binary,
          BerEncoder.encode_tlv(:context_specific, false, 2, called_psel)::binary,
          ctx_list::binary, ud::binary>>
      )

    BerEncoder.encode_tlv(:universal, true, 17, <<mode::binary, normal::binary>>)
  end

  def encode_accept(acse_apdu) when is_binary(acse_apdu) do
    mode =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        0,
        BerEncoder.encode_tlv(:context_specific, false, 0, <<1>>)
      )

    resp_psel = BerEncoder.encode_tlv(:context_specific, false, 3, <<0x00, 0x00, 0x00, 0x01>>)

    accept_item =
      BerEncoder.encode_tlv(
        :universal,
        true,
        16,
        <<BerEncoder.encode_tlv(:context_specific, false, 0, <<0>>)::binary,
          BerEncoder.encode_tlv(
            :context_specific,
            false,
            1,
            BerEncoder.encode_oid(@ber_transfer_syntax)
          )::binary>>
      )

    res_list =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        5,
        <<accept_item::binary, accept_item::binary>>
      )

    ud = encode_user_data(1, acse_apdu)

    normal =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        2,
        <<resp_psel::binary, res_list::binary, ud::binary>>
      )

    BerEncoder.encode_tlv(:universal, true, 17, <<mode::binary, normal::binary>>)
  end

  def encode_user_data(pci \\ 3, payload) when is_binary(payload) do
    pci_tlv = BerEncoder.encode_tlv(:universal, false, 2, BerEncoder.encode_integer(pci))
    single_asn1 = BerEncoder.encode_tlv(:context_specific, true, 0, payload)

    pdv_list =
      BerEncoder.encode_tlv(:universal, true, 16, <<pci_tlv::binary, single_asn1::binary>>)

    BerEncoder.encode_tlv(:application, true, 1, pdv_list)
  end

  def decode_user_data(data) when is_binary(data) do
    with {:ok, outer, _} <- BerDecode.decode_tlv(data), do: extract_pdv(outer)
  end

  defp extract_pdv(%{class: :application, tag: 1, value: pdv_bytes}) do
    with {:ok, %{tag: 16, value: seq_bytes}, _} <- BerDecode.decode_tlv(pdv_bytes),
         {:ok, items} <- BerDecode.decode_all(seq_bytes) do
      pci =
        case Enum.find(items, &(&1.class == :universal and &1.tag == 2)) do
          %{value: v} -> BerDecode.decode_integer(v)
          _ -> 3
        end

      payload =
        case Enum.find(items, &(&1.class == :context_specific and &1.tag == 0)) do
          %{value: v} -> v
          _ -> <<>>
        end

      {:ok, %{pci: pci, payload: payload}}
    end
  end

  defp extract_pdv(%{value: inner}) do
    with {:ok, items} <- BerDecode.decode_all(inner), do: find_app1(items)
  end

  defp find_app1([]), do: {:error, :no_presentation_user_data}
  defp find_app1([%{class: :application, tag: 1} = tlv | _]), do: extract_pdv(tlv)

  defp find_app1([%{constructed?: true, value: v} | rest]) do
    with {:ok, sub} <- BerDecode.decode_all(v),
         {:ok, res} <- find_app1(sub) do
      {:ok, res}
    else
      _ -> find_app1(rest)
    end
  end

  defp find_app1([_ | rest]), do: find_app1(rest)

  defp encode_ctx(id, abs_oid) do
    id_tlv = BerEncoder.encode_tlv(:universal, false, 2, BerEncoder.encode_integer(id))
    abs_tlv = BerEncoder.encode_tlv(:universal, false, 6, BerEncoder.encode_oid(abs_oid))

    ts_seq =
      BerEncoder.encode_tlv(
        :universal,
        true,
        16,
        BerEncoder.encode_tlv(:universal, false, 6, BerEncoder.encode_oid(@ber_transfer_syntax))
      )

    BerEncoder.encode_tlv(
      :universal,
      true,
      16,
      <<id_tlv::binary, abs_tlv::binary, ts_seq::binary>>
    )
  end
end
