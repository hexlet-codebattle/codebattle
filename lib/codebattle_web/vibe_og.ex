defmodule CodebattleWeb.VibeOg do
  @moduledoc """
  Link previews for VibeBattle pages: the meta tags and the 1200×630 cards (rendered to PNG by
  `CodebattleWeb.HtmlImage`) with the VB mark and the VibeBattle gradient.
  """
  use Gettext, backend: CodebattleWeb.Gettext

  import CodebattleWeb.OgImage, only: [esc: 1]

  alias CodebattleWeb.HtmlImage

  @gradient "linear-gradient(100deg, #b45be0 0%, #7c83d8 50%, #5fb3cf 100%)"
  @seat_colors ~w(#ff4d8d #4c7dff #20d48a #ff9f2e)

  # The VB mark; the B is white on the dark card.
  @logo """
  <svg class="logo" viewBox="0 0 429 164" xmlns="http://www.w3.org/2000/svg">
    <defs><linearGradient id="vbg" x1="0" y1="0" x2="429" y2="164" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#b45be0"/><stop offset="0.5" stop-color="#7c83d8"/><stop offset="1" stop-color="#5fb3cf"/>
    </linearGradient></defs>
    <g fill="url(#vbg)">
      <path d="M62 0H87L25 82H0Z"/><path d="M0 82H25L87 164H62Z"/>
      <path d="M96 0H130L155 108L180 0H214L172 164H138Z"/>
      <path d="M342 0H367L429 82H404Z"/><path d="M404 82H429L367 164H342Z"/>
    </g>
    <g fill="#fff">
      <path d="M221 0H249V164H221Z"/><path d="M221 0H312L297.5 28H221Z"/><path d="M312 0L348 51H315.5L297.5 28Z"/>
      <path d="M348 51L333 79.5L319 73.5L305 67.5L315.5 51Z"/><path d="M221 67.5H333V95L221 94.5Z"/>
      <path d="M305 95L333 79.5L348 112H315.5Z"/><path d="M297.5 136.5L315.5 112H348L312 164Z"/>
      <path d="M221 137L297.5 136.5L312 164H221Z"/>
    </g>
  </svg>
  """

  @doc "Meta tags for a VibeBattle page: title, description, its URL and the preview card."
  def meta(title, description, url, image) do
    %{
      title: title,
      description: description,
      url: url,
      image: image,
      "og:type": "website",
      "og:site_name": "VibeBattle · Codebattle",
      "og:image:width": 1200,
      "og:image:height": 630,
      "og:image:type": "image/png",
      "twitter:card": "summary_large_image"
    }
  end

  def landing_description do
    gettext(
      "A tournament for vibe coders: build a bot with your AI agent, find the winning strategy and outplay everyone else."
    )
  end

  @doc "Landing card: the mark, the tagline and four snakes on a board."
  def landing_html do
    body = """
    <div class="copy">
      <div class="kicker">#{esc(gettext("Game theory × AI agents"))}</div>
      <div class="headline">#{esc(gettext("Vibe-code a bot. Outplay the arena."))}</div>
      <div class="lead">#{esc(gettext("Python bots written with AI agents battle in multiplayer strategy games. The smartest strategy wins."))}</div>
    </div>
    #{board()}
    """

    page(body, [chip(gettext("Python bots")), chip(gettext("Simultaneous moves")), cta()])
  end

  @doc "Tournament card: title, game, state and schedule, numbers and the top three."
  def tournament_html(t) do
    right = if t.leaders == [], do: board(), else: leaders(t.leaders)

    body = """
    <div class="copy">
      <div class="kicker">#{esc(t.game_title)} · #{esc(status_label(t.status))}</div>
      <div class="headline title">#{esc(t.title)}</div>
      <div class="when">#{esc(when_line(t))}</div>
    </div>
    #{right}
    """

    chips = [
      chip(ngettext("%{count} player", "%{count} players", t.players)),
      chip(ngettext("%{count} round", "%{count} rounds", t.rounds)),
      t.status in ["pending", "active"] && cta()
    ]

    page(body, Enum.filter(chips, & &1))
  end

  def status_label("pending"), do: gettext("Upcoming")
  def status_label("active"), do: gettext("Live")
  def status_label("finished"), do: gettext("Finished")
  def status_label("canceled"), do: gettext("Canceled")

  def when_line(%{status: "pending", opens_at: opens_at}),
    do: gettext("Starts %{date}", date: Calendar.strftime(opens_at, "%d %b %Y · %H:%M UTC"))

  def when_line(%{status: "active", closes_at: closes_at}),
    do: gettext("Submissions close %{date}", date: Calendar.strftime(closes_at, "%d %b %Y · %H:%M UTC"))

  def when_line(%{closes_at: closes_at}), do: gettext("Closed %{date}", date: Calendar.strftime(closes_at, "%d %b %Y"))

  defp leaders(rows) do
    items =
      rows
      |> Enum.take(3)
      |> Enum.with_index(1)
      |> Enum.map_join("", fn {row, place} ->
        """
        <div class="leader place-#{place}">
          <span class="medal">#{place}</span>
          <span class="name">#{esc(row.user_name || "—")}</span>
          <span class="pts">#{row.points}<small>#{esc(gettext("pts"))}</small></span>
        </div>
        """
      end)

    ~s(<div class="leaders"><div class="leaders-title">#{esc(gettext("Leaderboard"))}</div>#{items}</div>)
  end

  # A still from a Snake Arena game: four snakes and some apples.
  defp board do
    snakes = [
      [{2, 2}, {5, 2}, {5, 4}, {8, 4}],
      [{14, 1}, {11, 1}, {11, 3}],
      [{13, 9}, {13, 6}, {10, 6}, {10, 8}],
      [{3, 9}, {6, 9}, {6, 7}]
    ]

    lines =
      snakes
      |> Enum.zip(@seat_colors)
      |> Enum.map_join("", fn {points, color} ->
        coords = Enum.map_join(points, " ", fn {x, y} -> "#{x * 30 + 15},#{y * 30 + 15}" end)
        {hx, hy} = hd(points)

        ~s(<polyline points="#{coords}" stroke="#{color}" stroke-width="18" fill="none" stroke-linecap="round" stroke-linejoin="round"/>) <>
          ~s(<circle cx="#{hx * 30 + 15}" cy="#{hy * 30 + 15}" r="13" fill="#{color}" stroke="#fff" stroke-width="3"/>)
      end)

    apples =
      Enum.map_join([{8, 1}, {2, 6}, {15, 5}, {9, 9}], "", fn {x, y} ->
        ~s(<circle cx="#{x * 30 + 15}" cy="#{y * 30 + 15}" r="8" fill="#ff3048"/>)
      end) <>
        ~s(<circle cx="#{12 * 30 + 15}" cy="#{4 * 30 + 15}" r="10" fill="#ffd24a" stroke="#fff3c4" stroke-width="3"/>)

    """
    <svg class="board" viewBox="0 0 510 330" xmlns="http://www.w3.org/2000/svg">
      <defs><pattern id="cells" width="30" height="30" patternUnits="userSpaceOnUse">
        <rect x="1.5" y="1.5" width="27" height="27" rx="5" fill="rgba(255,255,255,0.06)"/>
      </pattern></defs>
      <rect width="510" height="330" rx="18" fill="url(#cells)"/>
      #{apples}#{lines}
    </svg>
    """
  end

  defp chip(text), do: ~s(<span class="chip">#{esc(text)}</span>)
  defp cta, do: ~s(<span class="chip cta">#{esc(gettext("Play with your AI assistant"))} →</span>)

  defp page(body, chips) do
    """
    <!doctype html>
    <html>
      <head>
        <meta charset="utf-8">
        <style>#{css()}</style>
      </head>
      <body>
        <div class="glow glow-a"></div>
        <div class="glow glow-b"></div>
        <header>
          <div class="brand">#{@logo}<span class="wordmark"><span class="vibe">Vibe</span>Battle</span></div>
          <span class="site">codebattle.hexlet.io/vibebattle</span>
        </header>
        <main>#{body}</main>
        <footer>#{Enum.join(chips, "")}</footer>
      </body>
    </html>
    """
  end

  defp css do
    """
    @font-face {
      font-family: 'CB Display';
      src: url('#{HtmlImage.asset_url("fonts/CBDisplayBold.ttf")}') format('truetype');
      font-weight: 700;
      font-display: block;
    }
    * { box-sizing: border-box; }
    html, body { margin: 0; width: 1200px; height: 630px; overflow: hidden; }
    body {
      position: relative; display: flex; flex-direction: column; padding: 44px 60px 46px;
      background: #0d0e19; color: #f4f2fb; font-family: 'Helvetica Neue', Arial, sans-serif;
    }
    .glow { position: absolute; border-radius: 50%; filter: blur(90px); opacity: 0.55; }
    .glow-a { width: 620px; height: 620px; left: -220px; top: -260px; background: #a855d8; }
    .glow-b { width: 560px; height: 560px; right: -200px; bottom: -280px; background: #3fb6d6; }
    header, main, footer { position: relative; }
    header { display: flex; align-items: center; justify-content: space-between; }
    .brand { display: flex; align-items: center; gap: 18px; }
    .logo { height: 46px; }
    .wordmark { font-family: 'CB Display', sans-serif; font-size: 34px; font-weight: 800; letter-spacing: -0.5px; }
    .vibe { background: #{@gradient}; -webkit-background-clip: text; color: transparent; }
    .site { color: rgba(244, 242, 251, 0.55); font-size: 20px; }
    main { display: flex; flex: 1; align-items: center; gap: 44px; }
    .copy { display: flex; flex: 1; flex-direction: column; gap: 18px; min-width: 0; }
    .kicker { color: #c9a8ff; font-size: 22px; font-weight: 700; letter-spacing: 3px; text-transform: uppercase; }
    .headline { font-family: 'CB Display', sans-serif; font-size: 64px; font-weight: 800; line-height: 1.02; letter-spacing: -1.5px; }
    .headline.title { font-size: 60px; display: -webkit-box; -webkit-line-clamp: 3; -webkit-box-orient: vertical; overflow: hidden; }
    .lead, .when { color: rgba(244, 242, 251, 0.72); font-size: 25px; line-height: 1.35; }
    .board { width: 450px; flex: none; }
    .leaders { width: 430px; flex: none; padding: 22px; border-radius: 22px;
      background: rgba(255, 255, 255, 0.06); box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.1); }
    .leaders-title { margin-bottom: 12px; color: rgba(244, 242, 251, 0.55); font-size: 18px; font-weight: 700;
      letter-spacing: 2px; text-transform: uppercase; }
    .leader { display: flex; align-items: center; gap: 14px; padding: 10px 6px; font-size: 27px; }
    .medal { display: grid; place-items: center; width: 42px; height: 42px; border-radius: 50%; font-weight: 800; }
    .place-1 .medal { background: #fcc419; color: #3d2c00; }
    .place-2 .medal { background: #ced4da; color: #212529; }
    .place-3 .medal { background: #e8a46b; color: #3b1e00; }
    .name { flex: 1; overflow: hidden; font-weight: 700; text-overflow: ellipsis; white-space: nowrap; }
    .pts { font-weight: 800; }
    .pts small { margin-left: 4px; color: rgba(244, 242, 251, 0.55); font-size: 16px; font-weight: 600; }
    footer { display: flex; flex-wrap: wrap; gap: 12px; }
    .chip { padding: 10px 20px; border-radius: 999px; background: rgba(255, 255, 255, 0.08);
      box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.14); font-size: 21px; font-weight: 600; }
    .chip.cta { margin-left: auto; background: #{@gradient}; box-shadow: none; color: #fff; }
    """
  end
end
