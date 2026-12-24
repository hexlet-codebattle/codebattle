defmodule Codebattle.AI.ConfigTest do
  use Codebattle.DataCase, async: false

  alias Codebattle.AI.Config
  alias Codebattle.Customization

  setup do
    Repo.delete_all(from(c in Customization, where: c.key == "ai_config"))
    Config.clear_cache()
    :ok
  end

  test "returns default configuration when db record does not exist" do
    config = Config.get_config()
    assert is_map(config)
    assert "openai" in Enum.map(config["providers"], & &1["id"])
    assert "anthropic" in Enum.map(config["providers"], & &1["id"])
  end

  test "returns customized configuration when present in db" do
    custom_config = %{
      "providers" => [
        %{
          "id" => "custom_llm",
          "name" => "My Custom LLM",
          "type" => "openai",
          "models" => ["model-v1"],
          "default_model" => "model-v1"
        }
      ]
    }

    Customization.upsert("ai_config", Jason.encode!(custom_config))
    Config.clear_cache()

    assert Config.provider_ids() == ["custom_llm"]
    details = Config.get_provider_details("custom_llm")
    assert details.name == "My Custom LLM"
    assert details.model == "model-v1"
  end

  test "validates providers and models correctly" do
    user = insert(:user)
    admin = insert(:admin)

    custom_config = %{
      "providers" => [
        %{
          "id" => "openai",
          "name" => "OpenAI",
          "models" => ["gpt-4o-mini"]
        }
      ]
    }

    Customization.upsert("ai_config", Jason.encode!(custom_config))
    Config.clear_cache()

    assert Config.valid_provider_and_model?("openai", "gpt-4o-mini", user)
    refute Config.valid_provider_and_model?("openai", "unknown-model-xyz", user)

    refute Config.valid_provider_and_model?("custom", "any-model", user)
    assert Config.valid_provider_and_model?("custom", "any-model", admin)
  end

  test "returns user-specific provider list with custom for admins" do
    user = insert(:user)
    admin = insert(:admin)

    user_providers = Config.get_providers_for_user(user)
    admin_providers = Config.get_providers_for_user(admin)

    refute Enum.any?(user_providers, &(&1.value == "custom"))
    assert Enum.any?(admin_providers, &(&1.value == "custom"))
  end
end
