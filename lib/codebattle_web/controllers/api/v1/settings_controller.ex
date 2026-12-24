defmodule CodebattleWeb.Api.V1.SettingsController do
  use CodebattleWeb, :controller

  alias Codebattle.AI.Proxy
  alias Codebattle.Mcp.Oauth
  alias Codebattle.Repo
  alias Codebattle.User
  alias Codebattle.User.AISettings
  alias Codebattle.UserApiToken
  alias Codebattle.UserSession
  alias CodebattleWeb.EmailChangeRateLimit
  alias CodebattleWeb.UserAuth

  plug(CodebattleWeb.Plugs.ApiRequireAuth)

  @password_attempt_limit 5
  @password_attempt_ttl to_timeout(minute: 5)

  def show(conn, _params) do
    current_user = conn.assigns.current_user

    json(conn, %{
      name: current_user.name,
      email: current_user.email,
      has_firebase_auth: present?(current_user.firebase_uid),
      clan: current_user.clan,
      locale: current_user.locale,
      has_password: User.has_password?(current_user),
      can_unlink_social: User.can_unlink_social?(current_user),
      discord_id: current_user.discord_id,
      discord_name: current_user.discord_name,
      github_id: current_user.github_id,
      github_name: current_user.github_name,
      sound_settings: current_user.sound_settings,
      lang: current_user.lang,
      style_lang: current_user.style_lang,
      db_type: current_user.db_type
    })
  end

  def update(conn, user_params) do
    current_user = conn.assigns.current_user

    current_user
    |> User.settings_changeset(user_params)
    |> Repo.update()
    |> case do
      {:ok, user} ->
        json(conn, %{
          name: user.name,
          clan: user.clan,
          locale: user.locale,
          has_password: User.has_password?(user),
          can_unlink_social: User.can_unlink_social?(user),
          sound_settings: user.sound_settings,
          lang: user.lang,
          style_lang: user.style_lang,
          db_type: user.db_type
        })

      {:error, %Ecto.Changeset{} = changeset} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{errors: translate_errors(changeset)})
    end
  end

  def update_password(conn, params) do
    current_user = conn.assigns.current_user
    current_session = conn.assigns.current_user_session

    if password_rate_limited?(current_user.id) do
      conn
      |> put_status(:too_many_requests)
      |> json(%{errors: %{current_password: ["too many attempts, try again later"]}})
    else
      case User.update_password(
             current_user,
             current_session,
             params,
             UserAuth.session_metadata(conn)
           ) do
        {:ok, _user, session_data} ->
          Cachex.del(:password_attempts_cache, current_user.id)

          conn
          |> UserAuth.put_session_token(session_data.token)
          |> json(%{status: "ok", has_password: true})

        {:error, %Ecto.Changeset{} = changeset} ->
          register_password_failure(current_user.id)

          conn
          |> put_status(:unprocessable_entity)
          |> json(%{errors: translate_errors(changeset)})

        {:error, _reason} ->
          conn
          |> put_status(:unprocessable_entity)
          |> json(%{errors: %{current_password: ["session could not be renewed"]}})
      end
    end
  end

  def update_email(conn, params) do
    current_user = conn.assigns.current_user
    attempt_key = {:email_change, current_user.id}

    if password_rate_limited?(attempt_key) do
      conn
      |> put_status(:too_many_requests)
      |> json(%{errors: %{current_password: ["too many attempts, try again later"]}})
    else
      current_user
      |> User.firebase_email_changeset(params)
      |> request_email_change(conn, current_user, attempt_key)
    end
  end

  # Email sign-in lives in Firebase: it's deleted first (which needs the current
  # password), so the email doesn't outlive the archived account there.
  def archive_account(conn, params) do
    current_user = conn.assigns.current_user
    attempt_key = {:archive_account, current_user.id}

    if password_rate_limited?(attempt_key) do
      conn
      |> put_status(:too_many_requests)
      |> json(%{errors: %{current_password: ["too many attempts, try again later"]}})
    else
      with :ok <- delete_firebase_account(current_user, params["current_password"], attempt_key),
           {:ok, _user} <- User.archive(current_user) do
        conn
        |> clear_session()
        |> configure_session(drop: true)
        |> json(%{status: "archived"})
      else
        {:error, %{} = errors} ->
          conn
          |> put_status(:unprocessable_entity)
          |> json(%{errors: errors})

        {:error, _reason} ->
          conn
          |> put_status(:unprocessable_entity)
          |> json(%{error: "account could not be archived"})
      end
    end
  end

  defp delete_firebase_account(user, password, attempt_key) do
    case Codebattle.Auth.User.delete_firebase_account(user, password) do
      {:error, %{current_password: _}} = error ->
        register_password_failure(attempt_key)
        error

      result ->
        result
    end
  end

  defp request_email_change(%Ecto.Changeset{valid?: false} = changeset, conn, _user, _attempt_key) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{errors: translate_errors(changeset)})
  end

  defp request_email_change(changeset, conn, user, attempt_key) do
    user_attrs = %{
      email: Ecto.Changeset.get_field(changeset, :email),
      current_password: Ecto.Changeset.get_field(changeset, :current_password)
    }

    case EmailChangeRateLimit.consume(conn, user.id) do
      :ok ->
        user
        |> Codebattle.Auth.User.request_firebase_email_change(user_attrs)
        |> present_email_change_result(conn, attempt_key)

      {:error, :rate_limited} ->
        conn
        |> put_status(:too_many_requests)
        |> json(%{errors: %{base: ["Too many attempts. Please try again later."]}})
    end
  end

  defp present_email_change_result(:ok, conn, attempt_key) do
    Cachex.del(:password_attempts_cache, attempt_key)
    json(conn, %{status: "verification_sent"})
  end

  defp present_email_change_result({:error, errors}, conn, attempt_key) do
    if Map.has_key?(errors, :current_password) do
      register_password_failure(attempt_key)
    end

    conn
    |> put_status(:unprocessable_entity)
    |> json(%{errors: errors})
  end

  def sessions(conn, _params) do
    current_session_id = conn.assigns.current_user_session.id

    sessions =
      conn.assigns.current_user.id
      |> UserSession.list_active()
      |> Enum.map(&present_session(&1, current_session_id))

    json(conn, %{sessions: sessions})
  end

  def delete_user_session(conn, %{"id" => session_id}) do
    current_session = conn.assigns.current_user_session

    case UserSession.revoke_for_user(conn.assigns.current_user.id, session_id) do
      {:ok, revoked_session} ->
        current = revoked_session.id == current_session.id

        conn =
          if current do
            conn
            |> clear_session()
            |> configure_session(drop: true)
          else
            conn
          end

        json(conn, %{status: "ok", current: current})

      {:error, :not_found} ->
        conn
        |> put_status(:not_found)
        |> json(%{error: "session not found"})

      {:error, _changeset} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: "session could not be revoked"})
    end
  end

  def api_tokens(conn, _params) do
    tokens = Enum.map(UserApiToken.list_active(conn.assigns.current_user.id), &present_api_token/1)
    json(conn, %{api_tokens: tokens, scopes: available_scopes(conn.assigns.current_user)})
  end

  def create_api_token(conn, params) do
    case UserApiToken.create(conn.assigns.current_user, params) do
      {:ok, record, token} ->
        conn
        |> put_status(:created)
        |> json(%{api_token: present_api_token(record), token: token})

      {:error, %Ecto.Changeset{} = changeset} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{errors: Ecto.Changeset.traverse_errors(changeset, fn {message, _opts} -> message end)})

      {:error, reason} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{errors: %{base: [to_string(reason)]}})
    end
  end

  def create_mcp_link(conn, params) do
    name =
      if is_binary(params["name"]) and String.trim(params["name"]) != "", do: String.trim(params["name"]), else: "ChatGPT"

    scopes = if is_list(params["scopes"]), do: params["scopes"]

    case UserApiToken.create_mcp_link(conn.assigns.current_user, name, scopes) do
      {:ok, record, token} ->
        conn
        |> put_status(:created)
        |> json(%{mcp_link: present_api_token(record), url: mcp_link_url(token)})

      {:error, reason} when is_atom(reason) ->
        conn |> put_status(:unprocessable_entity) |> json(%{errors: %{base: [to_string(reason)]}})

      {:error, _changeset} ->
        conn |> put_status(:unprocessable_entity) |> json(%{errors: %{base: ["invalid"]}})
    end
  end

  def mcp_link_url(token), do: CodebattleWeb.Endpoint.url() <> "/mcp/k/" <> token

  def present_mcp_links(user_id), do: user_id |> UserApiToken.list_active("mcp_link") |> Enum.map(&present_api_token/1)

  def delete_api_token(conn, %{"id" => id}) do
    case UserApiToken.revoke_for_user(conn.assigns.current_user.id, id) do
      {:ok, _token} -> json(conn, %{status: "ok"})
      {:error, _reason} -> conn |> put_status(:not_found) |> json(%{error: "token not found"})
    end
  end

  def present_api_token(token) do
    Map.take(token, [:id, :name, :token_prefix, :scopes, :last_used_at, :expires_at, :inserted_at])
  end

  def connections(conn, _params) do
    json(conn, %{connections: present_connections(conn.assigns.current_user.id)})
  end

  def delete_connection(conn, %{"id" => id}) do
    case Oauth.disconnect(conn.assigns.current_user.id, id) do
      :ok -> json(conn, %{status: "ok"})
      {:error, _reason} -> conn |> put_status(:not_found) |> json(%{error: "connection not found"})
    end
  end

  def test_ai_connection(conn, params) do
    user = conn.assigns.current_user

    with :ok <- validate_ai_connection_params(user, params),
         {:ok, key} <- resolve_ai_key(user, params["api_key"]) do
      execute_test_ai_connection(conn, user, params, key)
    else
      {:error, reason, message} ->
        conn |> put_status(:bad_request) |> json(%{reason: reason, message: message})
    end
  end

  defp execute_test_ai_connection(conn, user, params, key) do
    provider = params["provider"]
    model = String.trim(params["model"])
    api_url = params["api_url"]
    opts = if provider == "custom", do: [api_url: api_url], else: []

    case Proxy.verify_credentials(provider, key, model, opts) do
      {:ok, %{status: :active}} ->
        save_and_reply_ai_connection(conn, user, provider, model, params["api_key"], api_url)

      {:error, reason, message} ->
        conn |> put_status(:unprocessable_entity) |> json(%{reason: to_string(reason), message: message})
    end
  end

  defp save_and_reply_ai_connection(conn, user, provider, model, api_key, api_url) do
    attrs =
      %{"provider" => provider, "model" => model}
      |> maybe_put_api_key(api_key)
      |> maybe_put_api_url(api_url)

    case AISettings.upsert(user, attrs) do
      {:ok, settings} ->
        json(conn, %{status: "active", provider: provider, model: model, ai: AISettings.public_view(settings)})

      {:error, _changeset} ->
        conn |> put_status(:unprocessable_entity) |> json(%{reason: "save_failed", message: "Could not save AI settings"})
    end
  end

  defp validate_ai_connection_params(user, params) do
    provider = params["provider"]
    model = params["model"]
    api_url = params["api_url"]

    cond do
      not Codebattle.AI.Config.valid_provider_and_model?(provider, model, user) ->
        if provider == "custom" and not User.admin_or_moderator?(user) do
          {:error, "forbidden", "Custom provider is restricted to administrators"}
        else
          {:error, "unsupported_provider", "Unsupported provider or model"}
        end

      String.trim(model) == "" ->
        {:error, "missing_model", "Select a model"}

      provider == "custom" and (not is_binary(api_url) or not String.starts_with?(api_url, ["http://", "https://"])) ->
        {:error, "invalid_api_url", "Enter a valid HTTP(S) API URL"}

      true ->
        :ok
    end
  end

  defp maybe_put_api_key(attrs, api_key) when is_binary(api_key) do
    if String.trim(api_key) == "", do: attrs, else: Map.put(attrs, "api_key", api_key)
  end

  defp maybe_put_api_key(attrs, _api_key), do: attrs

  defp maybe_put_api_url(attrs, api_url) when is_binary(api_url) and api_url != "" do
    Map.put(attrs, "api_url", api_url)
  end

  defp maybe_put_api_url(attrs, _api_url), do: attrs

  def disconnect_ai(conn, _params) do
    user = conn.assigns.current_user
    {:ok, _} = AISettings.clear_api_key(user)
    settings = AISettings.get_by_user_id(user.id)
    json(conn, %{ai: AISettings.public_view(settings)})
  end

  defp resolve_ai_key(user, api_key) when is_binary(api_key) do
    case String.trim(api_key) do
      "" -> resolve_saved_ai_key(user)
      trimmed -> {:ok, trimmed}
    end
  end

  defp resolve_ai_key(user, _api_key), do: resolve_saved_ai_key(user)

  defp resolve_saved_ai_key(user) do
    case AISettings.api_key(AISettings.get_by_user_id(user.id)) do
      {:ok, key} -> {:ok, key}
      _ -> {:error, "missing_api_key", "Add your API key"}
    end
  end

  def present_connections(user_id) do
    user_id
    |> Oauth.connections()
    |> Enum.map(fn connection ->
      %{
        id: connection.id,
        name: connection.client.name,
        scopes: connection.scopes,
        last_used_at: connection.last_used_at,
        inserted_at: connection.inserted_at
      }
    end)
  end

  def available_scopes(user), do: Enum.filter(UserApiToken.scopes(), &UserApiToken.can_use_scope?(user, &1))

  defp password_rate_limited?(user_id) do
    case Cachex.get(:password_attempts_cache, user_id) do
      {:ok, attempts} when is_integer(attempts) -> attempts >= @password_attempt_limit
      _ -> false
    end
  end

  defp register_password_failure(user_id) do
    {:ok, attempts} = Cachex.incr(:password_attempts_cache, user_id)

    if attempts == 1 do
      Cachex.expire(:password_attempts_cache, user_id, @password_attempt_ttl)
    end
  end

  defp present_session(session, current_session_id) do
    %{
      id: session.id,
      current: session.id == current_session_id,
      user_agent: session.user_agent,
      ip: session.ip,
      last_seen_at: session.last_seen_at,
      created_at: session.inserted_at
    }
  end

  defp present?(value), do: not is_nil(value) and value != ""
end
