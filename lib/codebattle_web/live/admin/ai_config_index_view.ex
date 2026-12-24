defmodule CodebattleWeb.Live.Admin.AIConfig.IndexView do
  @moduledoc "Admin page for managing AI providers and models configuration."
  use CodebattleWeb, :live_view

  alias Codebattle.AI.Config

  @default_template %{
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

  @impl true
  def mount(_params, _session, socket) do
    config = Config.get_config()

    {:ok,
     socket
     |> assign(page_title: "AI Configuration · Admin")
     |> assign(tab: :visual)
     |> assign(config: config)
     |> assign(json_text: Jason.encode!(config, pretty: true))
     |> assign(json_error: nil)
     |> assign(editing_provider_index: nil)
     |> assign(provider_form: nil)}
  end

  @impl true
  def handle_event("switch_tab", %{"tab" => "json"}, socket) do
    json_text = Jason.encode!(socket.assigns.config, pretty: true)
    {:noreply, assign(socket, tab: :json, json_text: json_text, json_error: nil)}
  end

  def handle_event("switch_tab", %{"tab" => "visual"}, socket) do
    {:noreply, assign(socket, tab: :visual)}
  end

  def handle_event("clear_cache", _params, socket) do
    Config.clear_cache()
    {:noreply, put_flash(socket, :info, "AI config cache cleared from ETS memory")}
  end

  def handle_event("load_template", _params, socket) do
    case Config.update_config(@default_template) do
      {:ok, new_config} ->
        {:noreply,
         socket
         |> assign(config: new_config)
         |> assign(json_text: Jason.encode!(new_config, pretty: true))
         |> assign(json_error: nil)
         |> put_flash(:info, "Loaded standard AI config template")}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, "Failed to load template: #{inspect(reason)}")}
    end
  end

  def handle_event("save_json", %{"json_text" => text}, socket) do
    case Jason.decode(text) do
      {:ok, %{"providers" => _} = parsed} ->
        case Config.update_config(parsed) do
          {:ok, new_config} ->
            {:noreply,
             socket
             |> assign(config: new_config)
             |> assign(json_text: Jason.encode!(new_config, pretty: true))
             |> assign(json_error: nil)
             |> put_flash(:info, "AI Configuration updated successfully")}

          {:error, reason} ->
            {:noreply,
             socket
             |> assign(json_error: "Save failed: #{inspect(reason)}")
             |> put_flash(:error, "Could not save AI config")}
        end

      {:ok, _other_map} ->
        err_msg = "JSON must be an object containing a 'providers' list"

        {:noreply,
         socket
         |> assign(json_error: err_msg)
         |> put_flash(:error, err_msg)}

      {:error, %Jason.DecodeError{} = err} ->
        err_msg = "Invalid JSON syntax: #{Exception.message(err)}"

        {:noreply,
         socket
         |> assign(json_error: err_msg)
         |> put_flash(:error, err_msg)}
    end
  end

  def handle_event("format_json", %{"json_text" => text}, socket) do
    case Jason.decode(text) do
      {:ok, parsed} ->
        {:noreply, assign(socket, json_text: Jason.encode!(parsed, pretty: true), json_error: nil)}

      {:error, %Jason.DecodeError{} = err} ->
        {:noreply, assign(socket, json_error: "Invalid JSON: #{Exception.message(err)}")}
    end
  end

  def handle_event("new_provider", _params, socket) do
    form = %{
      "id" => "",
      "name" => "",
      "type" => "openai",
      "api_url" => "",
      "default_model" => "",
      "models_text" => ""
    }

    {:noreply, assign(socket, editing_provider_index: :new, provider_form: form)}
  end

  def handle_event("edit_provider", %{"index" => idx_str}, socket) do
    idx = String.to_integer(idx_str)
    providers = Map.get(socket.assigns.config, "providers", [])

    case Enum.at(providers, idx) do
      nil ->
        {:noreply, put_flash(socket, :error, "Provider not found")}

      provider ->
        models = Map.get(provider, "models", [])

        form = %{
          "id" => Map.get(provider, "id", ""),
          "name" => Map.get(provider, "name", ""),
          "type" => Map.get(provider, "type", "openai"),
          "api_url" => Map.get(provider, "api_url", "") || "",
          "default_model" => Map.get(provider, "default_model", ""),
          "models_text" => Enum.join(models, ", ")
        }

        {:noreply, assign(socket, editing_provider_index: idx, provider_form: form)}
    end
  end

  def handle_event("cancel_provider_form", _params, socket) do
    {:noreply, assign(socket, editing_provider_index: nil, provider_form: nil)}
  end

  def handle_event("save_provider", %{"provider" => params}, socket) do
    case build_provider_map(params) do
      {:ok, provider_map} ->
        providers = Map.get(socket.assigns.config, "providers", [])

        updated_providers =
          case socket.assigns.editing_provider_index do
            :new ->
              providers ++ [provider_map]

            idx when is_integer(idx) ->
              List.replace_at(providers, idx, provider_map)
          end

        new_config = Map.put(socket.assigns.config, "providers", updated_providers)

        case Config.update_config(new_config) do
          {:ok, persisted_config} ->
            {:noreply,
             socket
             |> assign(config: persisted_config)
             |> assign(json_text: Jason.encode!(persisted_config, pretty: true))
             |> assign(editing_provider_index: nil)
             |> assign(provider_form: nil)
             |> put_flash(:info, "Provider '#{provider_map["name"]}' saved successfully")}

          {:error, reason} ->
            {:noreply, put_flash(socket, :error, "Failed to save provider: #{inspect(reason)}")}
        end

      {:error, message} ->
        {:noreply, put_flash(socket, :error, message)}
    end
  end

  defp build_provider_map(params) do
    id = String.trim(params["id"] || "")
    name = String.trim(params["name"] || "")

    cond do
      id == "" -> {:error, "Provider ID is required"}
      name == "" -> {:error, "Provider Name is required"}
      true -> {:ok, construct_provider_map(params, id, name)}
    end
  end

  defp construct_provider_map(params, id, name) do
    type = String.trim(params["type"] || "openai")
    api_url = String.trim(params["api_url"] || "")
    default_model = String.trim(params["default_model"] || "")

    models =
      (params["models_text"] || "")
      |> String.split([",", "\n"], trim: true)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))

    put_optional(
      %{
        "id" => id,
        "name" => name,
        "type" => type,
        "models" => models,
        "default_model" => if(default_model == "", do: List.first(models) || "", else: default_model)
      },
      "api_url",
      api_url
    )
  end

  def handle_event("delete_provider", %{"index" => idx_str}, socket) do
    idx = String.to_integer(idx_str)
    providers = Map.get(socket.assigns.config, "providers", [])

    case Enum.at(providers, idx) do
      nil ->
        {:noreply, put_flash(socket, :error, "Provider not found")}

      provider ->
        updated_providers = List.delete_at(providers, idx)
        new_config = Map.put(socket.assigns.config, "providers", updated_providers)

        case Config.update_config(new_config) do
          {:ok, persisted_config} ->
            {:noreply,
             socket
             |> assign(config: persisted_config)
             |> assign(json_text: Jason.encode!(persisted_config, pretty: true))
             |> put_flash(:info, "Provider '#{provider["name"] || provider["id"]}' deleted")}

          {:error, reason} ->
            {:noreply, put_flash(socket, :error, "Failed to delete provider: #{inspect(reason)}")}
        end
    end
  end

  defp put_optional(map, _key, ""), do: Map.delete(map, "api_url")
  defp put_optional(map, key, val), do: Map.put(map, key, val)

  @impl true
  def render(assigns) do
    ~H"""
    <div class="admin-overview">
      <header class="admin-overview-header">
        <div>
          <h1>AI Configuration</h1>
          <p class="admin-muted" style="margin: 0.25rem 0 0 0; font-size: 0.875rem;">
            Manage AI Assistant providers, API endpoints, and model lists stored in
            <code style="color: var(--admin-accent);">customizations</code> table.
          </p>
        </div>

        <div style="display: flex; gap: 0.5rem; align-items: center;">
          <button type="button" class="admin-action-secondary" phx-click="clear_cache">
            Clear ETS Cache
          </button>
          <button
            type="button"
            class="admin-action-secondary"
            phx-click="load_template"
            data-confirm="Replace current configuration with default template (OpenAI, Anthropic, Gemini, OpenRouter, DeepSeek)?"
          >
            Load Standard Template
          </button>
        </div>
      </header>

      <.flashes flash={@flash} />

      <div style="display: flex; gap: 0.5rem; border-bottom: 1px solid var(--admin-border); padding-bottom: 0.5rem;">
        <button
          type="button"
          class={["admin-action-secondary", @tab == :visual && "admin-action-primary"]}
          phx-click="switch_tab"
          phx-value-tab="visual"
        >
          Visual Provider Editor
        </button>
        <button
          type="button"
          class={["admin-action-secondary", @tab == :json && "admin-action-primary"]}
          phx-click="switch_tab"
          phx-value-tab="json"
        >
          Raw JSON Config
        </button>
      </div>

      <%= if @tab == :visual do %>
        <section class="admin-card" style="padding: 1.25rem;">
          <div class="admin-card-header" style="margin-bottom: 1rem;">
            <h2>Configured Providers ({length(Map.get(@config, "providers", []))})</h2>
            <button
              :if={is_nil(@editing_provider_index)}
              type="button"
              class="admin-action-primary"
              phx-click="new_provider"
            >
              <span>+</span> Add Provider
            </button>
          </div>

          <%= if @provider_form do %>
            <div style="background: var(--admin-canvas); border: 1px solid var(--admin-border); border-radius: 8px; padding: 1.25rem; margin-bottom: 1.5rem;">
              <h3 style="margin-top: 0; margin-bottom: 1rem; color: var(--admin-accent); font-size: 1.1rem;">
                {if @editing_provider_index == :new, do: "Add New Provider", else: "Edit Provider"}
              </h3>

              <.form :let={f} for={%{}} as={:provider} phx-submit="save_provider">
                <div style="display: grid; grid-template-columns: repeat(auto-fit, minmax(220px, 1fr)); gap: 1rem; margin-bottom: 1rem;">
                  <div>
                    <label style="display: block; font-size: 0.8rem; color: var(--admin-muted); margin-bottom: 0.25rem;">
                      Provider ID <span style="color: red;">*</span>
                    </label>
                    {text_input(f, :id,
                      value: @provider_form["id"],
                      placeholder: "e.g. openai",
                      required: true,
                      style:
                        "width: 100%; padding: 0.5rem; background: var(--admin-surface); border: 1px solid var(--admin-border); border-radius: 6px; color: var(--admin-text);"
                    )}
                  </div>

                  <div>
                    <label style="display: block; font-size: 0.8rem; color: var(--admin-muted); margin-bottom: 0.25rem;">
                      Display Name <span style="color: red;">*</span>
                    </label>
                    {text_input(f, :name,
                      value: @provider_form["name"],
                      placeholder: "e.g. OpenAI",
                      required: true,
                      style:
                        "width: 100%; padding: 0.5rem; background: var(--admin-surface); border: 1px solid var(--admin-border); border-radius: 6px; color: var(--admin-text);"
                    )}
                  </div>

                  <div>
                    <label style="display: block; font-size: 0.8rem; color: var(--admin-muted); margin-bottom: 0.25rem;">
                      Provider Type
                    </label>
                    {select(
                      f,
                      :type,
                      [OpenAI: "openai", Anthropic: "anthropic", Gemini: "gemini", Custom: "custom"],
                      value: @provider_form["type"],
                      style:
                        "width: 100%; padding: 0.5rem; background: var(--admin-surface); border: 1px solid var(--admin-border); border-radius: 6px; color: var(--admin-text);"
                    )}
                  </div>
                </div>

                <div style="margin-bottom: 1rem;">
                  <label style="display: block; font-size: 0.8rem; color: var(--admin-muted); margin-bottom: 0.25rem;">
                    API Endpoint URL (optional override)
                  </label>
                  {text_input(f, :api_url,
                    value: @provider_form["api_url"],
                    placeholder: "https://api.openai.com/v1/chat/completions",
                    style:
                      "width: 100%; padding: 0.5rem; background: var(--admin-surface); border: 1px solid var(--admin-border); border-radius: 6px; color: var(--admin-text);"
                  )}
                </div>

                <div style="display: grid; grid-template-columns: repeat(auto-fit, minmax(240px, 1fr)); gap: 1rem; margin-bottom: 1.25rem;">
                  <div>
                    <label style="display: block; font-size: 0.8rem; color: var(--admin-muted); margin-bottom: 0.25rem;">
                      Default Model
                    </label>
                    {text_input(f, :default_model,
                      value: @provider_form["default_model"],
                      placeholder: "e.g. gpt-4o-mini",
                      style:
                        "width: 100%; padding: 0.5rem; background: var(--admin-surface); border: 1px solid var(--admin-border); border-radius: 6px; color: var(--admin-text);"
                    )}
                  </div>

                  <div>
                    <label style="display: block; font-size: 0.8rem; color: var(--admin-muted); margin-bottom: 0.25rem;">
                      Supported Models (comma-separated)
                    </label>
                    {text_input(f, :models_text,
                      value: @provider_form["models_text"],
                      placeholder: "gpt-4o-mini, gpt-4o, o3-mini",
                      style:
                        "width: 100%; padding: 0.5rem; background: var(--admin-surface); border: 1px solid var(--admin-border); border-radius: 6px; color: var(--admin-text);"
                    )}
                  </div>
                </div>

                <div style="display: flex; gap: 0.5rem; justify-content: flex-end;">
                  <button
                    type="button"
                    class="admin-action-secondary"
                    phx-click="cancel_provider_form"
                  >
                    Cancel
                  </button>
                  <button type="submit" class="admin-action-primary">
                    Save Provider
                  </button>
                </div>
              </.form>
            </div>
          <% end %>

          <%= if Enum.empty?(Map.get(@config, "providers", [])) do %>
            <div style="text-align: center; padding: 2.5rem; color: var(--admin-muted);">
              <p style="margin-bottom: 1rem;">No AI providers configured yet.</p>
              <button type="button" class="admin-action-primary" phx-click="load_template">
                Load Standard Template
              </button>
            </div>
          <% else %>
            <div style="display: grid; gap: 1rem; grid-template-columns: repeat(auto-fill, minmax(320px, 1fr));">
              <%= for {provider, idx} <- Enum.with_index(Map.get(@config, "providers", [])) do %>
                <div style="background: var(--admin-canvas); border: 1px solid var(--admin-border); border-radius: 8px; padding: 1rem; display: flex; flex-direction: column; justify-content: space-between;">
                  <div>
                    <div style="display: flex; justify-content: space-between; align-items: flex-start; margin-bottom: 0.5rem;">
                      <div>
                        <h3 style="margin: 0; color: var(--admin-text); font-size: 1.1rem; font-weight: 600;">
                          {provider["name"] || provider["id"]}
                        </h3>
                        <span style="display: inline-block; font-size: 0.75rem; background: var(--admin-surface); border: 1px solid var(--admin-border); padding: 0.1rem 0.4rem; border-radius: 4px; color: var(--admin-muted); margin-top: 0.25rem;">
                          ID: <code style="color: var(--admin-accent);">{provider["id"]}</code>
                          · Type: {provider["type"] || "openai"}
                        </span>
                      </div>
                    </div>

                    <%= if provider["api_url"] do %>
                      <div style="margin-bottom: 0.5rem; font-size: 0.8rem; color: var(--admin-muted); word-break: break-all;">
                        <strong>Endpoint:</strong> {provider["api_url"]}
                      </div>
                    <% end %>

                    <div style="margin-bottom: 0.5rem; font-size: 0.8rem;">
                      <strong style="color: var(--admin-muted);">Default model:</strong>
                      <span style="background: var(--admin-accent-bg); color: var(--admin-accent); padding: 0.15rem 0.4rem; border-radius: 4px; font-weight: 600;">
                        {provider["default_model"] || "—"}
                      </span>
                    </div>

                    <div style="margin-bottom: 0.75rem;">
                      <strong style="display: block; font-size: 0.75rem; color: var(--admin-muted); margin-bottom: 0.25rem;">
                        Available Models:
                      </strong>
                      <div style="display: flex; flex-wrap: wrap; gap: 0.35rem;">
                        <%= for model <- Map.get(provider, "models", []) do %>
                          <span style="font-size: 0.75rem; background: var(--admin-surface); border: 1px solid var(--admin-border); padding: 0.1rem 0.35rem; border-radius: 4px; color: var(--admin-text);">
                            {model}
                          </span>
                        <% end %>
                      </div>
                    </div>
                  </div>

                  <div style="display: flex; gap: 0.5rem; justify-content: flex-end; padding-top: 0.75rem; border-top: 1px solid var(--admin-border);">
                    <button
                      type="button"
                      class="admin-action-secondary"
                      style="padding: 0.25rem 0.6rem; font-size: 0.75rem;"
                      phx-click="edit_provider"
                      phx-value-index={idx}
                    >
                      Edit
                    </button>
                    <button
                      type="button"
                      class="admin-action-secondary"
                      style="padding: 0.25rem 0.6rem; font-size: 0.75rem; color: #ff6b6b; border-color: #5a2727;"
                      phx-click="delete_provider"
                      phx-value-index={idx}
                      data-confirm="Are you sure you want to delete this provider?"
                    >
                      Delete
                    </button>
                  </div>
                </div>
              <% end %>
            </div>
          <% end %>
        </section>
      <% else %>
        <section class="admin-card" style="padding: 1.25rem;">
          <div class="admin-card-header" style="margin-bottom: 1rem;">
            <h2>JSON Configuration Editor</h2>
            <div style="display: flex; gap: 0.5rem;">
              <button type="button" class="admin-action-secondary" phx-click="format_json">
                Format JSON
              </button>
            </div>
          </div>

          <p style="font-size: 0.85rem; color: var(--admin-muted); margin-bottom: 1rem;">
            Directly edit the JSON representation stored in the
            <code style="color: var(--admin-accent);">customizations</code> table.
          </p>

          <%= if @json_error do %>
            <div style="background: #3b1619; border: 1px solid #7c2d33; color: #f87171; padding: 0.75rem 1rem; border-radius: 6px; margin-bottom: 1rem; font-size: 0.875rem;">
              {@json_error}
            </div>
          <% end %>

          <.form :let={_f} for={%{}} phx-submit="save_json">
            <textarea
              name="json_text"
              rows="18"
              style="width: 100%; font-family: var(--admin-mono); font-size: 0.85rem; padding: 1rem; background: var(--admin-canvas); border: 1px solid var(--admin-border); border-radius: 8px; color: var(--admin-text); line-height: 1.4; resize: vertical;"
            >{@json_text}</textarea>

            <div style="display: flex; justify-content: flex-end; gap: 0.5rem; margin-top: 1rem;">
              <button type="submit" class="admin-action-primary">
                Save JSON Configuration
              </button>
            </div>
          </.form>
        </section>
      <% end %>
    </div>
    """
  end

  def flashes(assigns) do
    ~H"""
    <div
      :if={msg = Phoenix.Flash.get(@flash, :info)}
      class="vibe-flash"
      style="background: var(--admin-accent-bg); border: 1px solid #315746; color: var(--admin-accent); padding: 0.75rem 1rem; border-radius: 6px; margin-bottom: 1rem;"
      role="status"
    >
      {msg}
    </div>
    <div
      :if={msg = Phoenix.Flash.get(@flash, :error)}
      class="vibe-flash vibe-flash-error"
      style="background: #3b1619; border: 1px solid #7c2d33; color: #f87171; padding: 0.75rem 1rem; border-radius: 6px; margin-bottom: 1rem;"
      role="alert"
    >
      {msg}
    </div>
    """
  end
end
