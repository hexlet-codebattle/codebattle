import Config

alias Codebattle.CodeCheck.Executor.Local

# For development, we disable any cache and enable
# debugging and code reloading.
#
# The watchers configuration can be used to run external
# watchers to your application. For example, we use it
# with brunch.io to recompile .js and .css sources.

checker_executor =
  case System.get_env("CODEBATTLE_EXECUTOR", "zig") do
    "zig" -> Codebattle.CodeCheck.Executor.RemoteZig
    "local" -> Local
  end

config :codebattle, ChromicPDF, on_demand: true

config :codebattle, Codebattle.Invite,
  timeout: to_timeout(minute: 15),
  lifetime: to_timeout(minute: 15)

# Configure your database
config :codebattle, Codebattle.Repo,
  stacktrace: true,
  log: :debug,
  username: System.get_env("CODEBATTLE_DB_USERNAME", "postgres"),
  password: System.get_env("CODEBATTLE_DB_PASSWORD", "postgres"),
  hostname: System.get_env("CODEBATTLE_DB_HOSTNAME", "localhost"),
  database: System.get_env("CODEBATTLE_DB_NAME", "codebattle_dev"),
  pool_size: 7

config :codebattle, CodebattleWeb.BotEndpoint,
  http: [port: "4002"],
  debug_errors: true,
  code_reloader: true,
  check_origin: false,
  cache_static_lookup: false

config :codebattle, CodebattleWeb.Endpoint,
  http: [port: System.get_env("CODEBATTLE_PORT", "4000")],
  debug_errors: true,
  code_reloader: true,
  check_origin: false,
  cache_static_lookup: false,
  watchers: [
    # The frontend (CodebattleWeb.Frontend): Vite dev server on CODEBATTLE_FRONTEND_PORT.
    pnpm: ["dev", cd: ".." |> Path.expand(__DIR__) |> Path.join("frontend")]
  ]

# Watch static and templates for browser reloading.
config :codebattle, CodebattleWeb.Endpoint,
  live_reload: [
    patterns: [
      ~r{static/.*(png|jpeg|jpg|gif|svg)$},
      ~r{priv/gettext/.*(po)$},
      ~r{lib/codebattle_web/views/.*(ex)$},
      ~r{lib/codebattle_web/templates/.*(eex)$},
      ~r{lib/codebattle_web/live/.*(eex)$}
    ]
  ]

config :codebattle, :api_key, System.get_env("CODEBATTLE_API_AUTH_KEY", "x-key")
config :codebattle, :tournament_run_upcoming, false
config :codebattle, :zig_runner_url_template, System.get_env("CODEBATTLE_ZIG_RUNNER_URL_TEMPLATE")
config :codebattle, checker_executor: checker_executor

if System.get_env("CODEBATTLE_DEVCONTAINER") == "1" do
  config :codebattle,
    white_list_lang_slugs:
      "CODEBATTLE_DEV_RUNNER_LANGS"
      |> System.get_env("js,python,cpp")
      |> String.split(",", trim: true)
      |> Enum.map(&String.trim/1)
end

config :codebattle, env: :dev

# Local VibeBattle runner (`mise -C ../vibebattle run start`): fixed address and a development-only
# token that the runner's start script uses too. Production sets VIBE_RUNNER_URL/VIBE_RUNNER_TOKEN.
config :codebattle,
  vibe_runner_url: System.get_env("VIBE_RUNNER_URL", "http://host.containers.internal:4007"),
  vibe_runner_token: System.get_env("VIBE_RUNNER_TOKEN", "vibebattle-local-development-token"),
  # New local accounts may approve write access (VibeBattle, games) right away.
  public_api_write_min_account_age_days: 0

# Do not include metadata nor timestamps in development logs
config :logger, :console, format: "[$level] $message\n", level: :debug

# Set a higher stacktrace during development. Avoid configuring such
# in production as building large stacktraces may be expensive.
config :phoenix, :stacktrace_depth, 20
