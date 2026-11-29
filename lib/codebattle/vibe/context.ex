defmodule Codebattle.Vibe.Context do
  @moduledoc "Vibe submission, scheduling and results."

  import Ecto.Query

  alias Codebattle.Repo
  alias Codebattle.Vibe.Entry
  alias Codebattle.Vibe.Match
  alias Codebattle.Vibe.Submission
  alias Codebattle.Vibe.Task
  alias Codebattle.Vibe.Texts
  alias Codebattle.Vibe.Tournament
  alias Codebattle.Vibe.Worker

  @terminal ~w(completed rejected infra_error)

  # A task is one runner game (slug = the runner's game name) with its texts and limits; admins
  # create them in /admin/vibe and every tournament plays one.
  def tasks, do: Repo.all(from(t in Task, order_by: t.slug))
  def task_by_slug(slug), do: Repo.get_by(Task, slug: slug)

  def engine(slug), do: task_field(slug, :engine_version, "")
  def builtins(slug), do: task_field(slug, :builtins, [])
  def game_title(slug), do: task_field(slug, &Task.title/1, slug)

  defp task_field(slug, field, default) do
    case task_by_slug(slug) do
      nil -> default
      task when is_function(field) -> field.(task)
      task -> Map.fetch!(task, field)
    end
  end

  def game_name(%Tournament{task_id: task_id}), do: Repo.get!(Task, task_id).slug

  # Texts are markdown per locale (%{"en" => ..., "ru" => ...}). A viewer gets the tournament's text
  # in their language, else its English text (a custom text is never swapped for a different
  # default), else the task's default in their language, else the task's English one.
  def description(%Tournament{description: texts} = tournament, _game \\ nil, locale \\ "en"),
    do: localized(texts, locale) || localized(task_texts(tournament, :description), locale) || ""

  def rules(%Tournament{rules: texts} = tournament, _game \\ nil, locale \\ "en"),
    do: localized(texts, locale) || localized(task_texts(tournament, :rules), locale) || ""

  @doc "The task's markdown spec for writing a bot, with its limits table."
  def task_description(%Task{spec: texts} = task, _game \\ nil, locale \\ "en") do
    locale = Texts.locale(locale)
    text = localized(texts, locale) || Texts.generic_task(locale)
    Texts.render_task(text, Task.limits(task, "ranked"), locale)
  end

  defp task_texts(%Tournament{task_id: task_id}, field) do
    case Repo.get(Task, task_id) do
      nil -> nil
      task -> Map.get(task, field)
    end
  end

  defp localized(texts, locale) when is_map(texts) do
    Enum.find_value([Texts.locale(locale), "en"], fn key ->
      case texts[key] do
        text when is_binary(text) and text != "" -> text
        _ -> nil
      end
    end)
  end

  defp localized(_texts, _locale), do: nil

  @doc """
  Lifecycle: `pending` -> `active` -> `finished`, or `canceled` from pending/active. Finished and
  canceled are stored and final; between pending and active the schedule decides (the hourly job
  stores the change). Only an active tournament takes bots and plays rounds.
  """
  def status(tournament, now \\ DateTime.utc_now())
  def status(%Tournament{state: state}, _now) when state in ["finished", "canceled"], do: state

  def status(%Tournament{} = tournament, now) do
    cond do
      DateTime.after?(tournament.opens_at, now) -> "pending"
      DateTime.after?(tournament.closes_at, now) -> "active"
      # Closed, the final is still to be queued by the hourly job.
      true -> "finished"
    end
  end

  @doc "Admin: open now (pending -> active)."
  def start_tournament(id, now \\ DateTime.utc_now()) do
    transition(id, ["pending"], fn tournament ->
      tournament |> Ecto.Changeset.change(opens_at: now, next_wave_at: now, state: "active") |> Repo.update!()
    end)
  end

  @doc "Admin: close now and play the final (active -> finished)."
  def finish_tournament(id, now \\ DateTime.utc_now()) do
    transition(id, ["active"], fn tournament ->
      tournament = tournament |> Ecto.Changeset.change(closes_at: now) |> Repo.update!()
      queue_final(tournament)
    end)
  end

  @doc "Admin: cancel (pending/active -> canceled). Matches still queued are dropped."
  def cancel_tournament(id) do
    transition(id, ["pending", "active"], fn tournament ->
      drop_pending_matches(tournament.id)
      tournament |> Ecto.Changeset.change(state: "canceled", next_wave_at: nil) |> Repo.update!()
    end)
  end

  @doc """
  Admin: start over. Every participant, bot version and match of the tournament is deleted; the
  tournament (title, schedule, texts) and its task stay. The state follows the schedule again.
  """
  def restart_tournament(id, now \\ DateTime.utc_now()) do
    with_tournament(id, fn tournament ->
      Oban.cancel_all_jobs(vibe_jobs(tournament.id))
      Repo.delete_all(from m in Match, where: m.tournament_id == ^tournament.id)
      Repo.delete_all(from e in Entry, where: e.tournament_id == ^tournament.id)
      Repo.delete_all(from s in Submission, where: s.tournament_id == ^tournament.id)

      tournament
      |> Ecto.Changeset.change(
        state: if(DateTime.after?(tournament.opens_at, now), do: "pending", else: "active"),
        wave: 0,
        last_round_at: nil,
        round_fingerprint: nil,
        next_wave_at: tournament.opens_at
      )
      |> Repo.update!()
    end)
  end

  @doc "Admin: delete the tournament with every participant, bot version and match."
  def delete_tournament(id) do
    with_tournament(id, fn tournament ->
      Oban.cancel_all_jobs(vibe_jobs(tournament.id))
      Repo.delete_all(from m in Match, where: m.tournament_id == ^tournament.id)
      Repo.delete_all(from e in Entry, where: e.tournament_id == ^tournament.id)
      Repo.delete_all(from s in Submission, where: s.tournament_id == ^tournament.id)
      Repo.delete!(tournament)
    end)
  end

  defp transition(id, from, fun) do
    with_tournament(id, fn tournament ->
      if status(tournament) in from, do: fun.(tournament), else: Repo.rollback(:invalid_transition)
    end)
  end

  defp vibe_jobs(tournament_id) do
    ids = from(m in Match, where: m.tournament_id == ^tournament_id, select: m.id)
    from(j in Oban.Job, where: j.queue == "vibe" and fragment("(?->>'match_id')::bigint", j.args) in subquery(ids))
  end

  defp drop_pending_matches(tournament_id) do
    pending = from(m in Match, where: m.tournament_id == ^tournament_id and m.status == "queued")

    Oban.cancel_all_jobs(
      from(j in vibe_jobs(tournament_id),
        where: fragment("(?->>'match_id')::bigint", j.args) in subquery(select(pending, [m], m.id))
      )
    )

    Repo.update_all(pending,
      set: [
        status: "infra_error",
        result: %{"error" => %{"code" => "canceled", "message" => "The tournament was canceled."}}
      ]
    )
  end

  @doc "Everything the tournament page shows; `user_id` is nil for guests."
  def page(%Tournament{} = tournament, user_id, locale \\ "en") do
    game = game_name(tournament)
    standings = standings(tournament.id)
    finals = standings(tournament.id, :final)

    %{
      tournament:
        tournament
        |> summary()
        |> Map.merge(%{
          status: status(tournament),
          game: game,
          game_title: game_title(game),
          description: description(tournament, game, locale),
          rules: rules(tournament, game, locale),
          task: task_description(Repo.get!(Task, tournament.task_id), game, locale),
          round: tournament.wave,
          last_round_at: tournament.last_round_at,
          round_running: round_running?(tournament.id),
          pending_changes: changed?(tournament.id),
          sandbox_limit: tournament.sandbox_limit
        }),
      stats: stats(tournament.id),
      standings: standings,
      final_standings: finals,
      matches: match_cards(tournament.id),
      me: user_id && player_state(tournament, user_id, if(finals == [], do: standings, else: finals))
    }
  end

  def page_stats(id), do: stats(id)

  defp stats(id) do
    count = fn query -> Repo.aggregate(query, :count) end

    %{
      entries: count.(from(e in Entry, where: e.tournament_id == ^id)),
      players: Repo.one(from(s in Submission, where: s.tournament_id == ^id, select: count(s.user_id, :distinct))),
      submissions: count.(from(s in Submission, where: s.tournament_id == ^id)),
      matches: count.(from(m in Match, where: m.tournament_id == ^id and m.mode == "ranked" and m.status == "completed"))
    }
  end

  @doc """
  Recent ranked results as series: the games one group played in one round (every map in every seat
  rotation), or one final. Each player gets the points summed over the series and the place of
  every game; every game keeps its replay.
  """
  def match_cards(id, limit \\ 12) do
    matches =
      Repo.all(
        from m in Match,
          where: m.tournament_id == ^id and m.mode == "ranked" and m.status == "completed",
          order_by: [desc: m.id],
          limit: 400,
          select: ^series_fields()
      )

    ids = matches |> Enum.flat_map(& &1.user_ids) |> Enum.reject(&is_nil/1) |> Enum.uniq()
    names = from(u in Codebattle.User, where: u.id in ^ids, select: {u.id, u.name}) |> Repo.all() |> Map.new()

    matches
    |> Enum.group_by(&series_key/1)
    |> Enum.map(fn {key, games} -> series_card(key, Enum.sort_by(games, & &1.id), names) end)
    |> Enum.sort_by(& &1.last_id, :desc)
    |> Enum.take(limit)
  end

  defp series_fields do
    [:id, :schedule_key, :user_ids, :submission_ids, :result, :spec, :status, :mode, :automatic, :updated_at]
  end

  @doc "The series a match belongs to (its group's games in its round, the final, or just itself)."
  def series(%Match{} = match) do
    base = from(m in Match, where: m.tournament_id == ^match.tournament_id, order_by: m.id, select: ^series_fields())

    query =
      case series_key(match) do
        "final" -> from(m in base, where: like(m.schedule_key, "final:%"))
        "match:" <> _ -> from(m in base, where: m.id == ^match.id)
        key -> from(m in base, where: m.schedule_key == ^key or like(m.schedule_key, ^"#{key}:%"))
      end

    games = Repo.all(query)
    ids = games |> Enum.flat_map(& &1.user_ids) |> Enum.reject(&is_nil/1) |> Enum.uniq()
    names = from(u in Codebattle.User, where: u.id in ^ids, select: {u.id, u.name}) |> Repo.all() |> Map.new()
    series_card(series_key(match), games, names)
  end

  # "round:group:map:rotation" (duplicate rounds), "final:rotation", or older "round:group".
  defp series_key(%{schedule_key: "final:" <> _}), do: "final"

  defp series_key(%{schedule_key: nil, id: id}), do: "match:#{id}"

  defp series_key(%{schedule_key: key, id: id}) do
    case String.split(key || "", ":") do
      [round, group | _] -> "#{round}:#{group}"
      _ -> "match:#{id}"
    end
  end

  defp series_card(key, games, names) do
    rows = Enum.flat_map(games, &game_rows(&1, names))

    players =
      rows
      |> Enum.group_by(& &1.who)
      |> Enum.map(fn {who, results} ->
        places = Enum.map(results, & &1.place)

        %{
          user_id: if(match?({:player, _}, who), do: elem(who, 1)),
          user_name: hd(results).name,
          bot: hd(results).bot,
          points: places |> Enum.reject(&is_nil/1) |> Enum.map(&(4 - &1)) |> Enum.sum(),
          wins: Enum.count(places, &(&1 == 1)),
          places: places,
          seats: Enum.map(results, & &1.seat)
        }
      end)
      |> Enum.sort_by(&{-&1.points, -&1.wins, &1.bot})

    {round, group} =
      case Enum.map(String.split(key, ":"), &Integer.parse/1) do
        [{round, ""}, {group, ""}] -> {round, group + 1}
        _ -> {nil, nil}
      end

    %{
      key: key,
      final: key == "final",
      round: round,
      group: group,
      mode: hd(games).mode,
      automatic: hd(games).automatic,
      finished_at: List.last(games).updated_at,
      last_id: List.last(games).id,
      games: Enum.map(games, &game_summary/1),
      players: players
    }
  end

  # Which map and which seat rotation a game of a series is, from its schedule key.
  defp game_summary(game) do
    {map, rotation} =
      case String.split(game.schedule_key || "", ":") do
        [_round, _group, map, rotation] -> {String.to_integer(map) + 1, String.to_integer(rotation)}
        ["final", rotation] -> {1, String.to_integer(rotation)}
        _ -> {nil, nil}
      end

    %{id: game.id, key: game.schedule_key, status: game.status, map: map, rotation: rotation}
  end

  # One row per seat of a game: who sat there and how they placed.
  defp game_rows(game, names) do
    # Only a finished game counts towards the series.
    placements =
      if Map.get(game, :status, "completed") == "completed",
        do: Map.new(get_in(game.result || %{}, ["result", "placements"]) || [], &{&1["seat"], &1}),
        else: %{}

    game
    |> lineup()
    |> Enum.with_index(1)
    |> Enum.map(fn {seat, number} ->
      placement = placements[number] || %{}
      {who, name, bot} = seat_owner(seat, names)
      %{who: who, name: name, bot: bot, game: game.id, seat: number, place: placement["place"], score: placement["score"]}
    end)
  end

  defp seat_owner({:player, user_id, _submission_id}, names), do: {{:player, user_id}, names[user_id], false}
  defp seat_owner({:bot, bot_id}, _names), do: {{:bot, bot_id}, bot_id, true}

  defp player_state(tournament, user_id, table) do
    entry = Repo.get_by(Entry, tournament_id: tournament.id, user_id: user_id)
    rank = Enum.find_index(table, &(&1.user_id == user_id))

    %{
      entered_submission_id: entry && entry.submission_id,
      rank: rank && rank + 1,
      points: if(rank, do: Enum.at(table, rank).points, else: 0),
      submissions: submission_rows(tournament.id, user_id, entry && entry.submission_id),
      runs: sandbox_runs(tournament.id, user_id)
    }
  end

  # The player's sandbox matches: the automatic check of each version and extra practice runs.
  defp sandbox_runs(tournament_id, user_id) do
    versions =
      from(s in Submission,
        where: s.tournament_id == ^tournament_id and s.user_id == ^user_id,
        select: {s.id, s.version}
      )
      |> Repo.all()
      |> Map.new()

    from(m in Match,
      where: m.tournament_id == ^tournament_id and m.owner_id == ^user_id and m.mode == "sandbox",
      order_by: [desc: m.id],
      limit: 50
    )
    |> Repo.all()
    |> Enum.map(&sandbox_run(&1, versions))
  end

  defp sandbox_run(match, versions) do
    validation = get_in(match.result || %{}, ["validation"]) || %{}
    mine = (match.result || %{}) |> get_in(["result", "placements"]) |> List.wrap() |> Enum.find(&(&1["seat"] == 1))

    %{
      id: match.id,
      version: versions[List.first(match.submission_ids)],
      kind: if(match.automatic, do: "check", else: "practice"),
      status: check_status(match, validation),
      error: validation["code"],
      line: validation["line"],
      turn: validation["turn"],
      place: mine && mine["place"],
      score: mine && mine["score"],
      replay: not is_nil(match.recording),
      at: match.inserted_at
    }
  end

  # Each version with the result of its automatic sandbox check.
  defp submission_rows(tournament_id, user_id, entered_id) do
    checks =
      from(m in Match,
        where: m.tournament_id == ^tournament_id and m.owner_id == ^user_id and m.automatic,
        select: {m.submission_ids, m}
      )
      |> Repo.all()
      |> Map.new(fn {[submission_id | _], match} -> {submission_id, match} end)

    from(s in Submission,
      where: s.tournament_id == ^tournament_id and s.user_id == ^user_id,
      order_by: [desc: s.version],
      select: %{id: s.id, version: s.version, inserted_at: s.inserted_at, source_code: s.source_code}
    )
    |> Repo.all()
    |> Enum.map(fn submission ->
      submission
      |> Map.merge(check_info(checks[submission.id]))
      |> Map.put(:entered, submission.id == entered_id)
    end)
  end

  defp check_info(nil), do: %{check_match_id: nil, check_status: "missing", check_error: nil, check_line: nil}

  defp check_info(match) do
    validation = get_in(match.result || %{}, ["validation"])

    %{
      check_match_id: match.id,
      check_status: check_status(match, validation),
      check_error: validation && validation["code"],
      check_line: validation && validation["line"]
    }
  end

  defp check_status(%{status: status}, _validation) when status in ["queued", "running"], do: status
  defp check_status(%{status: "infra_error"}, _validation), do: "infra_error"
  defp check_status(_match, %{"status" => "passed"}), do: "passed"
  defp check_status(_match, _validation), do: "failed"

  @doc "Admin: create a tournament from the page form."
  def admin_create(attrs) do
    with {:ok, opens_at} <- datetime(attrs["opens_at"]),
         {:ok, closes_at} <- datetime(attrs["closes_at"]),
         {:ok, tournament} <-
           create_tournament(
             attrs["title"],
             opens_at,
             closes_at,
             integer(attrs["interval_minutes"], 15),
             attrs["game"],
             integer(attrs["task_id"], nil)
           ) do
      update_tournament(tournament, Map.take(attrs, ["description", "rules", "sandbox_limit"]))
    end
  end

  @doc "Admin: the task's markdown spec, shared by every tournament that plays this task."
  def update_task_description(%Tournament{task_id: task_id}, texts) when is_map(texts) do
    if Tournament.valid_texts?(texts, 50_000),
      do: Task |> Repo.get!(task_id) |> Ecto.Changeset.change(spec: texts) |> Repo.update(),
      else: {:error, :invalid}
  end

  def update_task_description(_tournament, _text), do: {:error, :invalid}

  @doc "Admin: change the title, schedule and markdown texts."
  def update_tournament(%Tournament{} = tournament, attrs) do
    changeset = Tournament.admin_changeset(tournament, attrs)

    # Before the first wave, the schedule starts when the tournament opens.
    changeset =
      if tournament.wave == 0,
        do: Ecto.Changeset.put_change(changeset, :next_wave_at, Ecto.Changeset.get_field(changeset, :opens_at)),
        else: changeset

    Repo.update(changeset)
  end

  defp datetime(%DateTime{} = value), do: {:ok, value}

  defp datetime(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} -> {:ok, datetime}
      _ -> {:error, :invalid}
    end
  end

  defp datetime(_value), do: {:error, :invalid}

  defp integer(value, _default) when is_integer(value), do: value

  defp integer(value, default) when is_binary(value) do
    case Integer.parse(value) do
      {number, ""} -> number
      _ -> default
    end
  end

  defp integer(_value, default), do: default

  def list do
    Repo.all(from t in Tournament, order_by: [desc: t.opens_at], limit: 100)
  end

  def get(id), do: Repo.get(Tournament, id)

  @doc "The tournament to show off: the active one, else the next to open, else the latest; never a canceled one."
  def featured_tournament(tournaments \\ list(), now \\ DateTime.utc_now()) do
    visible = Enum.reject(tournaments, &(status(&1, now) == "canceled"))

    Enum.find(visible, &(status(&1, now) == "active")) ||
      visible
      |> Enum.filter(&(status(&1, now) == "pending"))
      |> Enum.min_by(& &1.opens_at, DateTime, fn -> nil end) ||
      List.first(visible)
  end

  @doc """
  The lobby's VibeBattle tab: open and upcoming tournaments (then the latest finished ones) as
  cards, the leaderboard of the featured tournament for the lobby's leaderboard slot and, when
  `user_id` has sent a bot to it, that player's numbers there for the profile card.
  """
  def lobby_data(user_id \\ nil) do
    now = DateTime.utc_now()
    tournaments = list()
    featured = featured_tournament(tournaments, now)
    order = %{"active" => 0, "pending" => 1, "finished" => 2}

    cards =
      tournaments
      |> Enum.reject(&(status(&1, now) == "canceled"))
      |> Enum.sort_by(&{order[status(&1, now)], &1.opens_at}, fn {a, x}, {b, y} ->
        if a == b, do: DateTime.compare(x, y) != :gt, else: a < b
      end)
      |> Enum.take(6)
      |> Enum.map(&lobby_card(&1, now))

    table =
      if featured do
        finals = standings(featured.id, :final)
        if finals == [], do: standings(featured.id), else: finals
      else
        []
      end

    %{
      tournaments: cards,
      featured: featured && lobby_card(featured, now),
      leaderboard: Enum.take(table, 10),
      me: featured && user_id && lobby_player(featured, user_id, table)
    }
  end

  # nil until the player has submitted a bot to the tournament.
  defp lobby_player(tournament, user_id, table) do
    versions =
      Repo.aggregate(from(s in Submission, where: s.tournament_id == ^tournament.id and s.user_id == ^user_id), :count)

    if versions > 0 do
      row = Enum.find(table, &(&1.user_id == user_id)) || %{points: 0, matches: 0, wins: 0}
      rank = Enum.find_index(table, &(&1.user_id == user_id))

      %{
        rank: rank && rank + 1,
        points: row.points,
        matches: row.matches,
        wins: row.wins,
        submissions: versions,
        entered_version: entered_version(tournament.id, user_id)
      }
    end
  end

  defp entered_version(tournament_id, user_id) do
    Repo.one(
      from e in Entry,
        join: s in Submission,
        on: e.submission_id == s.id,
        where: e.tournament_id == ^tournament_id and e.user_id == ^user_id,
        select: s.version
    )
  end

  defp lobby_card(tournament, now) do
    %{
      id: tournament.id,
      title: tournament.title,
      status: status(tournament, now),
      game_title: game_title(game_name(tournament)),
      players: stats(tournament.id).entries,
      round: tournament.wave,
      opens_at: tournament.opens_at,
      closes_at: tournament.closes_at
    }
  end

  def terminal?(match), do: match.status in @terminal

  @doc "A tournament plays `task_id` when given, else the task of the runner game `game_name`."
  def create_tournament(title, opens_at, closes_at, interval_minutes \\ 15, game_name \\ nil, task_id \\ nil) do
    task = find_task(game_name, task_id)

    if task != nil and is_binary(title) and String.length(title) in 1..100 and interval_minutes in 1..1440 and
         DateTime.before?(opens_at, closes_at) do
      opens_at = microsecond_precision(opens_at)

      Repo.insert(%Tournament{
        task_id: task.id,
        title: title,
        opens_at: opens_at,
        closes_at: microsecond_precision(closes_at),
        next_wave_at: opens_at,
        interval_minutes: interval_minutes
      })
    else
      {:error, :invalid}
    end
  end

  defp find_task(_game_name, task_id) when is_integer(task_id), do: Repo.get(Task, task_id)
  defp find_task(game_name, _task_id) when is_binary(game_name), do: task_by_slug(game_name)
  defp find_task(_game_name, _task_id), do: nil

  defp microsecond_precision(%DateTime{microsecond: {value, _precision}} = datetime),
    do: %{datetime | microsecond: {value, 6}}

  def describe(tournament, user_id, locale \\ nil) do
    locale = locale || user_locale(user_id)
    entry = Repo.get_by(Entry, tournament_id: tournament.id, user_id: user_id)
    task = Repo.get!(Task, tournament.task_id)

    game = game_name(tournament)

    tournament
    |> summary()
    |> Map.merge(%{
      game: game,
      game_title: game_title(game),
      description: description(tournament, game, locale),
      rules: rules(tournament, game, locale),
      task: task_description(task, game, locale),
      limits: Task.limits(task, "sandbox"),
      submission_id: entry && entry.submission_id
    })
  end

  defp user_locale(nil), do: "en"

  defp user_locale(user_id) do
    case Repo.get(Codebattle.User, user_id) do
      %{locale: locale} -> Texts.locale(locale)
      _ -> "en"
    end
  end

  def summary(tournament) do
    Map.take(tournament, [:id, :title, :task_id, :opens_at, :closes_at, :next_wave_at, :wave])
  end

  def submit(tournament_id, user_id, code, key) when is_binary(code) and is_binary(key) do
    with_tournament(tournament_id, fn tournament ->
      case Repo.get_by(Submission, tournament_id: tournament.id, user_id: user_id, request_key: key) do
        %Submission{source_code: ^code} = submission -> submission_result(submission)
        %Submission{} -> Repo.rollback(:conflict)
        nil -> persist_submission(tournament, user_id, code, key)
      end
    end)
  end

  def submit(_tournament, _user, _code, _key), do: {:error, :invalid}

  defp persist_submission(tournament, user_id, code, key) do
    task = Repo.get!(Task, tournament.task_id)
    ensure_open!(tournament)
    limits = Task.limits(task, "sandbox")

    if byte_size(code) > limits["max_source_bytes"] or byte_size(code) == 0 or
         not String.valid?(code) or String.contains?(code, <<0>>) or
         line_count(code) > limits["max_source_lines"] or
         byte_size(key) not in 1..100 do
      Repo.rollback(:invalid)
    end

    version =
      Repo.aggregate(
        from(s in Submission, where: s.tournament_id == ^tournament.id and s.user_id == ^user_id),
        :max,
        :version
      ) || 0

    submission =
      Repo.insert!(%Submission{
        tournament_id: tournament.id,
        user_id: user_id,
        request_key: key,
        source_code: code,
        version: version + 1
      })

    match = enqueue(tournament, task, "sandbox", [submission], %{automatic: true, owner_id: user_id})
    %{submission_id: submission.id, match_id: match.id, status: match.status, version: submission.version}
  end

  defp line_count(code) do
    endings = length(:binary.matches(code, "\n"))
    endings + if(String.ends_with?(code, "\n"), do: 0, else: 1)
  end

  defp submission_result(submission) do
    match =
      Repo.one!(
        from m in Match,
          where:
            m.owner_id == ^submission.user_id and m.automatic and
              m.submission_ids == ^[submission.id]
      )

    %{submission_id: submission.id, match_id: match.id, status: match.status, version: submission.version}
  end

  def practice(tournament_id, user_id, submission_id) do
    with_tournament(tournament_id, fn tournament ->
      ensure_open!(tournament)
      submission = owned_submission!(tournament, user_id, submission_id)

      sandbox =
        from(m in Match, where: m.owner_id == ^user_id and m.mode == "sandbox" and m.submission_ids == ^[submission_id])

      pending = Repo.one(from m in sandbox, where: m.status not in ^@terminal, limit: 1)
      failed_check = Repo.one(from m in sandbox, where: m.automatic and m.status == "infra_error", limit: 1)

      cond do
        pending -> pending
        # The automatic check never ran properly: run it again, it is what unlocks the version.
        failed_check -> requeue(failed_check)
        true -> enqueue(tournament, Repo.get!(Task, tournament.task_id), "sandbox", [submission], %{owner_id: user_id})
      end
    end)
  end

  defp requeue(match) do
    match =
      match
      |> Ecto.Changeset.change(status: "queued", started_at: nil, result: nil, recording: nil)
      |> Repo.update!()

    Oban.insert!(Worker.new(%{match_id: match.id}, priority: 0))
    match
  end

  def enter(tournament_id, user_id, submission_id) do
    with_tournament(tournament_id, fn tournament ->
      ensure_open!(tournament)
      submission = owned_submission!(tournament, user_id, submission_id)

      if !Repo.exists?(
           from m in Match,
             where:
               m.owner_id == ^user_id and m.automatic and
                 m.submission_ids == ^[submission.id] and m.status == "completed" and
                 fragment("?->'validation'->>'status' = 'passed'", m.result)
         ) do
        Repo.rollback(:validation_required)
      end

      Repo.insert!(%Entry{tournament_id: tournament.id, user_id: user_id, submission_id: submission.id},
        on_conflict: [set: [submission_id: submission.id]],
        conflict_target: [:tournament_id, :user_id]
      )

      %{submission_id: submission.id}
    end)
  end

  defp owned_submission!(tournament, user_id, submission_id) do
    Repo.get_by(Submission, id: submission_id, tournament_id: tournament.id, user_id: user_id) ||
      Repo.rollback(:not_found)
  end

  defp ensure_open!(tournament) do
    if status(tournament) != "active", do: Repo.rollback(:closed)
  end

  defp with_tournament(id, fun) do
    Repo.transaction(fn ->
      case Repo.one(from t in Tournament, where: t.id == ^id, lock: "FOR UPDATE") do
        nil -> Repo.rollback(:not_found)
        tournament -> fun.(tournament)
      end
    end)
  end

  def visible_match(id, user_id) do
    Repo.one(
      from m in Match,
        where:
          m.id == ^id and
            (m.owner_id == ^(user_id || -1) or (m.mode == "ranked" and m.status == "completed"))
    )
  end

  def recent_matches(id) do
    Repo.all(
      from m in Match,
        where: m.tournament_id == ^id and m.mode == "ranked" and m.status == "completed",
        order_by: [desc: m.id],
        limit: 30,
        select: %{id: m.id, schedule_key: m.schedule_key}
    )
  end

  def match_status(match) do
    match |> Map.take([:id, :tournament_id, :mode, :status]) |> Map.put(:result, match.result)
  end

  def standings(tournament_id, stage \\ :qualifying) do
    query =
      from m in Match,
        where:
          m.tournament_id == ^tournament_id and m.mode == "ranked" and
            m.status == "completed",
        select: {m.user_ids, m.result}

    query =
      if stage == :final,
        do: from(m in query, where: like(m.schedule_key, "final:%")),
        else: from(m in query, where: not like(m.schedule_key, "final:%"))

    rows = Repo.all(query)

    # 3 / 2 / 1 / 0 points for places 1-4, plus matches played and wins.
    totals =
      Enum.reduce(rows, %{}, fn {users, result}, totals ->
        Enum.reduce(get_in(result, ["result", "placements"]) || [], totals, &add_placement(&2, users, &1))
      end)

    names =
      from(u in Codebattle.User, where: u.id in ^Map.keys(totals), select: {u.id, u.name}) |> Repo.all() |> Map.new()

    totals
    |> Enum.sort_by(fn {user, {points, _matches, wins}} -> {-points, -wins, user} end)
    |> Enum.map(fn {user, {points, matches, wins}} ->
      %{user_id: user, user_name: names[user], points: points, matches: matches, wins: wins}
    end)
  end

  defp add_placement(totals, users, %{"seat" => seat, "place" => place}) do
    case Enum.at(users, seat - 1) do
      # A built-in bot filled this seat: it takes the place but scores for nobody.
      nil ->
        totals

      user ->
        win = if place == 1, do: 1, else: 0

        Map.update(totals, user, {4 - place, 1, win}, fn {points, matches, wins} ->
          {points + 4 - place, matches + 1, wins + win}
        end)
    end
  end

  # Rounds: every entered player plays once, in groups of up to four; built-in bots fill the empty
  # seats, so a round runs with any number of players. Admins start rounds by hand; the hourly
  # job starts one when the entered versions changed since the last round. After closing, a final.

  @doc "Starts a round now (admin button). Errors: :not_live, :round_running, :no_entries."
  def run_round(tournament_id, now \\ DateTime.utc_now()) do
    with_tournament(tournament_id, fn tournament ->
      cond do
        status(tournament, now) != "active" -> Repo.rollback(:not_live)
        round_running?(tournament.id) -> Repo.rollback(:round_running)
        entries(tournament) == [] -> Repo.rollback(:no_entries)
        true -> queue_round(tournament, now)
      end
    end)
  end

  @doc "Hourly job: moves pending/active tournaments along the schedule, plays changed rounds and due finals."
  def run_scheduled(now \\ DateTime.utc_now()) do
    for tournament <- Repo.all(from t in Tournament, where: t.state in ["pending", "active"]) do
      advance(tournament, status(tournament, now), now)
    end
  end

  defp advance(tournament, "active", now) do
    if tournament.state != "active", do: Repo.update!(Ecto.Changeset.change(tournament, state: "active"))
    if changed?(tournament.id), do: run_round(tournament.id, now)
  end

  defp advance(tournament, "finished", _now), do: finalize(tournament.id)
  defp advance(_tournament, "pending", _now), do: :ok

  @doc "Whether the entered versions differ from the ones the last round used."
  def changed?(tournament_id) do
    tournament = Repo.get!(Tournament, tournament_id)
    entries = entries(tournament)
    entries != [] and fingerprint(entries) != tournament.round_fingerprint
  end

  defp round_running?(id) do
    Repo.exists?(from m in Match, where: m.tournament_id == ^id and m.mode == "ranked" and m.status not in ^@terminal)
  end

  defp fingerprint(entries) do
    entries
    |> Enum.map(&"#{&1.user_id}:#{&1.id}")
    |> Enum.sort()
    |> Enum.join(",")
    |> then(&Base.encode16(:crypto.hash(:sha256, &1), case: :lower))
  end

  # Duplicate format: every group of a round plays the same maps (seeds), and each map once per
  # rotation of the seats, so every player starts from every position on every map. Luck of the
  # map and of the starting spot cancels out; the strategy and the interaction stay.
  @seeds_per_round 2

  def seeds_per_round, do: @seeds_per_round

  defp queue_round(tournament, now) do
    round = tournament.wave + 1
    task = Repo.get!(Task, tournament.task_id)
    entries = entries(tournament)
    groups = entries |> Enum.sort_by(&:erlang.phash2({round, &1.user_id})) |> balanced_groups()
    seeds = for _ <- 1..@seeds_per_round, do: random_seed()

    count =
      for {players, group} <- Enum.with_index(groups),
          {seed, map} <- Enum.with_index(seeds),
          {lineup, rotation} <- Enum.with_index(rotations(players)),
          reduce: 0 do
        count ->
          enqueue(tournament, task, "ranked", lineup, %{schedule_key: "#{round}:#{group}:#{map}:#{rotation}"}, seed)
          count + 1
      end

    Repo.update!(
      Ecto.Changeset.change(tournament, wave: round, last_round_at: now, round_fingerprint: fingerprint(entries))
    )

    %{round: round, matches: count, groups: length(groups)}
  end

  # As few groups of at most four as possible, sizes within one of each other: 5 players play 3 + 2,
  # 9 play 3 + 3 + 3, never 4 + 1 with someone alone among bots. Groups reshuffle every round.
  defp balanced_groups(players) do
    count = div(length(players) + 3, 4)
    {base, extra} = {div(length(players), count), rem(length(players), count)}

    {groups, []} =
      Enum.map_reduce(0..(count - 1), players, fn index, rest ->
        Enum.split(rest, if(index < extra, do: base + 1, else: base))
      end)

    groups
  end

  # The four cyclic rotations of a group's seats; empty seats (nil) go to built-in bots.
  defp rotations(players) do
    seats = players ++ List.duplicate(nil, 4 - length(players))
    for shift <- 0..3, do: Enum.drop(seats, shift) ++ Enum.take(seats, shift)
  end

  defp random_seed, do: to_string(:rand.uniform(9_000_000_000))

  @doc """
  Who sits where in a match, seats 1-4: `{:player, user_id, submission_id}` or `{:bot, bot_id}`.
  Empty seats (nil, or past the end of the list in older matches) take the built-in bots in order,
  so the worker and the result cards always agree.
  """
  def lineup(%{user_ids: user_ids, submission_ids: submission_ids, spec: spec}) do
    # The bots were fixed in the spec when the match was queued; older specs look the game up.
    bots =
      case spec["builtins"] do
        [_ | _] = bots -> bots
        _ -> builtins(get_in(spec, ["game", "name"]))
      end

    {seats, _bot} =
      Enum.map_reduce(1..4, 0, fn seat, bot ->
        case {Enum.at(user_ids, seat - 1), Enum.at(submission_ids || [], seat - 1)} do
          {nil, _} -> {{:bot, Enum.at(bots, rem(bot, length(bots)))}, bot + 1}
          {user_id, submission_id} -> {{:player, user_id, submission_id}, bot}
        end
      end)

    seats
  end

  defp finalize(tournament_id) do
    with_tournament(tournament_id, fn tournament ->
      if not round_running?(tournament.id), do: queue_final(tournament)
      :ok
    end)
  end

  defp entries(tournament) do
    Repo.all(
      from e in Entry,
        join: s in Submission,
        on: e.submission_id == s.id,
        where: e.tournament_id == ^tournament.id,
        select: s
    )
  end

  defp queue_final(tournament) do
    selected = Map.new(entries(tournament), &{&1.user_id, &1})
    ranked = Enum.map(standings(tournament.id), & &1.user_id)

    finalists =
      (ranked ++ Enum.sort(Map.keys(selected))) |> Enum.uniq() |> Enum.take(4) |> Enum.map(&Map.fetch!(selected, &1))

    if finalists != [] do
      task = Repo.get!(Task, tournament.task_id)
      seed = random_seed()

      finalists
      |> rotations()
      |> Enum.with_index()
      |> Enum.each(fn {lineup, rotation} ->
        enqueue(tournament, task, "ranked", lineup, %{schedule_key: "final:#{rotation}"}, seed)
      end)
    end

    Repo.update!(Ecto.Changeset.change(tournament, next_wave_at: nil, state: "finished"))
  end

  defp enqueue(tournament, task, mode, submissions, attrs, seed \\ nil) do
    spec = %{
      # The runner wants a task version; a task is edited in place, so it is always 1.
      "task" => %{"id" => to_string(task.id), "version" => 1},
      "mode" => mode,
      "game" => %{"name" => task.slug, "rules_version" => 1, "engine_version" => task.engine_version},
      # Ours, not the runner's (the worker drops it): who fills empty seats, fixed when queued.
      "builtins" => task.builtins,
      "scenario" => scenario(mode, seed),
      "runner_profile" => "python-isolated-v1",
      "limits" => Task.limits(task, mode)
    }

    match =
      Repo.insert!(
        struct!(
          Match,
          Map.merge(attrs, %{
            tournament_id: tournament.id,
            mode: mode,
            spec: spec,
            # nil marks a seat for a built-in bot (see lineup/1).
            submission_ids: Enum.map(submissions, &(&1 && &1.id)),
            user_ids: Enum.map(submissions, &(&1 && &1.user_id))
          })
        )
      )

    Oban.insert!(Worker.new(%{match_id: match.id}, priority: if(match.automatic, do: 0, else: 2)))
    match
  end

  defp scenario("sandbox", _seed), do: %{"key" => "sandbox_reference", "seed" => "137", "max_turns" => 60}

  defp scenario("ranked", seed),
    do: %{"key" => "ranked", "seed" => seed || to_string(:rand.uniform(9_000_000_000)), "max_turns" => 60}
end
