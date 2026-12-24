defmodule Codebattle.AI.Config do
  @moduledoc """
  Manages AI providers and models dynamically stored in the database (`customizations` table key `"ai_config"`).

  Provides fast cached access and validation without hardcoded provider or model lists in the codebase.
  """

  alias Codebattle.Customization
  alias Codebattle.User

  @cache_table :ai_config_cache
  @cache_key :config

  @default_config %{
    "providers" => [
      %{
        "id" => "openai",
        "name" => "OpenAI",
        "type" => "openai",
        "api_url" => "https://api.openai.com/v1/chat/completions",
        "models" => ["gpt-4o-mini", "gpt-4o", "o3-mini"],
        "default_model" => "gpt-4o-mini"
      },
      %{
        "id" => "anthropic",
        "name" => "Anthropic Claude",
        "type" => "anthropic",
        "api_url" => "https://api.anthropic.com/v1/messages",
        "models" => ["claude-3-5-sonnet", "claude-3-5-haiku", "claude-3-7-sonnet"],
        "default_model" => "claude-3-5-sonnet"
      },
      %{
        "id" => "gemini",
        "name" => "Google Gemini",
        "type" => "gemini",
        "models" => ["gemini-2.0-flash", "gemini-1.5-flash", "gemini-1.5-pro"],
        "default_model" => "gemini-2.0-flash"
      },
      %{
        "id" => "openrouter",
        "name" => "OpenRouter",
        "type" => "openai",
        "api_url" => "https://openrouter.ai/api/v1/chat/completions",
        "models" => [
          "openai/gpt-4o-mini",
          "anthropic/claude-3.5-sonnet",
          "google/gemini-2.0-flash-001",
          "deepseek/deepseek-r1"
        ],
        "default_model" => "openai/gpt-4o-mini"
      },
      %{
        "id" => "deepseek",
        "name" => "DeepSeek",
        "type" => "openai",
        "api_url" => "https://api.deepseek.com/v1/chat/completions",
        "models" => ["deepseek-chat", "deepseek-reasoner"],
        "default_model" => "deepseek-chat"
      }
    ]
  }

  @doc "Returns default fallback configuration structure."
  def default_config, do: @default_config

  @doc "Fetches the active AI configuration (from cache or DB)."
  def get_config do
    ensure_cache_table()

    case :ets.lookup(@cache_table, @cache_key) do
      [{@cache_key, config}] ->
        config

      [] ->
        config = load_from_db()
        :ets.insert(@cache_table, {@cache_key, config})
        config
    end
  end

  @doc "Invalidates the in-memory configuration cache."
  def clear_cache do
    ensure_cache_table()
    :ets.delete(@cache_table, @cache_key)
    :ok
  end

  @doc "Persists a new configuration map or JSON string to DB and refreshes cache."
  def update_config(config_data) when is_map(config_data) do
    json_binary = Jason.encode!(config_data)

    case Customization.upsert("ai_config", json_binary) do
      {:ok, _} ->
        clear_cache()
        {:ok, get_config()}

      error ->
        error
    end
  end

  def update_config(json_binary) when is_binary(json_binary) do
    case Jason.decode(json_binary) do
      {:ok, config_map} when is_map(config_map) -> update_config(config_map)
      {:error, _} = error -> error
    end
  end

  @doc "Lists all supported provider IDs from current configuration."
  def provider_ids do
    get_config()
    |> Map.get("providers", [])
    |> Enum.map(& &1["id"])
  end

  @doc "Returns default model for a given provider ID."
  def default_model(provider_id) do
    case get_provider_details(provider_id) do
      %{model: model} when is_binary(model) and model != "" -> model
      _ -> ""
    end
  end

  @doc "Returns details (type, api_url, default_model, models) for a specific provider."
  def get_provider_details(provider_id) when is_binary(provider_id) do
    providers = Map.get(get_config(), "providers", [])

    case Enum.find(providers, &(&1["id"] == provider_id)) do
      nil ->
        if provider_id == "custom" do
          %{
            id: "custom",
            name: "Custom",
            type: "custom",
            api_url: nil,
            models: [],
            model: ""
          }
        end

      provider ->
        %{
          id: provider["id"],
          name: provider["name"],
          type: Map.get(provider, "type", provider["id"]),
          api_url: Map.get(provider, "api_url"),
          models: Map.get(provider, "models", []),
          model: Map.get(provider, "default_model", List.first(Map.get(provider, "models", [])) || "")
        }
    end
  end

  def get_provider_details(_), do: nil

  @doc "Returns structured providers and models list for public frontend use."
  def get_providers_for_user(user) do
    base_providers =
      get_config()
      |> Map.get("providers", [])
      |> Enum.map(fn p ->
        %{
          value: p["id"],
          label: p["name"],
          default_model: Map.get(p, "default_model", List.first(Map.get(p, "models", [])) || ""),
          models: Map.get(p, "models", [])
        }
      end)

    if User.admin_or_moderator?(user) do
      custom_provider = %{
        value: "custom",
        label: "Custom (Admin only)",
        default_model: "",
        models: []
      }

      base_providers ++ [custom_provider]
    else
      base_providers
    end
  end

  @doc "Validates whether the given provider and model pair is allowed for a user."
  def valid_provider_and_model?(provider, model, user) when is_binary(provider) and is_binary(model) do
    if provider == "custom" do
      User.admin_or_moderator?(user)
    else
      case get_provider_details(provider) do
        nil ->
          false

        %{models: models} ->
          model == "" or models == [] or model in models
      end
    end
  end

  def valid_provider_and_model?(_, _, _), do: false

  defp load_from_db do
    case Customization.get("ai_config") do
      nil ->
        @default_config

      raw_json when is_binary(raw_json) ->
        case Jason.decode(raw_json) do
          {:ok, parsed} when is_map(parsed) -> parsed
          _ -> @default_config
        end

      _ ->
        @default_config
    end
  rescue
    _ -> @default_config
  end

  defp ensure_cache_table do
    if :ets.whereis(@cache_table) == :undefined do
      try do
        :ets.new(@cache_table, [:set, :public, :named_table, read_concurrency: true])
      rescue
        ArgumentError -> :ok
      end
    end

    :ok
  end
end
