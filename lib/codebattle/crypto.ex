defmodule Codebattle.Crypto do
  @moduledoc """
  Symmetric encryption for secrets stored in the database (e.g. BYOK LLM API keys).

  Uses AES-256-GCM with keys derived from configured secrets.
  Supports key rotation via `:encryption_secret` / `:secret_key_base` and `:previous_secrets`.

  The output is `<<version, iv::12-bytes, tag::16-bytes, ciphertext::binary>>`.
  """

  @aad "codebattle-secret-v1"
  @version 1

  @spec encrypt(binary()) :: binary()
  def encrypt(plaintext) when is_binary(plaintext) do
    iv = :crypto.strong_rand_bytes(12)
    {ciphertext, tag} = :crypto.crypto_one_time_aead(:aes_256_gcm, primary_key(), iv, plaintext, @aad, true)
    <<@version, iv::binary-size(12), tag::binary-size(16), ciphertext::binary>>
  end

  @spec decrypt(binary()) :: {:ok, binary()} | {:error, :decryption_failed}
  def decrypt(<<@version, iv::binary-size(12), tag::binary-size(16), ciphertext::binary>>) do
    Enum.find_value(all_keys(), {:error, :decryption_failed}, fn key ->
      case :crypto.crypto_one_time_aead(:aes_256_gcm, key, iv, ciphertext, @aad, tag, false) do
        :error -> nil
        plaintext when is_binary(plaintext) -> {:ok, plaintext}
      end
    end)
  end

  def decrypt(_other), do: {:error, :decryption_failed}

  @doc """
  Re-encrypts a ciphertext with the current primary key if it was encrypted with an older key.
  Returns `{:ok, new_ciphertext}` if updated/already current, or `{:error, :decryption_failed}` if decryption fails.
  """
  @spec reencrypt(binary()) :: {:ok, binary()} | {:error, :decryption_failed}
  def reencrypt(ciphertext) when is_binary(ciphertext) do
    case decrypt(ciphertext) do
      {:ok, plaintext} -> {:ok, encrypt(plaintext)}
      {:error, reason} -> {:error, reason}
    end
  end

  defp all_keys do
    Enum.uniq([primary_key() | previous_keys()])
  end

  defp primary_key do
    derive_key(primary_secret())
  end

  defp previous_keys do
    :codebattle
    |> Application.get_env(:crypto, [])
    |> Keyword.get(:previous_secrets, [])
    |> Enum.map(&derive_key/1)
  end

  defp derive_key(secret) when is_binary(secret) do
    :crypto.hash(:sha256, "codebattle-secret-key:" <> secret)
  end

  defp primary_secret do
    Application.get_env(:codebattle, :encryption_secret) ||
      secret_key_base()
  end

  defp secret_key_base do
    endpoint_config = Application.get_env(:codebattle, CodebattleWeb.Endpoint, [])

    endpoint_config[:secret_key_base] ||
      Application.get_env(:codebattle, :secret_key_base) ||
      raise "secret_key_base is not configured"
  end
end
