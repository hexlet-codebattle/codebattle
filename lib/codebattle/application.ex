defmodule Codebattle.Application do
  @moduledoc false
  use Application

  import Cachex.Spec, only: [expiration: 1]

  @app_dir File.cwd!()

  @impl true
  def start(_type, _args) do
    if Application.get_env(:codebattle, :load_dot_env_file) do
      config_path = Keyword.get(Mix.Project.config(), :config_path, "config/config.exs")
      env_path = Path.join(@app_dir, ".env")

      Envy.load([env_path])
      config_path |> Config.Reader.read!() |> Application.put_all_env()
    end

    children =
      [
        {ChromicPDF, chromic_pdf_opts()},
        Supervisor.child_spec({Cachex, name: :season_cache}, id: :season_cache),
        Supervisor.child_spec({Cachex, name: :github_stats_cache}, id: :github_stats_cache),
        Supervisor.child_spec({Cachex, name: :tournament_stats_cache}, id: :tournament_stats_cache),
        Supervisor.child_spec(
          {Cachex, name: :password_attempts_cache},
          id: :password_attempts_cache
        ),
        Supervisor.child_spec(
          {Cachex, name: :auth_rate_limit_cache},
          id: :auth_rate_limit_cache
        ),
        Supervisor.child_spec(
          {Cachex, name: :public_api_rate_limit_cache},
          id: :public_api_rate_limit_cache
        ),
        Supervisor.child_spec(
          {Cachex, name: :anonymous_rate_limit_cache, expiration: expiration(default: to_timeout(minute: 10))},
          id: :anonymous_rate_limit_cache
        ),
        Supervisor.child_spec(
          {Cachex, name: :email_change_rate_limit_cache},
          id: :email_change_rate_limit_cache
        ),
        Supervisor.child_spec({Cachex, name: :bot_chat_cache}, id: :bot_chat_cache),
        Supervisor.child_spec(
          {Cachex, name: :ai_advisor_cache, expiration: expiration(default: to_timeout(day: 1))},
          id: :ai_advisor_cache
        ),
        {Codebattle.UsersPointsAndRankServer, []},
        {Codebattle.UserAchievementsServer, []},
        {Codebattle.Bot.GameCreator, []},
        {Codebattle.Tournament.UpcomingRunner, []},
        {Codebattle.ImageCache, []},
        {Codebattle.Repo, []},
        {Registry, keys: :unique, name: Codebattle.Registry},
        CodebattleWeb.Telemetry,
        %{id: Codebattle.PubSub, start: {Phoenix.PubSub.Supervisor, :start_link, [[name: Codebattle.PubSub]]}},
        %{id: CodebattleWeb.PubSub, start: {Phoenix.PubSub.Supervisor, :start_link, [[name: CodebattleWeb.PubSub]]}},
        {CodebattleWeb.Presence, []},
        {Finch, name: CodebattleHTTP, pools: %{default: [size: 300, count: 5]}},
        {Task.Supervisor, name: Codebattle.AI.TaskSupervisor},
        Codebattle.Vibe.Client.child_spec(),
        # After Registry/PubSub/Finch so jobs can use them on boot and while draining on shutdown.
        {Oban, Application.fetch_env!(:codebattle, Oban)},
        {Codebattle.GithubStarsCache, []},
        {Codebattle.Game.TasksQueuesServer, []},
        {Codebattle.Game.GlobalSupervisor, []},
        {Codebattle.Tournament.GlobalSupervisor, []},
        {Codebattle.Tournament.Restorer, []},
        {Codebattle.InvitesKillerServer, []},
        %{
          id: Codebattle.Chat.Lobby,
          start: {Codebattle.Chat, :start_link, [:lobby, %{message_ttl: to_timeout(hour: 8)}]}
        },
        Hermes.Server.Registry,
        {Codebattle.Mcp.Server, transport: {:streamable_http, start: true}}
      ] ++ [{CodebattleWeb.Endpoint, []}]

    # PubSub for internal messages
    # PubSub for web phoenix channels
    # TODO: move bot endpoint to main endpoint
    # {CodebattleWeb.BotEndpoint, []},
    Supervisor.start_link(children,
      strategy: :one_for_one,
      name: Codebattle.Supervisor,
      max_restarts: 13_579,
      max_seconds: 11
    )
  end

  @impl true
  def config_change(changed, _new, removed) do
    CodebattleWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  @chromic_pdf_opts Application.compile_env!(:codebattle, ChromicPDF)
  # in milliseconds
  defp chromic_pdf_opts do
    @chromic_pdf_opts ++
      [
        chrome_args: [append: "--disable-gpu --font-render-hinting=none"],
        discard_stderr: false,
        no_sandbox: true,
        session_pool: [
          size: 1,
          timeout: 30_000,
          checkout_timeout: 30_000
        ]
      ]
  end
end
