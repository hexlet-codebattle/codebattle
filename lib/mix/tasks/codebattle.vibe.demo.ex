defmodule Mix.Tasks.Codebattle.Vibe.Demo do
  @shortdoc "Create the local VibeBattle demo tournaments (Snake Arena and Depot Dash)"

  @moduledoc false
  use Mix.Task

  alias Codebattle.Repo
  alias Codebattle.Vibe.Context
  alias Codebattle.Vibe.Tournament

  @demos [{"Snake Arena · Local Demo", "snakes"}, {"Depot Dash · Local Demo", "depot_dash"}]

  def demos, do: @demos

  @impl Mix.Task
  def run([]) do
    if Mix.env() != :dev, do: Mix.raise("Run this task in the development environment")

    Mix.Task.run("app.start")

    for {title, game} <- @demos do
      tournament = ensure(title, game)
      Mix.shell().info("#{title}: #{CodebattleWeb.Endpoint.url()}/vibe/tournaments/#{tournament.id}")
    end
  end

  def ensure(title, game) do
    case Repo.get_by(Tournament, title: title) do
      nil ->
        now = DateTime.utc_now()

        {:ok, tournament} =
          Context.create_tournament(title, DateTime.add(now, -1, :minute), DateTime.add(now, 14, :day), 1, game)

        tournament

      tournament ->
        tournament
    end
  end
end
