defmodule CodebattleWeb.VibeTournamentController do
  use CodebattleWeb, :controller

  alias Codebattle.Mcp.Oauth
  alias Codebattle.Vibe.Context
  alias CodebattleWeb.Frontend
  alias CodebattleWeb.PublicApi.V1.Helpers
  alias CodebattleWeb.VibeImageController
  alias CodebattleWeb.VibeOg

  def landing(conn, _params) do
    tournaments = Context.list()
    featured = featured(tournaments, DateTime.utc_now())

    conn
    |> put_meta_tags(
      VibeOg.meta(
        "VibeBattle · " <> gettext("Code bots with AI, battle strategies"),
        VibeOg.landing_description(),
        absolute("/vibebattle"),
        absolute("/vibebattle/image")
      )
    )
    |> assign(:page_title, "VibeBattle")
    |> Frontend.put_layout()
    |> render_inertia("VibeBattle", %{
      "server_url" => Oauth.resource(),
      "tournaments" => Enum.map(tournaments, &Context.summary/1),
      "featured" => featured && featured_props(featured)
    })
  end

  # Open now, else the next to open, else the latest finished one.
  defp featured(tournaments, now), do: Context.featured_tournament(tournaments, now)

  defp featured_props(tournament) do
    finals = Context.standings(tournament.id, :final)

    %{
      "tournament" => Context.summary(tournament),
      "stage" => if(finals == [], do: "qualifying", else: "final"),
      "standings" => Enum.take(if(finals == [], do: Context.standings(tournament.id), else: finals), 10),
      "matches" => tournament.id |> Context.recent_matches() |> Enum.take(3)
    }
  end

  def index(conn, _params) do
    tournaments =
      Enum.map(Context.list(), fn tournament ->
        game = Context.game_name(tournament)

        tournament
        |> Context.summary()
        |> Map.merge(%{status: Context.status(tournament), game: game, game_title: Context.game_title(game)})
      end)

    conn
    |> put_meta_tags(
      VibeOg.meta(
        gettext("VibeBattle tournaments"),
        VibeOg.landing_description(),
        absolute("/vibe/tournaments"),
        absolute("/vibebattle/image")
      )
    )
    |> render_vibe(%{"tournaments" => tournaments, "can_manage" => admin?(conn), "games" => games()})
  end

  def show(conn, %{"id" => id} = params) do
    with {:ok, id} <- Helpers.parse_id(id),
         %{} = tournament <- Context.get(id) do
      round =
        case Helpers.parse_id(params["round"]) do
          {:ok, number} -> number
          _ -> nil
        end

      page =
        Context.page(tournament, player_id(conn), Gettext.get_locale(CodebattleWeb.Gettext),
          round: round,
          history: params["history"] == "1"
        )

      conn
      |> put_meta_tags(tournament_meta(tournament))
      |> assign(:page_title, tournament.title)
      |> Frontend.put_layout()
      |> render_inertia("VibeTournament", %{
        "tournament" => page.tournament,
        "stats" => page.stats,
        "standings" => page.standings,
        "final_standings" => page.final_standings,
        "round_view" => page.round_view,
        "round_history" => page.round_history,
        "me" => page.me,
        "can_manage" => admin?(conn),
        # Raw texts for the admin editor (the page shows defaults when they are empty).
        "texts" =>
          if(admin?(conn),
            do: %{
              "description" => tournament.description,
              "rules" => tournament.rules,
              "task" => Codebattle.Repo.get!(Codebattle.Vibe.Task, tournament.task_id).spec
            }
          )
      })
    else
      _ -> send_resp(conn, 404, "Tournament not found")
    end
  end

  @doc "Link preview of a tournament: what it is, where it stands and who leads."
  def tournament_meta(tournament) do
    card = VibeImageController.card(tournament)

    leader =
      case card.leaders do
        [%{user_name: name, points: points} | _] ->
          " " <> gettext("Leader: %{name}, %{points} pts.", name: name, points: points)

        _ ->
          ""
      end

    description =
      "#{card.game_title} · #{VibeOg.status_label(card.status)} · #{VibeOg.when_line(card)}. " <>
        ngettext("%{count} player", "%{count} players", card.players) <>
        "." <> leader <> " " <> gettext("Build a Python bot with your AI agent and join the battle.")

    VibeOg.meta(
      "#{tournament.title} · VibeBattle",
      description,
      absolute("/vibe/tournaments/#{tournament.id}"),
      absolute("/vibe/tournaments/#{tournament.id}/image")
    )
  end

  defp player_id(%{assigns: %{current_user: %{is_guest: false, id: id}}}), do: id
  defp player_id(_conn), do: nil

  defp admin?(conn), do: Codebattle.User.admin?(conn.assigns[:current_user])

  # The editor picks a task by its runner game.
  defp games, do: Enum.map(Context.tasks(), &%{name: &1.slug, title: Codebattle.Vibe.Task.title(&1)})

  defp render_vibe(conn, props) do
    conn
    |> assign(:page_title, "Vibe Tournaments")
    |> Frontend.put_layout()
    |> render_inertia("VibeTournament", props)
  end

  defp absolute(path), do: CodebattleWeb.Endpoint.url() <> path
end
