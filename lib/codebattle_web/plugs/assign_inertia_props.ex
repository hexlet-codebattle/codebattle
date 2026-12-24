defmodule CodebattleWeb.Plugs.AssignInertiaProps do
  @moduledoc false

  import Inertia.Controller

  alias Codebattle.Game
  alias Codebattle.UserSession

  @active_game_states ["waiting_opponent", "playing"]

  @spec init(Keyword.t()) :: Keyword.t()
  def init(opts), do: opts

  @spec call(Plug.Conn.t(), Keyword.t()) :: Plug.Conn.t()
  def call(conn, _opts) do
    current_user = conn.assigns.current_user
    current_season = Codebattle.Season.get_current_season()

    props = %{
      "current_season" => present_season(current_season),
      "current_user" => present_user(current_user, conn.request_path),
      "user_sessions" =>
        present_user_sessions(
          current_user,
          conn.assigns.current_user_session,
          conn.request_path
        ),
      "active_game" => present_active_game(current_user),
      "locale" => Gettext.get_locale(CodebattleWeb.Gettext),
      "locale_forced" => CodebattleWeb.Plugs.Locale.forced?(),
      "branding" => present_branding(current_user),
      "ai_config" => Codebattle.AI.Config.get_providers_for_user(current_user),
      "user_token" =>
        Phoenix.Token.sign(
          conn,
          "user_token",
          socket_token_payload(current_user, conn.assigns.current_user_session)
        )
    }

    Enum.reduce(props, conn, fn {key, value}, conn -> assign_prop(conn, key, value) end)
  end

  # Header branding (logo title, collab logos, GitHub stars, feature toggles).
  defp present_branding(current_user) do
    %{
      logo_title: Application.get_env(:codebattle, :logo_title),
      app_subtitle: Application.get_env(:codebattle, :app_subtitle),
      logo_title_position: Application.get_env(:codebattle, :logo_title_position),
      collab_logo: CodebattleWeb.LayoutView.collab_logo(current_user),
      collab_logo_minor: CodebattleWeb.LayoutView.collab_logo_minor(current_user),
      github_stars: CodebattleWeb.GithubStarsHelpers.github_stars_count_text(),
      hide_invites: FunWithFlags.enabled?(:hide_invites),
      hide_user_dropdown: FunWithFlags.enabled?(:hide_user_dropdown)
    }
  end

  # The header links to the game the user plays or waits in (any page, any game type).
  defp present_active_game(%{is_guest: true}), do: nil

  defp present_active_game(user) do
    with game_id when not is_nil(game_id) <- Game.Context.get_active_game_id(user.id, @active_game_states),
         {:ok, %{state: state} = game} when state in @active_game_states <- Game.Context.fetch_game(game_id) do
      %{id: game.id, state: state}
    else
      _ -> nil
    end
  end

  defp present_season(nil), do: nil

  defp present_season(season) do
    Map.take(season, [:id, :name, :year, :starts_at, :ends_at])
  end

  defp socket_token_payload(%{is_guest: true} = user, nil), do: {:guest, user.id}
  defp socket_token_payload(user, session), do: {user.id, session.id}

  defp present_user_sessions(%{is_guest: true}, _current_session, _request_path), do: []
  defp present_user_sessions(_user, _current_session, request_path) when request_path != "/settings", do: []

  defp present_user_sessions(user, current_session, "/settings") do
    user.id
    |> UserSession.list_active()
    |> Enum.map(fn session ->
      %{
        id: session.id,
        current: session.id == current_session.id,
        user_agent: session.user_agent,
        ip: session.ip,
        last_seen_at: session.last_seen_at,
        created_at: session.inserted_at
      }
    end)
  end

  defp present_user(user, request_path) do
    presented_user =
      user
      |> Map.take([
        :avatar_url,
        :can_unlink_social,
        :clan,
        :clan_id,
        :discord_avatar,
        :discord_id,
        :discord_name,
        :editor_mode,
        :editor_theme,
        :external_oauth_login,
        :external_platform_id,
        :external_platform_login,
        :games_played,
        :github_id,
        :github_name,
        :id,
        :inserted_at,
        :is_bot,
        :is_guest,
        :category,
        :lang,
        :style_lang,
        :db_type,
        :locale,
        :name,
        :performance,
        :points,
        :rank,
        :rating,
        :subscription_type,
        :sound_settings
      ])
      |> Map.put(:can_unlink_social, Codebattle.User.can_unlink_social?(user))
      |> Map.put(:has_password, Codebattle.User.has_password?(user))
      |> Map.put(:is_admin, Codebattle.User.admin?(user))

    if request_path == "/settings" do
      presented_user
      |> Map.put(:email, user.email)
      |> Map.put(:has_firebase_auth, present?(user.firebase_uid))
    else
      presented_user
    end
  end

  defp present?(value), do: not is_nil(value) and value != ""
end
