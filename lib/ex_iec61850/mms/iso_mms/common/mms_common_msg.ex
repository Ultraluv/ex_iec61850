defmodule ExIEC61850.Mms.IsoMms.Common.MmsCommonMsg do
  @moduledoc "Shared MMS confirmed/unconfirmed PDU and AccessResult codecs."

  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue

  def encode_confirmed_request(invoke_id, svc_tag, svc_body, constructed? \\ true) do
    inv = BerEncoder.encode_tlv(:universal, false, 2, BerEncoder.encode_unsigned(invoke_id))
    svc = BerEncoder.encode_tlv(:context_specific, constructed?, svc_tag, svc_body)
    BerEncoder.encode_tlv(:context_specific, true, 0, <<inv::binary, svc::binary>>)
  end

  def encode_confirmed_response(invoke_id, svc_tag, svc_body, constructed? \\ true) do
    inv = BerEncoder.encode_tlv(:universal, false, 2, BerEncoder.encode_unsigned(invoke_id))
    svc = BerEncoder.encode_tlv(:context_specific, constructed?, svc_tag, svc_body)
    BerEncoder.encode_tlv(:context_specific, true, 1, <<inv::binary, svc::binary>>)
  end

  def encode_confirmed_error(invoke_id, error_code) do
    inv =
      BerEncoder.encode_tlv(:context_specific, false, 0, BerEncoder.encode_unsigned(invoke_id))

    err =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        2,
        BerEncoder.encode_tlv(:context_specific, false, 0, BerEncoder.encode_integer(error_code))
      )

    BerEncoder.encode_tlv(:context_specific, true, 2, <<inv::binary, err::binary>>)
  end

  def encode_object_name(nil, item), do: BerEncoder.encode_tlv(:context_specific, false, 0, item)

  def encode_object_name(dom, item) do
    d = BerEncoder.encode_tlv(:universal, false, 26, dom)
    i = BerEncoder.encode_tlv(:universal, false, 26, item)
    BerEncoder.encode_tlv(:context_specific, true, 1, <<d::binary, i::binary>>)
  end

  def decode_object_name(bin) do
    case BerDecode.decode_tlv(bin) do
      {:ok, %{tag: 0, value: item}, _} ->
        {nil, item}

      {:ok, %{tag: 1, value: seq}, _} ->
        case BerDecode.decode_all(seq) do
          {:ok, [%{value: dom}, %{value: item}]} -> {dom, item}
          _ -> {nil, ""}
        end

      _ ->
        {nil, ""}
    end
  end

  def encode_variable_list(vars) do
    IO.iodata_to_binary(
      Enum.map(vars, fn {dom, item} ->
        BerEncoder.encode_tlv(
          :universal,
          true,
          16,
          BerEncoder.encode_tlv(:context_specific, true, 0, encode_object_name(dom, item))
        )
      end)
    )
  end

  def decode_variable_list(bin) do
    case BerDecode.decode_all(bin) do
      {:ok, seqs} ->
        Enum.map(seqs, fn %{value: sbody} ->
          case BerDecode.decode_tlv(sbody) do
            {:ok, %{tag: 0, value: nbytes}, _} -> decode_object_name(nbytes)
            _ -> {nil, ""}
          end
        end)

      _ ->
        []
    end
  end

  def decode_access_results(bin), do: decode_access_results(bin, [])
  defp decode_access_results(<<>>, acc), do: Enum.reverse(acc)

  defp decode_access_results(bin, acc) do
    case BerDecode.decode_tlv(bin) do
      {:ok, %{class: :context_specific, tag: 0, value: err_bytes}, rest} ->
        decode_access_results(rest, [{:error, BerDecode.decode_integer(err_bytes)} | acc])

      {:ok, _tlv, _rest} ->
        case MmsValue.decode_ber(bin) do
          {:ok, v, rest} -> decode_access_results(rest, [{:ok, v} | acc])
          err -> Enum.reverse([err | acc])
        end

      _ ->
        Enum.reverse(acc)
    end
  end
end
