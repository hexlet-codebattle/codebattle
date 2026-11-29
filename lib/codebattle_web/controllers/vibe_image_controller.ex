defmodule CodebattleWeb.VibeImageController do
  @moduledoc "PNG link previews (1200×630) for VibeBattle pages."
  use CodebattleWeb, :controller

  alias Codebattle.Vibe.Context
  alias CodebattleWeb.HtmlImage
  alias CodebattleWeb.VibeOg

  def landing(conn, _params) do
    locale = Gettext.get_locale(CodebattleWeb.Gettext)
    HtmlImage.render_image(conn, "vibe_landing_#{locale}", VibeOg.landing_html())
  end

  def tournament(conn, %{"id" => id}) do
    with {:ok, id} <- CodebattleWeb.PublicApi.V1.Helpers.parse_id(id),
         %{} = tournament <- Context.get(id) do
      card = card(tournament)
      locale = Gettext.get_locale(CodebattleWeb.Gettext)
      leaders = Enum.map_join(card.leaders, ",", &"#{&1.user_id}:#{&1.points}")

      key =
        "vibe_t_#{id}_#{card.status}_#{card.players}_#{card.rounds}_#{:erlang.phash2({tournament.title, leaders})}_#{locale}"

      HtmlImage.render_image(conn, key, VibeOg.tournament_html(card))
    else
      _ -> send_resp(conn, 404, "")
    end
  end

  @doc "What a tournament card shows."
  def card(tournament) do
    game = Context.game_name(tournament)
    finals = Context.standings(tournament.id, :final)
    standings = if finals == [], do: Context.standings(tournament.id), else: finals
    stats = Context.page_stats(tournament.id)

    %{
      title: tournament.title,
      game_title: Context.game_title(game),
      status: Context.status(tournament),
      opens_at: tournament.opens_at,
      closes_at: tournament.closes_at,
      players: stats.entries,
      rounds: tournament.wave,
      leaders: Enum.take(standings, 3)
    }
  end
end
