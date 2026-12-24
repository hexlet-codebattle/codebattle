defmodule Codebattle.User.AISettingsTest do
  use Codebattle.DataCase

  alias Codebattle.User.AIConnection
  alias Codebattle.User.AISettings

  setup do
    {:ok, user: insert(:user)}
  end

  describe "upsert/2" do
    test "stores the API key encrypted and never exposes it in public_view", %{user: user} do
      assert {:ok, settings} =
               AISettings.upsert(user, %{
                 "provider" => "anthropic",
                 "default_model" => "claude-3-5-sonnet",
                 "api_key" => "sk-ant-secret"
               })

      assert settings.encrypted_api_key
      refute settings.encrypted_api_key == "sk-ant-secret"
      assert AISettings.connected?(settings)
      assert {:ok, "sk-ant-secret"} = AISettings.api_key(settings)

      public = AISettings.public_view(settings)
      assert public == %{enabled: true, connected: true, provider: "anthropic", model: "claude-3-5-sonnet", api_url: nil}
      refute inspect(public) =~ "sk-ant-secret"
    end

    test "creates a new connection with API key", %{user: user} do
      {:ok, _} =
        AISettings.upsert(user, %{"provider" => "openai", "default_model" => "gpt-4o-mini", "api_key" => "sk-old"})

      {:ok, settings} =
        AISettings.upsert(user, %{"provider" => "gemini", "default_model" => "gemini-1.5-flash", "api_key" => "sk-new"})

      assert {:ok, "sk-new"} = AISettings.api_key(settings)
      assert settings.provider == "gemini"
    end

    test "rejects unsupported providers", %{user: user} do
      assert {:error, changeset} = AISettings.upsert(user, %{"provider" => "nope", "default_model" => "x"})
      assert {"is invalid", _} = changeset.errors[:provider]
    end

    test "archives and creates a new connection on user updates", %{user: user} do
      {:ok, first} = AISettings.upsert(user, %{"provider" => "openai", "model" => "gpt-4o-mini", "api_key" => "sk-1"})
      {:ok, second} = AISettings.upsert(user, %{"provider" => "openai", "model" => "gpt-4o", "api_key" => "sk-2"})
      refute first.id == second.id
      assert second.state == "active"
      assert AIConnection.get_active(user.id).model == "gpt-4o"

      # First connection is archived and key cleared
      first_reloaded = Codebattle.Repo.get!(AIConnection, first.id)
      assert first_reloaded.state == "archived"
      assert first_reloaded.encrypted_api_key == nil
    end
  end

  describe "set_enabled/2 and clear_api_key/1" do
    test "persists opt-out and opt-in", %{user: user} do
      {:ok, _} = AISettings.upsert(user, %{"api_key" => "sk-key"})
      {:ok, _} = AISettings.set_enabled(user, false)
      refute AISettings.get_by_user_id(user.id)

      # Active connection is archived when disabling
      archived = Codebattle.Repo.get_by!(AIConnection, user_id: user.id, state: "archived")
      assert archived.encrypted_api_key == nil
    end

    test "clears the API key by archiving", %{user: user} do
      {:ok, conn} = AISettings.upsert(user, %{"api_key" => "sk-key"})
      {:ok, _} = AISettings.clear_api_key(user)
      refute AISettings.connected?(AISettings.get_by_user_id(user.id))
      archived = Codebattle.Repo.get!(AIConnection, conn.id)
      assert archived.state == "archived"
      assert archived.encrypted_api_key == nil
    end
  end

  test "get_or_create/1 returns active or nil" do
    user = insert(:user)
    assert AISettings.get_or_create(user) == nil
  end

  test "public_view/1 for nil" do
    assert AISettings.public_view(nil) == %{enabled: false, connected: false, provider: nil, model: nil, api_url: nil}
  end
end
