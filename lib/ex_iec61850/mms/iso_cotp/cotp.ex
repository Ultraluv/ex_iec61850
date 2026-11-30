defmodule ExIEC61850.Mms.IsoCotp.Cotp do
  @moduledoc "ISO 8073 COTP (Connection-Oriented Transport Protocol) CR, CC, and DT codec."

  @tpdu_cr 0xE0
  @tpdu_cc 0xD0
  @tpdu_dr 0x80
  @tpdu_dt 0xF0
  @tpdu_er 0x70

  def encode_cr(opts \\ []) do
    src_ref = Keyword.get(opts, :src_ref, 1)
    tpdu_size = Keyword.get(opts, :tpdu_size_code, 0x0A)
    src_tsel = Keyword.get(opts, :src_tsel, <<0x00, 0x01>>)
    dst_tsel = Keyword.get(opts, :dst_tsel, <<0x00, 0x01>>)

    params =
      <<0xC0, 1, tpdu_size, 0xC1, byte_size(src_tsel), src_tsel::binary, 0xC2,
        byte_size(dst_tsel), dst_tsel::binary>>

    <<6 + byte_size(params), @tpdu_cr, 0x00, 0x00, src_ref::unsigned-big-16, 0x00,
      params::binary>>
  end

  def encode_cc(opts \\ []) do
    dst_ref = Keyword.get(opts, :dst_ref, 1)
    src_ref = Keyword.get(opts, :src_ref, 1)
    tpdu_size = Keyword.get(opts, :tpdu_size_code, 0x0A)
    src_tsel = Keyword.get(opts, :src_tsel, <<0x00, 0x01>>)
    dst_tsel = Keyword.get(opts, :dst_tsel, <<0x00, 0x01>>)

    params =
      <<0xC0, 1, tpdu_size, 0xC1, byte_size(src_tsel), src_tsel::binary, 0xC2,
        byte_size(dst_tsel), dst_tsel::binary>>

    <<6 + byte_size(params), @tpdu_cc, dst_ref::unsigned-big-16, src_ref::unsigned-big-16, 0x00,
      params::binary>>
  end

  def encode_dt(payload, eot? \\ true) when is_binary(payload) do
    <<2, @tpdu_dt, if(eot?, do: 0x80, else: 0x00), payload::binary>>
  end

  def decode(<<li, code, rest::binary>>) when byte_size(rest) >= li - 1 do
    case Bitwise.band(code, 0xF0) do
      @tpdu_cr ->
        <<_dst::16, src_ref::unsigned-big-16, _class::8, _::binary>> = rest
        {:ok, %{type: :cr, src_ref: src_ref}}

      @tpdu_cc ->
        <<dst_ref::unsigned-big-16, src_ref::unsigned-big-16, _class::8, _::binary>> = rest
        {:ok, %{type: :cc, dst_ref: dst_ref, src_ref: src_ref}}

      @tpdu_dt ->
        <<nr, payload::binary>> = rest
        {:ok, %{type: :dt, eot?: Bitwise.band(nr, 0x80) != 0, payload: payload}}

      @tpdu_dr ->
        {:ok, %{type: :dr}}

      @tpdu_er ->
        {:ok, %{type: :er}}

      _ ->
        {:error, {:unknown_cotp_tpdu, code}}
    end
  end

  def decode(_), do: {:error, :invalid_cotp_tpdu}
end
