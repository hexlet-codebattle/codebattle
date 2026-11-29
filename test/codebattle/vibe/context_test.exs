defmodule Codebattle.Vibe.ContextTest do
  use Codebattle.DataCase, async: true

  import Ecto.Query

  alias Codebattle.Vibe.Context
  alias Codebattle.Vibe.Match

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

      assert [%{user_id: id, points: 16, matches: 8, wins: 0}] = Context.standings(tournament.id)
      assert id == user.id

      [series] = Context.match_cards(tournament.id)
      assert %{round: 1, group: 1, final: false} = series
      assert length(series.games) == 8
      me = Enum.find(series.players, &(&1.user_id == user.id))
      assert me.points == 16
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
      assert length(ranked(tournament)) == 16, "nothing changed, no new round"

      {user, _} = hd(players)
      enter_player(tournament, user, "a2")
      assert Context.changed?(tournament.id)
      Context.run_scheduled()
      assert length(ranked(tournament)) == 32
      assert Context.get(tournament.id).wave == 2
    end

    test "nine players play three groups of three", %{tournament: tournament} do
      for key <- ~w(a b c d e f g h i), do: enter_player(tournament, insert(:user), key)

      assert {:ok, %{groups: 3, matches: 24}} = Context.run_round(tournament.id)
      sizes = tournament |> ranked() |> Enum.map(&Enum.count(&1.user_ids, fn id -> id != nil end)) |> Enum.uniq()
      assert sizes == [3]
    end

    test "a closed tournament gets a final: one map, every seat rotation", %{tournament: tournament} do
      user = insert(:user)
      enter_player(tournament, user, "a")
      tournament |> change(closes_at: DateTime.add(DateTime.utc_now(), -1)) |> Repo.update!()

      assert {:error, :not_live} = Context.run_round(tournament.id)
      Context.run_scheduled()
      finals = ranked(tournament)
      assert Enum.map(finals, & &1.schedule_key) == ~w(final:0 final:1 final:2 final:3)
      assert finals |> Enum.map(& &1.spec["scenario"]["seed"]) |> Enum.uniq() |> length() == 1
      assert Enum.map(finals, fn game -> Enum.find_index(game.user_ids, &(&1 == user.id)) end) == [0, 3, 2, 1]
      assert is_nil(Context.get(tournament.id).next_wave_at)
    end
  end
end
