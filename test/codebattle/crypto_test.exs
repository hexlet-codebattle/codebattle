defmodule Codebattle.CryptoTest do
  use ExUnit.Case, async: true

  alias Codebattle.Crypto

  test "encrypts and decrypts a value" do
    encrypted = Crypto.encrypt("sk-secret-key")
    refute encrypted == "sk-secret-key"
    refute String.contains?(encrypted, "sk-secret-key")
    assert {:ok, "sk-secret-key"} = Crypto.decrypt(encrypted)
  end

  test "uses a fresh IV for each encryption" do
    assert Crypto.encrypt("same") != Crypto.encrypt("same")
  end

  test "fails on tampered ciphertext" do
    <<version, iv::binary-size(12), tag::binary-size(16), ciphertext::binary>> = Crypto.encrypt("secret")

    tampered =
      <<version, iv::binary, tag::binary, :binary.first(ciphertext) + 1,
        binary_part(ciphertext, 1, byte_size(ciphertext) - 1)::binary>>

    assert {:error, :decryption_failed} = Crypto.decrypt(tampered)
  end

  test "fails on garbage input" do
    assert {:error, :decryption_failed} = Crypto.decrypt("not-encrypted")
    assert {:error, :decryption_failed} = Crypto.decrypt(<<>>)
  end

  describe "key rotation" do
    test "decrypts ciphertext encrypted with previous secrets" do
      old_secret = "old-secret-key-12345"

      # Encrypt with old_secret using custom env
      Application.put_env(:codebattle, :crypto, previous_secrets: [old_secret])

      # Compute ciphertext using old key derivation manually to simulate past data
      iv = :crypto.strong_rand_bytes(12)
      old_key = :crypto.hash(:sha256, "codebattle-secret-key:" <> old_secret)

      {ciphertext, tag} =
        :crypto.crypto_one_time_aead(:aes_256_gcm, old_key, iv, "my-old-api-key", "codebattle-secret-v1", true)

      old_encrypted = <<1, iv::binary-size(12), tag::binary-size(16), ciphertext::binary>>

      # Current primary key will fail first, fallback will decrypt
      assert {:ok, "my-old-api-key"} = Crypto.decrypt(old_encrypted)

      # Re-encrypt updates payload to primary key
      assert {:ok, new_encrypted} = Crypto.reencrypt(old_encrypted)
      refute new_encrypted == old_encrypted
      assert {:ok, "my-old-api-key"} = Crypto.decrypt(new_encrypted)
    end
  end
end
