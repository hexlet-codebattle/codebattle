defmodule CodebattleWeb.VibeReplayController do
  use CodebattleWeb, :controller

  import CodebattleWeb.PublicApi.V1.Helpers, only: [parse_id: 1]
  import Ecto.Query

  alias Codebattle.Vibe.Client
  alias Codebattle.Vibe.Context

  def show(conn, params) do
    case visible(conn, params) do
      {:ok, match} ->
        game = get_in(match.spec, ["game", "name"])

        conn
        |> put_resp_header("cache-control", "private, no-store")
        |> put_meta_tags(replay_meta(match))
        |> assign(:page_title, Context.game_title(game))
        |> CodebattleWeb.Frontend.put_layout()
        |> render_inertia("VibeReplay", %{
          "match_id" => match.id,
          "game" => game,
          "engine" => get_in(match.spec, ["game", "engine_version"]) || Context.engine(game),
          "tournament_id" => match.tournament_id,
          "tournament" => tournament_summary(match.tournament_id),
          "players" => players(match, game),
          # The other games of this match's series (its group's round, or the final) to switch between.
          "series" => series(match, conn)
        })

      _ ->
        send_resp(conn, 404, "Replay not found")
    end
  end

  def recording(conn, params) do
    case visible(conn, params) do
      {:ok, match} ->
        conn
        |> put_resp_header("cache-control", "private, no-store")
        |> put_resp_content_type("application/octet-stream", nil)
        |> send_resp(200, match.recording)

      _ ->
        send_resp(conn, 404, "Replay not found")
    end
  end

  def timeline(conn, params) do
    with {:ok, match} <- visible(conn, params),
         {:ok, timeline} <- Client.decode(match.recording, 0, 61) do
      conn |> put_resp_header("cache-control", "private, no-store") |> json(timeline)
    else
      {:error, :not_found} -> send_resp(conn, 404, "Replay not found")
      _ -> send_resp(conn, 503, "Replay decoder unavailable")
    end
  end

  # A replay previews as its round: the round, the tournament and the tournament card.
  defp replay_meta(match) do
    tournament = Context.get(match.tournament_id)
    series = Context.series(match)
    winner = List.first(series.players)

    title =
      cond do
        series.final -> gettext("Final")
        series.round -> gettext("Round %{round} · group %{group}", round: series.round, group: series.group || 1)
        true -> gettext("Match #%{id}", id: match.id)
      end

    description =
      gettext("%{count} games · %{maps} maps × 4 starting seats",
        count: length(series.games),
        maps: series.games |> Enum.map(& &1.map) |> Enum.uniq() |> length()
      ) <>
        if(winner && winner.points > 0,
          do: " · " <> gettext("Leader: %{name}, %{points} pts.", name: winner.user_name, points: winner.points),
          else: ""
        )

    CodebattleWeb.VibeOg.meta(
      "#{title} · #{tournament.title} · VibeBattle",
      description,
      absolute("/vibe/matches/#{match.id}"),
      absolute("/vibe/tournaments/#{tournament.id}/image")
    )
  end

  defp tournament_summary(id) do
    case Context.get(id) do
      nil -> nil
      tournament -> %{id: tournament.id, title: tournament.title}
    end
  end

  # Only games the viewer may open: ranked games are public, sandbox runs belong to their owner.
  defp series(match, conn) do
    series = Context.series(match)
    viewer = conn.assigns.current_user.id
    # Keep every game (places line up with games); mark which replays the viewer may open.
    games =
      Enum.map(series.games, &Map.put(&1, :open, &1.id == match.id or not is_nil(Context.visible_match(&1.id, viewer))))

    %{series | games: games}
  end

  # Names by seat: the matched users, then the reference bots in sandbox runs.
  defp players(match, game) do
    names =
      from(u in Codebattle.User, where: u.id in ^match.user_ids, select: {u.id, u.name})
      |> Codebattle.Repo.all()
      |> Map.new()

    users = Enum.map(match.user_ids, &Map.get(names, &1, "Player"))
    if match.mode == "sandbox", do: Enum.take(users ++ Context.builtins(game), 4), else: users
  end

  defp visible(conn, params) do
    with {:ok, id} <- parse_id(params["id"]),
         %{recording: bytes} = match when is_binary(bytes) <- Context.visible_match(id, conn.assigns.current_user.id) do
      {:ok, match}
    else
      _ -> {:error, :not_found}
    end
  end

  defp absolute(path), do: CodebattleWeb.Endpoint.url() <> path
end
