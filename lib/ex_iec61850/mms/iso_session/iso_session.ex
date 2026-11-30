defmodule ExIEC61850.Mms.IsoSession do
  @moduledoc "ISO 8327 Session layer Connect, Accept, and Data SPDU codec."

  @spdu_cn 13
  @spdu_ac 14
  @spdu_fn 9
  @spdu_dn 10
  @spdu_ab 25
  @spdu_dt 1
  @spdu_gt 1

  def encode_connect(user_data, opts \\ []) when is_binary(user_data) do
    calling_ssel = Keyword.get(opts, :calling_ssel, <<0x00, 0x01>>)
    called_ssel = Keyword.get(opts, :called_ssel, <<0x00, 0x01>>)
    conn_accept = <<5, 6, 19, 1, 0, 22, 1, 2>>
    reqs = <<20, 2, 0x00, 0x02>>

    ssels =
      <<51, byte_size(calling_ssel), calling_ssel::binary, 52, byte_size(called_ssel),
        called_ssel::binary>>

    body = <<conn_accept::binary, reqs::binary, ssels::binary, encode_pi(193, user_data)::binary>>
    <<@spdu_cn, encode_len(byte_size(body))::binary, body::binary>>
  end

  def encode_accept(user_data, opts \\ []) when is_binary(user_data) do
    calling_ssel = Keyword.get(opts, :calling_ssel, <<0x00, 0x01>>)
    called_ssel = Keyword.get(opts, :called_ssel, <<0x00, 0x01>>)
    conn_accept = <<5, 6, 19, 1, 0, 22, 1, 2>>
    reqs = <<20, 2, 0x00, 0x02>>

    ssels =
      <<51, byte_size(calling_ssel), calling_ssel::binary, 52, byte_size(called_ssel),
        called_ssel::binary>>

    body = <<conn_accept::binary, reqs::binary, ssels::binary, encode_pi(193, user_data)::binary>>
    <<@spdu_ac, encode_len(byte_size(body))::binary, body::binary>>
  end

  def encode_data(user_data) when is_binary(user_data),
    do: <<@spdu_gt, 0, @spdu_dt, 0, user_data::binary>>

  def encode_finish, do: <<@spdu_fn, 0>>
  def encode_disconnect, do: <<@spdu_dn, 0>>
  def encode_abort, do: <<@spdu_ab, 0>>

  def decode(<<@spdu_gt, 0, @spdu_dt, 0, payload::binary>>),
    do: {:ok, %{type: :data, user_data: payload}}

  def decode(<<@spdu_cn, rest::binary>>) do
    with {:ok, len, body} <- decode_len(rest),
         <<spdu_body::binary-size(^len), _::binary>> <- body,
         {:ok, ud} <- extract_user_data(spdu_body) do
      {:ok, %{type: :connect, user_data: ud}}
    else
      _ -> {:error, :invalid_session_connect}
    end
  end

  def decode(<<@spdu_ac, rest::binary>>) do
    with {:ok, len, body} <- decode_len(rest),
         <<spdu_body::binary-size(^len), _::binary>> <- body,
         {:ok, ud} <- extract_user_data(spdu_body) do
      {:ok, %{type: :accept, user_data: ud}}
    else
      _ -> {:error, :invalid_session_accept}
    end
  end

  def decode(<<@spdu_fn, _::binary>>), do: {:ok, %{type: :finish, user_data: <<>>}}
  def decode(<<@spdu_dn, _::binary>>), do: {:ok, %{type: :disconnect, user_data: <<>>}}
  def decode(<<@spdu_ab, _::binary>>), do: {:ok, %{type: :abort, user_data: <<>>}}
  def decode(_), do: {:error, :invalid_spdu}

  defp encode_len(len) when len < 255, do: <<len>>
  defp encode_len(len), do: <<255, len::unsigned-big-16>>

  defp decode_len(<<255, len::unsigned-big-16, rest::binary>>), do: {:ok, len, rest}
  defp decode_len(<<len, rest::binary>>), do: {:ok, len, rest}
  defp decode_len(_), do: {:error, :invalid_spdu_len}

  defp encode_pi(pi, data) when byte_size(data) < 255, do: <<pi, byte_size(data), data::binary>>
  defp encode_pi(pi, data), do: <<pi, 255, byte_size(data)::unsigned-big-16, data::binary>>

  defp extract_user_data(<<>>), do: {:ok, <<>>}

  defp extract_user_data(<<pi, rest::binary>>) do
    case decode_len(rest) do
      {:ok, len, rest2} when byte_size(rest2) >= len ->
        <<val::binary-size(^len), tail::binary>> = rest2
        if pi in [193, 194], do: {:ok, val}, else: extract_user_data(tail)

      _ ->
        {:error, :invalid_session_pi}
    end
  end
end
