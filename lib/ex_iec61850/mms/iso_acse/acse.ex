defmodule ExIEC61850.Mms.IsoAcse.Acse do
  @moduledoc "ISO 8650 ACSE (Association Control Service Element) AARQ, AARE, RLRQ, and RLRE codec."

  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}

  @acse_app_context_name [1, 0, 9506, 2, 3]
  @mms_direct_ref_oid [1, 0, 9506, 2, 1]

  def encode_aarq(mms_init_req, opts \\ []) when is_binary(mms_init_req) do
    app_ctx =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        1,
        BerEncoder.encode_tlv(:universal, false, 6, BerEncoder.encode_oid(@acse_app_context_name))
      )

    auth_tlvs =
      case Keyword.get(opts, :password) do
        nil ->
          <<>>

        pwd when is_binary(pwd) ->
          mech =
            BerEncoder.encode_tlv(
              :context_specific,
              false,
              11,
              BerEncoder.encode_oid([2, 2, 3, 1])
            )

          val =
            BerEncoder.encode_tlv(
              :context_specific,
              true,
              12,
              BerEncoder.encode_tlv(:context_specific, false, 0, pwd)
            )

          <<mech::binary, val::binary>>
      end

    BerEncoder.encode_tlv(
      :application,
      true,
      0,
      <<app_ctx::binary, auth_tlvs::binary, encode_assoc_data(mms_init_req)::binary>>
    )
  end

  def encode_aare(mms_init_resp, result \\ 0) when is_binary(mms_init_resp) do
    app_ctx =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        1,
        BerEncoder.encode_tlv(:universal, false, 6, BerEncoder.encode_oid(@acse_app_context_name))
      )

    res_tlv =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        2,
        BerEncoder.encode_tlv(:universal, false, 2, BerEncoder.encode_integer(result))
      )

    diag =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        3,
        BerEncoder.encode_tlv(
          :context_specific,
          true,
          1,
          BerEncoder.encode_tlv(:universal, false, 2, BerEncoder.encode_integer(0))
        )
      )

    BerEncoder.encode_tlv(
      :application,
      true,
      1,
      <<app_ctx::binary, res_tlv::binary, diag::binary, encode_assoc_data(mms_init_resp)::binary>>
    )
  end

  def encode_rlrq, do: BerEncoder.encode_tlv(:application, true, 2, <<>>)
  def encode_rlre, do: BerEncoder.encode_tlv(:application, true, 3, <<>>)

  def decode(data) when is_binary(data) do
    with {:ok, %{class: :application, tag: tag, value: body}, _} <- BerDecode.decode_tlv(data) do
      case tag do
        0 ->
          {:ok, %{type: :aarq, password: extract_password(body), mms_payload: extract_mms(body)}}

        1 ->
          {:ok, %{type: :aare, result: extract_result(body), mms_payload: extract_mms(body)}}

        2 ->
          {:ok, %{type: :rlrq}}

        3 ->
          {:ok, %{type: :rlre}}

        4 ->
          {:ok, %{type: :abrt}}

        _ ->
          {:error, {:unknown_acse_tag, tag}}
      end
    end
  end

  defp encode_assoc_data(mms_payload) do
    direct =
      BerEncoder.encode_tlv(:universal, false, 6, BerEncoder.encode_oid(@mms_direct_ref_oid))

    indirect = BerEncoder.encode_tlv(:universal, false, 2, BerEncoder.encode_integer(3))
    enc = BerEncoder.encode_tlv(:context_specific, true, 0, mms_payload)

    ext =
      BerEncoder.encode_tlv(
        :universal,
        true,
        8,
        <<direct::binary, indirect::binary, enc::binary>>
      )

    BerEncoder.encode_tlv(:context_specific, true, 30, ext)
  end

  defp extract_result(body) do
    with {:ok, items} <- BerDecode.decode_all(body),
         %{value: res_tlv} <- Enum.find(items, &(&1.class == :context_specific and &1.tag == 2)),
         {:ok, %{value: int_bytes}, _} <- BerDecode.decode_tlv(res_tlv) do
      BerDecode.decode_integer(int_bytes)
    else
      _ -> 0
    end
  end

  defp extract_password(body) do
    with {:ok, items} <- BerDecode.decode_all(body),
         %{value: auth} <- Enum.find(items, &(&1.class == :context_specific and &1.tag == 12)),
         {:ok, %{value: pwd}, _} <- BerDecode.decode_tlv(auth) do
      pwd
    else
      _ -> nil
    end
  end

  defp extract_mms(body) do
    with {:ok, items} <- BerDecode.decode_all(body),
         %{value: ext_bytes} <-
           Enum.find(items, &(&1.class == :context_specific and &1.tag == 30)),
         {:ok, %{value: inner}, _} <- BerDecode.decode_tlv(ext_bytes),
         {:ok, ext_items} <- BerDecode.decode_all(inner),
         %{value: mms} <- Enum.find(ext_items, &(&1.class == :context_specific and &1.tag == 0)) do
      mms
    else
      _ -> <<>>
    end
  end
end
