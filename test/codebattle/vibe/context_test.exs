defmodule Codebattle.Vibe.ContextTest do
  use Codebattle.DataCase, async: true

  import Ecto.Query

  alias Codebattle.Vibe.Context
  alias Codebattle.Vibe.Match
  alias Codebattle.Vibe.Round

  test "creates one private sandbox per immutable submission and requires a pass for entry" do
    user = insert(:user)
    spectator = insert(:user)
    now = DateTime.utc_now()

    {:ok, tournament} =
      Context.create_tournament("Depot Dash", DateTime.add(now, -60), DateTime.add(now, 60), 15, "depot_dash")

    source = "def decide(observation):\n    return {'move': 'wait'}"

    assert {:ok, first} = Context.submit(tournament.id, user.id, source, "first")
    assert {:ok, ^first} = Context.submit(tournament.id, user.id, source, "first")
    assert {:error, :conflict} = Context.submit(tournament.id, user.id, source <> "\n", "first")
    assert Context.visible_match(first.match_id, user.id).automatic
    assert is_nil(Context.visible_match(first.match_id, spectator.id))
    assert {:error, :validation_required} = Context.enter(tournament.id, user.id, first.submission_id)

    match = Repo.get!(Match, first.match_id)
    match |> change(status: "completed", result: %{"validation" => %{"status" => "passed"}}) |> Repo.update!()
    assert {:ok, %{submission_id: id}} = Context.enter(tournament.id, user.id, first.submission_id)
    assert id == first.submission_id
  end

  test "a Snake Arena tournament sends the snakes engine and its reference bots" do
    user = insert(:user)
    now = DateTime.utc_now()
    {:ok, tournament} = Context.create_tournament("Snakes", DateTime.add(now, -60), DateTime.add(now, 60), 15, "snakes")
    source = "def decide(observation):\n    return {'move': 'straight'}"

    assert {:ok, %{match_id: match_id}} = Context.submit(tournament.id, user.id, source, "first")
    spec = Repo.get!(Match, match_id).spec
    assert spec["game"] == %{"name" => "snakes", "rules_version" => 1, "engine_version" => "snakes-v1"}
    assert spec["scenario"]["max_turns"] == 60
    assert Context.builtins("snakes") == ~w(apple-chaser-v1 space-keeper-v1 hunter-v1)

    assert spec["builtins"] == ~w(apple-chaser-v1 space-keeper-v1 hunter-v1)

    guide = Context.describe(tournament, user.id)
    assert guide.game == "snakes"
    assert guide.game_title == "Snake Arena"
    assert guide.task =~ "def decide(observation)"
    # The {{limits}} placeholder of the seeded spec is filled with the task's limits.
    assert guide.task =~ "1024"
    refute guide.task =~ "{{limits}}"

    assert {:error, :invalid} =
             Context.create_tournament("Chess", DateTime.add(now, -60), DateTime.add(now, 60), 15, "chess")
  end

  describe "rounds" do
    setup do
      now = DateTime.utc_now()

      {:ok, tournament} =
        Context.create_tournament("Snakes", DateTime.add(now, -60), DateTime.add(now, 3600), 15, "snakes")

      %{tournament: tournament}
    end

    defp enter_player(tournament, user, key) do
      source = "def decide(observation):\n    return {'move': 'straight'}  # #{key}"
      {:ok, %{submission_id: id, match_id: check}} = Context.submit(tournament.id, user.id, source, key)

      Match
      |> Repo.get!(check)
      |> change(status: "completed", result: %{"validation" => %{"status" => "passed"}})
      |> Repo.update!()

      {:ok, _} = Context.enter(tournament.id, user.id, id)
      id
    end

    defp ranked(tournament) do
      Repo.all(from m in Match, where: m.tournament_id == ^tournament.id and m.mode == "ranked", order_by: m.id)
    end

    test "a round plays the same maps in every seat rotation, bots filling the empty seats", %{tournament: tournament} do
      assert {:error, :no_entries} = Context.run_round(tournament.id)
      user = insert(:user)
      enter_player(tournament, user, "a")

      assert {:ok, %{round: 1, matches: 8, groups: 1}} = Context.run_round(tournament.id)
      games = ranked(tournament)
      assert length(games) == 8
      # Two maps, each played four times (once per rotation).
      assert games |> Enum.frequencies_by(& &1.spec["scenario"]["seed"]) |> Map.values() == [4, 4]
      # The player starts from every seat on every map.
      seats = Enum.map(games, fn game -> Enum.find_index(game.user_ids, &(&1 == user.id)) end)
      assert Enum.frequencies(seats) == %{0 => 2, 1 => 2, 2 => 2, 3 => 2}
      assert {:error, :round_running} = Context.run_round(tournament.id)

      # The player comes second in every game; the bots' places score for nobody.
      for game <- games do
        mine = Enum.find_index(game.user_ids, &(&1 == user.id)) + 1
        bot = if mine == 1, do: 2, else: 1

        game
        |> change(
          status: "completed",
          result: %{"result" => %{"placements" => [%{"seat" => bot, "place" => 1}, %{"seat" => mine, "place" => 2}]}}
        )
        |> Repo.update!()
      end

      assert [] = Context.standings(tournament.id)
      Context.match_finished(hd(games))
      assert [%{user_id: id, points: 1024, matches: 8, wins: 0}] = Context.standings(tournament.id)
      assert id == user.id

      assert %{round_view: %{groups: [series]}} = Context.page(Context.get(tournament.id), nil)
      assert %{round: 1, group: 1, final: false} = series
      assert length(series.games) == 8
      me = Enum.find(series.players, &(&1.user_id == user.id))
      assert me.place == 1
      assert me.places == List.duplicate(2, 8)
      assert Enum.any?(series.players, & &1.bot)
    end

    test "the hourly job runs a round only when the entered versions changed", %{tournament: tournament} do
      players = for key <- ~w(a b c d e), do: {insert(:user), key}
      Enum.each(players, fn {user, key} -> enter_player(tournament, user, key) end)

      assert Context.changed?(tournament.id)
      Context.run_scheduled()
      # Five players: balanced groups of three and two (never four and one), 8 games each.
      assert length(ranked(tournament)) == 16
      groups = tournament |> ranked() |> Enum.map(&Enum.count(&1.user_ids, fn id -> id != nil end)) |> Enum.frequencies()
      assert groups == %{3 => 8, 2 => 8}
      # All groups of a round share the same maps.
      assert tournament |> ranked() |> Enum.map(& &1.spec["scenario"]["seed"]) |> Enum.uniq() |> length() == 2
      refute Context.changed?(tournament.id)

      Enum.each(ranked(tournament), &(&1 |> change(status: "completed") |> Repo.update!()))
      Context.run_scheduled()
      assert length(ranked(tournament)) == 32, "placement stage only"
      finish_games(ranked(tournament))
      Context.run_scheduled()
      assert length(ranked(tournament)) == 32, "nothing changed, no new round"

      {user, _} = hd(players)
      enter_player(tournament, user, "a2")
      assert Context.changed?(tournament.id)
      Context.run_scheduled()
      assert length(ranked(tournament)) == 48
      assert Context.get(tournament.id).wave == 2
    end

    test "nine players play three groups of three", %{tournament: tournament} do
      for key <- ~w(a b c d e f g h i), do: enter_player(tournament, insert(:user), key)

      assert {:ok, %{groups: 3, matches: 24}} = Context.run_round(tournament.id)
      sizes = tournament |> ranked() |> Enum.map(&Enum.count(&1.user_ids, fn id -> id != nil end)) |> Enum.uniq()
      assert sizes == [3]
    end

    test "five players play for each pair of places and get points once per round", %{tournament: tournament} do
      for key <- ~w(a b c d e), do: enter_player(tournament, insert(:user), key)

      assert {:ok, %{round: 1, groups: 2}} = Context.run_round(tournament.id)
      groups = Enum.group_by(ranked(tournament), &Enum.at(String.split(&1.schedule_key, ":"), 1))
      [first, second] = Enum.map(~w(s1g0 s1g1), fn key -> groups[key] |> hd() |> Map.fetch!(:user_ids) end)
      finish_games(ranked(tournament))
      assert [] = Context.standings(tournament.id)

      playoff = tournament |> ranked() |> Enum.drop(16)
      assert length(playoff) == 16

      assert playoff |> Enum.at(0) |> Map.fetch!(:user_ids) |> Enum.reject(&is_nil/1) |> Enum.sort() ==
               Enum.sort([Enum.min(Enum.reject(first, &is_nil/1)), Enum.min(Enum.reject(second, &is_nil/1))])

      finish_games(playoff)
      points = [1024, 1023, 1022, 1021, 1020]
      first_standings = Context.standings(tournament.id)
      assert Enum.map(first_standings, & &1.points) == points
      assert Enum.all?(first_standings, &(&1.rounds == 1))

      assert {:ok, %{round: 2}} = Context.run_round(tournament.id)
      finish_games(Enum.drop(ranked(tournament), 32))
      assert Context.standings(tournament.id) == first_standings
      finish_games(Enum.drop(ranked(tournament), 48), :desc)

      latest = Context.standings(tournament.id)
      assert Enum.map(latest, & &1.points) == points
      assert Enum.all?(latest, &(&1.rounds == 2))
      refute hd(latest).user_id == hd(first_standings).user_id
      assert %{round_view: %{number: 2}, round_history: nil} = Context.page(Context.get(tournament.id), nil)

      assert %{round_view: %{number: 1, standings: standings}, round_history: [%{number: 2}, %{number: 1}]} =
               Context.page(Context.get(tournament.id), nil, "en", round: 1, history: true)

      assert Enum.map(standings, & &1.points) == points
    end

    test "seventeen players keep advancing through placement groups", %{tournament: tournament} do
      for key <- 1..17, do: enter_player(tournament, insert(:user), to_string(key))

      assert {:ok, %{round: 1, groups: 5, matches: 40}} = Context.run_round(tournament.id)
      finish_games(ranked(tournament))
      stage_two = Enum.drop(ranked(tournament), 40)
      assert length(stage_two) == 56
      finish_games(stage_two)
      assert [] = Context.standings(tournament.id)

      stage_three = Enum.drop(ranked(tournament), 96)
      assert length(stage_three) == 48
      finish_games(stage_three)

      table = Context.standings(tournament.id)
      assert length(table) == 17
      assert Enum.map(table, & &1.points) == Enum.to_list(1024..1008//-1)

      assert Enum.map([1, 2, 1023, 1024, 1025], &Round.points/1) == [1024, 1023, 2, 1, 1]
    end

    test "a late entry participates in the closing round", %{tournament: tournament} do
      first = insert(:user)
      late = insert(:user)
      enter_player(tournament, first, "a")
      assert {:ok, %{round: 1}} = Context.run_round(tournament.id)
      finish_games(ranked(tournament))

      enter_player(tournament, late, "b")
      tournament |> change(closes_at: DateTime.add(DateTime.utc_now(), -1)) |> Repo.update!()

      assert {:error, :not_live} = Context.run_round(tournament.id)
      Context.run_scheduled()
      closing = tournament |> ranked() |> Enum.drop(8)
      assert length(closing) == 8
      assert Enum.all?(closing, &(late.id in &1.user_ids))
      first_id = first.id
      late_id = late.id
      assert [%{user_id: ^first_id, points: 1024, rounds: 1}] = Context.standings(tournament.id)
      finish_games(closing, :desc)
      assert Context.get(tournament.id).state == "finished"
      assert is_nil(Context.get(tournament.id).next_wave_at)

      assert [%{user_id: ^late_id, points: 1024, rounds: 1}, %{user_id: ^first_id, points: 1023, rounds: 2}] =
               Context.standings(tournament.id)
    end

    defp finish_games(games, order \\ :asc) do
      for game <- games do
        places =
          game.user_ids
          |> Enum.with_index(1)
          |> Enum.reject(fn {user, _seat} -> is_nil(user) end)
          |> Enum.sort(order)
          |> Enum.with_index(1)
          |> Enum.map(fn {{_user, seat}, place} -> %{"seat" => seat, "place" => place} end)

        game
        |> change(status: "completed", result: %{"result" => %{"placements" => places}})
        |> Repo.update!()
      end

      Context.match_finished(hd(games))
    end
  end
end
