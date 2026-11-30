defmodule ExIEC61850.RSession.RSessionCrypto do
  @moduledoc "AES-GCM encryption and HMAC-SHA256 authentication for R-Session SPDUs using Erlang `:crypto`."

  def encrypt(:aes_128_gcm, k, plain) when is_binary(k) and byte_size(k) >= 16 do
    iv = :crypto.strong_rand_bytes(12)

    {ct, tag} =
      :crypto.crypto_one_time_aead(:aes_128_gcm, binary_part(k, 0, 16), iv, plain, <<>>, true)

    {<<ct::binary, tag::binary>>, iv}
  end

  def encrypt(:aes_256_gcm, k, plain) when is_binary(k) and byte_size(k) >= 32 do
    iv = :crypto.strong_rand_bytes(12)

    {ct, tag} =
      :crypto.crypto_one_time_aead(:aes_256_gcm, binary_part(k, 0, 32), iv, plain, <<>>, true)

    {<<ct::binary, tag::binary>>, iv}
  end

  def encrypt(_, _, plain), do: {plain, <<0::96>>}

  def decrypt(0, _, _, data), do: {:ok, data}

  def decrypt(1, k, iv, data) when is_binary(k) and byte_size(k) >= 16 do
    ct_len = byte_size(data) - 16
    <<ct::binary-size(^ct_len), tag::binary-size(16)>> = data

    case :crypto.crypto_one_time_aead(
           :aes_128_gcm,
           binary_part(k, 0, 16),
           iv,
           ct,
           <<>>,
           tag,
           false
         ) do
      :error -> {:error, :decrypt_failed}
      plain -> {:ok, plain}
    end
  end

  def decrypt(2, k, iv, data) when is_binary(k) and byte_size(k) >= 32 do
    ct_len = byte_size(data) - 16
    <<ct::binary-size(^ct_len), tag::binary-size(16)>> = data

    case :crypto.crypto_one_time_aead(
           :aes_256_gcm,
           binary_part(k, 0, 32),
           iv,
           ct,
           <<>>,
           tag,
           false
         ) do
      :error -> {:error, :decrypt_failed}
      plain -> {:ok, plain}
    end
  end

  def decrypt(_, _, _, _), do: {:error, :invalid_key}

  def sign(:hmac_sha256_80, k, data) when is_binary(k),
    do: :crypto.mac(:hmac, :sha256, k, data) |> binary_part(0, 10)

  def sign(:hmac_sha256_128, k, data) when is_binary(k),
    do: :crypto.mac(:hmac, :sha256, k, data) |> binary_part(0, 16)

  def sign(:hmac_sha256_256, k, data) when is_binary(k), do: :crypto.mac(:hmac, :sha256, k, data)
  def sign(_, _, _), do: <<>>
end
