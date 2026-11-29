defmodule Mix.Tasks.Codebattle.Vibe.Replay do
  @shortdoc "Import a .vibe recording as a completed demo match and print its replay URL"

  @moduledoc """
  Local preview of the browser replay without running the sandboxed runner:

      cargo run -- --simulate snakes 42 /tmp/snakes-42.vibe   # in ~/Projects/vibebattle
      mix codebattle.vibe.replay /tmp/snakes-42.vibe

  The match goes into the game's demo tournament with four local demo players. When the
  simulator wrote a `<file>.json` summary next to the recording, its placements become the
  match result, so the tournament standings update too.
  """
  use Mix.Task

  alias Codebattle.Repo
  alias Codebattle.User
  alias Codebattle.Vibe.Context
  alias Codebattle.Vibe.Match
  alias Mix.Tasks.Codebattle.Vibe.Demo

  @players %{
    "snakes" => ["apple-chaser.py", "space-keeper.py", "hunter.py", "apple-chaser-2.py"],
    "depot_dash" => ["collector.py", "banker.py", "bonus-hunter.py", "collector-2.py"]
  }

  @impl Mix.Task
  def run([path]) do
    if Mix.env() != :dev, do: Mix.raise("Run this task in the development environment")
    Mix.Task.run("app.start")

    match = import!(path)
    Mix.shell().info("Replay: #{CodebattleWeb.Endpoint.url()}/vibe/matches/#{match.id}")
  end

  def run(_args), do: Mix.raise("Usage: mix codebattle.vibe.replay PATH.vibe")

  @doc "Stores the recording as a completed ranked match in the game's demo tournament."
  def import!(path) do
    bytes = File.read!(path)
    game = game!(bytes)
    {title, ^game} = Enum.find(Demo.demos(), fn {_title, name} -> name == game end)
    tournament = Demo.ensure(title, game)
    users = Enum.map(@players[game], &player/1)

    Repo.insert!(%Match{
      tournament_id: tournament.id,
      mode: "ranked",
      status: "completed",
      spec: %{
        "game" => %{"name" => game, "rules_version" => 1, "engine_version" => Context.engine(game)},
        "scenario" => %{"key" => "ranked", "max_turns" => 60}
      },
      result: summary(path),
      recording: bytes,
      submission_ids: [],
      user_ids: Enum.map(users, & &1.id),
      schedule_key: "import:#{System.unique_integer([:positive])}"
    })
  end

  defp game!(<<"VIBE", 1, _rest::binary>>), do: "depot_dash"
  defp game!(<<"VIBE", 2, 1, _rest::binary>>), do: "depot_dash"
  defp game!(<<"VIBE", 2, 2, _rest::binary>>), do: "snakes"
  defp game!(_bytes), do: Mix.raise("Not a supported .vibe recording")

  defp summary(path) do
    with {:ok, json} <- File.read(path <> ".json"),
         {:ok, %{"placements" => placements} = data} <- Jason.decode(json) do
      %{"status" => "completed", "result" => %{"turns_played" => data["turns_played"], "placements" => placements}}
    else
      _ -> %{"status" => "completed", "result" => %{"placements" => []}}
    end
  end

  defp player(name) do
    case Repo.get_by(User, name: name) do
      nil ->
        %User{}
        |> User.changeset(%{
          name: name,
          email: "#{String.replace(name, ".", "-")}@vibe.local",
          is_bot: false,
          lang: "python",
          avatar_url: "/assets/images/logo.svg"
        })
        |> Repo.insert!()

      user ->
        user
    end
  end
end
