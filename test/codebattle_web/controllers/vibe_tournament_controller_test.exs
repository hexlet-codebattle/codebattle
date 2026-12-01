defmodule CodebattleWeb.VibeTournamentControllerTest do
  use CodebattleWeb.ConnCase, async: true

  import Inertia.Testing

  alias Codebattle.Vibe.Context
  alias Codebattle.Vibe.Match

  defp landing(conn), do: conn |> get("/vibebattle") |> inertia_props() |> Jason.encode!() |> Jason.decode!()

  test "landing features the open tournament with its standings", %{conn: conn} do
    now = DateTime.utc_now()
    {:ok, _past} = Context.create_tournament("Past", DateTime.add(now, -7200), DateTime.add(now, -3600), 15, "depot_dash")
    {:ok, open} = Context.create_tournament("Open", DateTime.add(now, -60), DateTime.add(now, 3600), 15, "depot_dash")
    {:ok, _next} = Context.create_tournament("Next", DateTime.add(now, 3600), DateTime.add(now, 7200), 15, "depot_dash")

    props = landing(conn)

    assert %{"tournament" => %{"id" => id}, "stage" => "qualifying", "standings" => [], "matches" => []} =
             props["featured"]

    assert id == open.id
    assert length(props["tournaments"]) == 3
    refute Map.has_key?(props, "local")
  end

  test "landing falls back to the next upcoming tournament, then to none", %{conn: conn} do
    assert conn |> landing() |> Map.fetch!("featured") == nil

    now = DateTime.utc_now()
    {:ok, _later} = Context.create_tournament("Later", DateTime.add(now, 7200), DateTime.add(now, 9000), 15, "depot_dash")
    {:ok, soon} = Context.create_tournament("Soon", DateTime.add(now, 600), DateTime.add(now, 3600), 15, "depot_dash")

    assert conn |> landing() |> get_in(["featured", "tournament", "id"]) == soon.id
  end

  test "a snake replay page gets the game, engine and player names", %{conn: conn} do
    now = DateTime.utc_now()
    {:ok, tournament} = Context.create_tournament("Snakes", DateTime.add(now, -60), DateTime.add(now, 60), 15, "snakes")
    [first, second, third, fourth] = for name <- ~w(alpha beta gamma delta), do: insert(:user, name: name)

    match =
      Codebattle.Repo.insert!(%Match{
        tournament_id: tournament.id,
        mode: "ranked",
        status: "completed",
        spec: %{"game" => %{"name" => "snakes", "engine_version" => "snakes-v1"}},
        recording: <<"VIBE", 2, 2, 0::64, 0>>,
        submission_ids: [],
        user_ids: [first.id, second.id, third.id, fourth.id]
      })

    props = conn |> get("/vibe/matches/#{match.id}") |> inertia_props()
    assert props["game"] == "snakes"
    assert props["engine"] == "snakes-v1"
    assert props["players"] == ~w(alpha beta gamma delta)
    assert props["tournament_id"] == tournament.id
  end

  describe "tournament page" do
    setup do
      now = DateTime.utc_now()

      {:ok, tournament} =
        Context.create_tournament("Snakes", DateTime.add(now, -60), DateTime.add(now, 3600), 15, "snakes")

      players = for name <- ~w(alpha beta gamma delta), do: insert(:user, name: name)

      tournament = tournament |> Ecto.Changeset.change(wave: 1) |> Codebattle.Repo.update!()

      ranked = fn placements, rotation ->
        Codebattle.Repo.insert!(%Match{
          tournament_id: tournament.id,
          mode: "ranked",
          status: "completed",
          spec: %{"game" => %{"name" => "snakes"}},
          result: %{"result" => %{"placements" => placements}},
          recording: <<"VIBE", 2, 2, 0::64, 0>>,
          submission_ids: [],
          user_ids: Enum.map(players, & &1.id),
          schedule_key: "1:0:0:#{rotation}"
        })
      end

      places = fn order ->
        order
        |> Enum.with_index(1)
        |> Enum.map(fn {seat, place} -> %{"seat" => seat, "place" => place, "score" => 10 - place} end)
      end

      ranked.(places.([3, 1, 2, 4]), 0)
      ranked.(places.([3, 2, 1, 4]), 1)
      %{tournament: tournament, players: players}
    end

    test "shows the game, texts, stats, leaderboard and match results", %{conn: conn} = context do
      props =
        conn |> get("/vibe/tournaments/#{context.tournament.id}") |> inertia_props() |> Jason.encode!() |> Jason.decode!()

      assert %{"status" => "active", "game" => "snakes", "game_title" => "Snake Arena"} = props["tournament"]
      assert props["tournament"]["rules"] =~ "## Crashes"
      assert props["tournament"]["description"] =~ "**Snake Arena**"
      # The task spec is built from the real limits.
      assert props["tournament"]["task"] =~ "## Observation"
      assert props["tournament"]["task"] =~ "1024 lines, 64 KiB"
      assert props["tournament"]["task"] =~ "150 ms"
      assert props["stats"]["matches"] == 2
      assert props["me"] == nil
      assert props["can_manage"] == false
      assert props["texts"] == nil

      [leader | _] = props["standings"]
      assert %{"user_name" => "gamma", "points" => 1024, "rounds" => 1, "matches" => 2, "wins" => 2} = leader
      assert %{"number" => 1, "groups" => [latest]} = props["round_view"]
      assert [%{"user_name" => "gamma", "places" => [1, 1], "place" => 1} | _] = latest["players"]
      assert props["round_history"] == nil
    end

    test "round selection returns only the round props on a partial visit", %{conn: conn, tournament: tournament} do
      path = "/vibe/tournaments/#{tournament.id}"
      initial = get(conn, path)

      props =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", initial.private.inertia_version)
        |> put_req_header("x-inertia-partial-component", "VibeTournament")
        |> put_req_header("x-inertia-partial-data", "round_view,round_history")
        |> get(path <> "?history=1&round=1")
        |> inertia_props()

      assert %{"round_view" => %{number: 1}, "round_history" => [%{number: 1}]} = props
      refute Map.has_key?(props, "standings")
      refute Map.has_key?(props, "tournament")
    end

    test "texts follow the viewer's language, all four of them", %{conn: conn} = context do
      russian = insert(:user, locale: "ru")
      props = conn |> log_in_user(russian) |> get("/vibe/tournaments/#{context.tournament.id}") |> inertia_props()
      assert props["tournament"].rules =~ "## Столкновения"
      assert props["tournament"].task =~ "1024 строк, 64 KiB"
      assert props["tournament"].description =~ "битва змеек"

      for {locale, marker} <- [{"es", "## Choques"}, {"zh", "## 碰撞"}, {"en", "## Crashes"}] do
        assert Context.rules(context.tournament, "snakes", locale) =~ marker

        assert Context.task_description(
                 Codebattle.Repo.get!(Codebattle.Vibe.Task, context.tournament.task_id),
                 "snakes",
                 locale
               ) =~ "1024"
      end
    end

    test "shows the signed-in player's versions, checks and rank", %{conn: conn} = context do
      [alpha | _] = context.players
      source = "def decide(observation):\n    return {'move': 'north'}"
      {:ok, first} = Context.submit(context.tournament.id, alpha.id, source, "v1")
      {:ok, _second} = Context.submit(context.tournament.id, alpha.id, source <> "\n", "v2")

      Match
      |> Codebattle.Repo.get!(first.match_id)
      |> Ecto.Changeset.change(status: "completed", result: %{"validation" => %{"status" => "passed"}})
      |> Codebattle.Repo.update!()

      {:ok, _} = Context.enter(context.tournament.id, alpha.id, first.submission_id)

      me =
        conn
        |> log_in_user(alpha)
        |> get("/vibe/tournaments/#{context.tournament.id}")
        |> inertia_props()
        |> Map.fetch!("me")

      assert me.rank == 2
      assert me.points == 1023
      assert me.entered_submission_id == first.submission_id

      assert [%{version: 2, check_status: "queued", entered: false}, %{version: 1, check_status: "passed", entered: true}] =
               me.submissions
    end

    test "admins edit the schedule and markdown texts; others cannot", %{conn: conn} = context do
      id = context.tournament.id

      body = %{
        "title" => "Snake Cup",
        "description" => %{"en" => "# Hello", "ru" => "# Привет"},
        "rules" => %{"en" => ""},
        "interval_minutes" => 5,
        "task" => %{"en" => "## Write `decide`"}
      }

      assert conn
             |> log_in_user(hd(context.players))
             |> patch("/api/v1/vibe/tournaments/#{id}", body)
             |> json_response(403)

      admin = insert(:admin)
      assert conn |> log_in_user(admin) |> patch("/api/v1/vibe/tournaments/#{id}", body) |> json_response(200)
      tournament = Context.get(id)
      assert tournament.title == "Snake Cup"
      assert tournament.description == %{"en" => "# Hello", "ru" => "# Привет"}
      assert Context.description(tournament, "snakes", "ru") == "# Привет"
      # No Spanish text from the admin: their English one, not the game default.
      assert Context.description(tournament, "snakes", "es") == "# Hello"
      assert tournament.interval_minutes == 5
      task = Codebattle.Repo.get!(Codebattle.Vibe.Task, tournament.task_id)
      assert Context.task_description(task, "snakes", "zh") == "## Write `decide`"
      assert Context.describe(tournament, admin.id).task == "## Write `decide`"
      # Cleared rules fall back to the game's default text.
      assert Context.rules(tournament, "snakes") =~ "## Crashes"

      bad = %{"opens_at" => "2030-01-02T00:00:00Z", "closes_at" => "2030-01-01T00:00:00Z"}

      assert %{"errors" => %{"closes_at" => [_]}} =
               conn |> log_in_user(admin) |> patch("/api/v1/vibe/tournaments/#{id}", bad) |> json_response(422)

      props = conn |> log_in_user(admin) |> get("/vibe/tournaments/#{id}") |> inertia_props()
      assert props["can_manage"]
      assert props["texts"]["description"] == %{"en" => "# Hello", "ru" => "# Привет"}
    end

    test "admins create tournaments for any game", %{conn: conn} do
      body = %{
        "title" => "Spring Snakes",
        "game" => "snakes",
        "opens_at" => "2030-03-01T10:00:00Z",
        "closes_at" => "2030-03-15T10:00:00Z",
        "interval_minutes" => "30",
        "description" => %{"en" => "Spring cup"}
      }

      assert %{"tournament" => %{"id" => id}} =
               conn |> log_in_user(insert(:admin)) |> post("/api/v1/vibe/tournaments", body) |> json_response(201)

      tournament = Context.get(id)
      assert Context.game_name(tournament) == "snakes"
      assert tournament.description == %{"en" => "Spring cup"}
      assert is_nil(tournament.rules)
      assert Context.rules(tournament, "snakes", "en") =~ "## Crashes"
      assert Context.status(tournament) == "pending"
    end

    test "admins start a round; players pick their playing version and see their code and runs",
         %{conn: conn} = context do
      id = context.tournament.id
      [alpha | _] = context.players
      source = "def decide(observation):\n    return {'move': 'north'}"
      {:ok, v1} = Context.submit(id, alpha.id, source, "v1")
      {:ok, v2} = Context.submit(id, alpha.id, source <> "\n", "v2")

      for check <- [v1.match_id, v2.match_id] do
        Match
        |> Codebattle.Repo.get!(check)
        |> Ecto.Changeset.change(status: "completed", result: %{"validation" => %{"status" => "passed"}})
        |> Codebattle.Repo.update!()
      end

      player = log_in_user(conn, alpha)

      assert %{"submission_id" => v1_id} =
               player
               |> post("/api/v1/vibe/tournaments/#{id}/entry", %{submission_id: v1.submission_id})
               |> json_response(200)

      assert v1_id == v1.submission_id

      assert player
             |> post("/api/v1/vibe/tournaments/#{id}/entry", %{submission_id: v2.submission_id})
             |> json_response(200)

      me = player |> get("/vibe/tournaments/#{id}") |> inertia_props() |> Map.fetch!("me")
      assert me.entered_submission_id == v2.submission_id
      assert [%{version: 2, entered: true, source_code: code}, %{version: 1, entered: false}] = me.submissions
      assert code =~ "def decide"
      assert [%{kind: "check", status: "passed", version: 2}, %{kind: "check", version: 1}] = me.runs

      # Only admins start rounds.
      assert player |> post("/api/v1/vibe/tournaments/#{id}/rounds") |> json_response(403)
      admin = log_in_user(conn, insert(:admin))

      assert %{"round" => 2, "matches" => 8, "groups" => 1} =
               admin |> post("/api/v1/vibe/tournaments/#{id}/rounds") |> json_response(201)

      assert %{"errors" => %{"base" => ["a round is still being played"]}} =
               admin |> post("/api/v1/vibe/tournaments/#{id}/rounds") |> json_response(409)
    end
  end

  test "a round page shows the whole series: every game, the result and what can be opened", %{conn: conn} do
    now = DateTime.utc_now()
    {:ok, tournament} = Context.create_tournament("Snakes", DateTime.add(now, -60), DateTime.add(now, 60), 15, "snakes")
    [me, rival] = for name <- ~w(me rival), do: insert(:user, name: name)

    games =
      for map <- 0..1, rotation <- 0..3 do
        seats = Enum.drop([me.id, rival.id, nil, nil], rotation) ++ Enum.take([me.id, rival.id, nil, nil], rotation)
        mine = Enum.find_index(seats, &(&1 == me.id)) + 1

        Codebattle.Repo.insert!(%Match{
          tournament_id: tournament.id,
          mode: "ranked",
          status: if(map == 1 and rotation == 3, do: "running", else: "completed"),
          spec: %{"game" => %{"name" => "snakes", "engine_version" => "snakes-v1"}},
          result: %{"result" => %{"placements" => [%{"seat" => mine, "place" => 1}]}},
          recording: <<"VIBE", 2, 2, 0::64, 0>>,
          submission_ids: Enum.map(seats, &(&1 && 1)),
          user_ids: seats,
          schedule_key: "3:0:#{map}:#{rotation}"
        })
      end

    props = conn |> log_in_user(me) |> get("/vibe/matches/#{hd(games).id}") |> inertia_props()
    series = props["series"]
    assert %{round: 3, group: 1, final: false} = series
    assert length(series.games) == 8
    assert [%{map: 1, rotation: 0, open: true} | _] = series.games
    assert %{status: "running", open: false} = List.last(series.games)
    [leader | _] = series.players
    assert %{user_name: "me", place: 1, wins: 7} = leader
    assert props["tournament"] == %{id: tournament.id, title: "Snakes"}
  end

  describe "lifecycle" do
    setup do
      now = DateTime.utc_now()

      {:ok, tournament} =
        Context.create_tournament("Life", DateTime.add(now, 3600), DateTime.add(now, 7200), 15, "snakes")

      %{tournament: tournament, admin: insert(:admin)}
    end

    defp act(conn, user, id, action),
      do: conn |> log_in_user(user) |> post("/api/v1/vibe/tournaments/#{id}/lifecycle/#{action}")

    test "pending -> active -> finished, with invalid moves refused", %{conn: conn, tournament: t, admin: admin} do
      assert Context.status(t) == "pending"
      assert conn |> act(insert(:user), t.id, "start") |> json_response(403)
      assert %{"errors" => _} = conn |> act(admin, t.id, "finish") |> json_response(409)

      assert %{"state" => "active"} = conn |> act(admin, t.id, "start") |> json_response(200)
      assert %{"state" => "finished"} = conn |> act(admin, t.id, "finish") |> json_response(200)
      assert Context.get(t.id).state == "finished"
      assert conn |> act(admin, t.id, "cancel") |> json_response(409)
    end

    test "a canceled tournament takes no bots", %{conn: conn, tournament: t, admin: admin} do
      {:ok, _} = Context.start_tournament(t.id)
      assert %{"state" => "canceled"} = conn |> act(admin, t.id, "cancel") |> json_response(200)
      assert {:error, :closed} = Context.submit(t.id, insert(:user).id, "def decide(o):\n    return {}", "k")
      assert {:error, :not_live} = Context.run_round(t.id)
    end

    test "restart deletes players, versions and matches but keeps the tournament and task",
         %{conn: conn, tournament: t, admin: admin} do
      import Ecto.Query

      {:ok, _} = Context.start_tournament(t.id)
      user = insert(:user)
      {:ok, %{submission_id: id, match_id: check}} = Context.submit(t.id, user.id, "def decide(o):\n    return {}", "k")

      Match
      |> Codebattle.Repo.get!(check)
      |> Ecto.Changeset.change(status: "completed", result: %{"validation" => %{"status" => "passed"}})
      |> Codebattle.Repo.update!()

      {:ok, _} = Context.enter(t.id, user.id, id)
      {:ok, _} = Context.run_round(t.id)
      task_id = Context.get(t.id).task_id

      assert %{"state" => "active"} = conn |> act(admin, t.id, "restart") |> json_response(200)

      for schema <- [Match, Codebattle.Vibe.Entry, Codebattle.Vibe.Submission] do
        assert Codebattle.Repo.aggregate(from(r in schema, where: r.tournament_id == ^t.id), :count) == 0
      end

      restarted = Context.get(t.id)
      assert %{title: "Life", task_id: ^task_id, wave: 0, round_fingerprint: nil} = restarted
      assert Context.standings(t.id) == []
    end
  end

  describe "link previews" do
    test "VibeBattle pages carry their own Open Graph title, description and card", %{conn: conn} do
      now = DateTime.utc_now()
      {:ok, t} = Context.create_tournament("Snake Cup", DateTime.add(now, -60), DateTime.add(now, 3600), 15, "snakes")

      landing = conn |> get("/vibebattle") |> html_response(200)

      assert landing =~ ~s(property="og:image" content="http://localhost:4000/vibebattle/image") or
               landing =~ "/vibebattle/image"

      assert landing =~ "VibeBattle"

      page = conn |> get("/vibe/tournaments/#{t.id}") |> html_response(200)
      assert page =~ "Snake Cup · VibeBattle"
      assert page =~ "/vibe/tournaments/#{t.id}/image"
      assert page =~ "Snake Arena"

      list = conn |> get("/vibe/tournaments") |> html_response(200)
      assert list =~ "/vibebattle/image"

      assert conn |> get("/vibebattle/image") |> response(200)
      card = conn |> get("/vibe/tournaments/#{t.id}/image") |> response(200)
      assert card =~ "Snake Cup" or byte_size(card) > 1000
      assert conn |> get("/vibe/tournaments/999999/image") |> response(404)
    end
  end

  test "the lobby's VibeBattle tab lists tournaments and the featured leaderboard", %{conn: conn} do
    now = DateTime.utc_now()
    {:ok, t} = Context.create_tournament("Snake Cup", DateTime.add(now, -60), DateTime.add(now, 3600), 15, "snakes")
    {:ok, canceled} = Context.create_tournament("Gone", DateTime.add(now, -60), DateTime.add(now, 3600), 15, "snakes")
    {:ok, _} = Context.cancel_tournament(canceled.id)

    {:ok, upcoming} = Context.create_tournament("Later", DateTime.add(now, 3600), DateTime.add(now, 7200), 15, "snakes")

    vibe = conn |> log_in_user(insert(:user)) |> get("/") |> inertia_props() |> Map.fetch!("vibe")
    assert %{id: id, title: "Snake Cup", status: "active", game_title: "Snake Arena", players: 0} = vibe.featured
    assert id == t.id
    # Active first, then upcoming; canceled ones never.
    assert Enum.map(vibe.tournaments, & &1.id) == [t.id, upcoming.id]
    assert vibe.leaderboard == []
  end
end
