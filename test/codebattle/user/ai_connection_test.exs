defmodule Codebattle.User.AIConnectionTest do
  use Codebattle.DataCase

  alias Codebattle.Repo
  alias Codebattle.User.AIConnection

  setup do
    {:ok, user: insert(:user)}
  end

  describe "create_active/2 and archiving" do
    test "creates an active connection and encrypts the key", %{user: user} do
      assert {:ok, conn} =
               AIConnection.create_active(user, %{
                 "provider" => "anthropic",
                 "model" => "claude-3-5-sonnet",
                 "api_key" => "sk-ant-secret"
               })

      assert conn.state == "active"
      assert conn.provider == "anthropic"
      assert conn.model == "claude-3-5-sonnet"
      assert conn.encrypted_api_key
      refute conn.encrypted_api_key == "sk-ant-secret"
      assert {:ok, "sk-ant-secret"} = AIConnection.api_key(conn)
    end

    test "reencrypt_active_keys/0 updates active keys encrypted with old secret", %{user: user} do
      {:ok, conn} =
        AIConnection.create_active(user, %{
          "provider" => "openai",
          "model" => "gpt-4o",
          "api_key" => "sk-key-to-rotate"
        })

      old_secret = "legacy-secret-key"
      old_key = :crypto.hash(:sha256, "codebattle-secret-key:" <> old_secret)
      iv = :crypto.strong_rand_bytes(12)

      {ciphertext, tag} =
        :crypto.crypto_one_time_aead(:aes_256_gcm, old_key, iv, "sk-key-to-rotate", "codebattle-secret-v1", true)

      old_encrypted = <<1, iv::binary-size(12), tag::binary-size(16), ciphertext::binary>>

      # Manually set encrypted_api_key to old_encrypted
      conn |> Ecto.Changeset.change(encrypted_api_key: old_encrypted) |> Repo.update!()

      Application.put_env(:codebattle, :crypto, previous_secrets: [old_secret])

      assert {:ok, 1} = AIConnection.reencrypt_active_keys()

      updated = AIConnection.get_active(user.id)
      refute updated.encrypted_api_key == old_encrypted
      assert {:ok, "sk-key-to-rotate"} = AIConnection.api_key(updated)
    end

    test "archives previous active connections and wipes keys when creating a new connection", %{user: user} do
      {:ok, first} =
        AIConnection.create_active(user, %{
          "provider" => "openai",
          "model" => "gpt-4o",
          "api_key" => "sk-key-1"
        })

      {:ok, second} =
        AIConnection.create_active(user, %{
          "provider" => "gemini",
          "model" => "gemini-2.0-flash",
          "api_key" => "sk-key-2"
        })

      assert second.state == "active"
      assert AIConnection.get_active(user.id).id == second.id

      first_archived = Repo.get!(AIConnection, first.id)
      assert first_archived.state == "archived"
      assert first_archived.encrypted_api_key == nil
      assert first_archived.archived_at
    end

    test "archive_active/1 archives active connections without deleting rows", %{user: user} do
      {:ok, conn} =
        AIConnection.create_active(user, %{
          "provider" => "deepseek",
          "model" => "deepseek-chat",
          "api_key" => "sk-ds-secret"
        })

      {:ok, count} = AIConnection.archive_active(user)
      assert count == 1
      assert AIConnection.get_active(user.id) == nil

      archived = Repo.get!(AIConnection, conn.id)
      assert archived.state == "archived"
      assert archived.encrypted_api_key == nil
      assert archived.archived_at
    end
  end

  describe "public_view/1" do
    test "safe presentation without secret fields", %{user: user} do
      {:ok, conn} =
        AIConnection.create_active(user, %{
          "provider" => "openai",
          "model" => "gpt-4o-mini",
          "api_key" => "sk-test"
        })

      view = AIConnection.public_view(conn)

      assert view == %{
               enabled: true,
               connected: true,
               provider: "openai",
               model: "gpt-4o-mini",
               api_url: nil
             }

      refute inspect(view) =~ "sk-test"
    end
  end
end
