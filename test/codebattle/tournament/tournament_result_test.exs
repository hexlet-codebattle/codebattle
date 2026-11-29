defmodule Codebattle.Tournament.TournamenResultTest do
  use Codebattle.DataCase, async: false

  import Ecto.Query

  alias Codebattle.Repo
  alias Codebattle.Tournament.Helpers
  alias Codebattle.Tournament.Match
  alias Codebattle.Tournament.Matches
  alias Codebattle.Tournament.TournamentResult
  alias Codebattle.Tournament.TournamentUserResult

  test "all Swiss scoring strategies copy persisted points into the match" do
    for strategy <- ["75_percentile", "win_loss"] do
      tournament =
        insert(:tournament, type: "swiss", ranking_type: "by_user", score_strategy: strategy, current_round_position: 0)

      task = insert(:task)
      winner = insert(:user)
      loser = insert(:user)

      game =
        insert(:game,
          task: task,
          tournament_id: tournament.id,
          round_position: 0,
          state: "game_over",
          duration_sec: 20,
          players: [
            %{id: winner.id, name: winner.name, result_percent: 100.0, is_bot: false},
            %{id: loser.id, name: loser.name, result_percent: 50.0, is_bot: false}
          ]
        )

      tournament = %{tournament | matches_table: Matches.create_table(tournament.id)}
      Codebattle.PubSub.subscribe("tournament:#{tournament.id}:matches")

      Matches.put_match(tournament, %Match{
        id: 1,
        game_id: game.id,
        round_position: 0,
        player_ids: [winner.id, loser.id],
        player_results: %{winner.id => %{result: "won"}, loser.id => %{result: "lost"}},
        state: "game_over"
      })

      TournamentResult.upsert_results(tournament)
      match = Matches.get_match(tournament, 1)
      rows = Repo.all(from r in TournamentResult, where: r.tournament_id == ^tournament.id)
      assert length(rows) == 2

      for row <- rows do
        assert match.player_results[row.user_id].score == row.score
      end

      assert match.player_results[winner.id].score > 0
      assert_receive %Codebattle.PubSub.Message{event: "tournament:match:upserted", payload: %{match: ^match}}

      archived_results =
        match.player_results |> Jason.encode!() |> Jason.decode!() |> Codebattle.Runner.AtomizedMap.atomize()

      archived_match = %{match | player_results: archived_results}
      stale_results = Map.new(archived_results, fn {id, result} -> {id, Map.delete(result, :score)} end)

      saved = %{
        tournament
        | state: "finished",
          matches_table: nil,
          matches: %{Helpers.to_id(1) => %{match | player_results: stale_results}}
      }

      assert Helpers.get_matches(saved) == [archived_match]
      assert Helpers.get_matches(saved, [1]) == [archived_match]
    end
  end

  describe "get_player_results" do
    test "upsert_results updates only current round and keeps previous rounds" do
      tournament =
        insert(:tournament,
          type: "swiss",
          ranking_type: "by_user",
          score_strategy: "win_loss",
          current_round_position: 1
        )

      user1 = insert(:user, name: "u1")
      user2 = insert(:user, name: "u2")
      task = insert(:task, level: "easy")

      insert(:tournament_result,
        tournament_id: tournament.id,
        user_id: user1.id,
        user_name: user1.name,
        user_lang: "js",
        score: 10,
        duration_sec: 10,
        round_position: 0,
        game_id: 100,
        task_id: task.id,
        level: "easy",
        result_percent: Decimal.new("100"),
        clan_id: nil,
        was_cheated: false
      )

      insert(:game,
        tournament_id: tournament.id,
        task: task,
        round_position: 1,
        state: "game_over",
        duration_sec: 15,
        players: [
          %{id: user1.id, name: user1.name, clan_id: nil, lang: "js", result_percent: 100.0, is_bot: false},
          %{id: user2.id, name: user2.name, clan_id: nil, lang: "js", result_percent: 50.0, is_bot: false}
        ]
      )

      TournamentResult.upsert_results(tournament)

      round0_count =
        TournamentResult
        |> where([tr], tr.tournament_id == ^tournament.id and tr.round_position == 0)
        |> Repo.aggregate(:count)

      round1_count =
        TournamentResult
        |> where([tr], tr.tournament_id == ^tournament.id and tr.round_position == 1)
        |> Repo.aggregate(:count)

      assert round0_count == 1
      assert round1_count == 2
    end

    test "aggregates ranking by user when language changes" do
      tournament = insert(:tournament, type: "swiss", ranking_type: "by_user")
      user = insert(:user, name: "u1")
      user_id = user.id

      Repo.insert_all(TournamentResult, [
        %{
          tournament_id: tournament.id,
          user_id: user.id,
          user_name: user.name,
          user_lang: "js",
          score: 100,
          duration_sec: 30,
          round_position: 0,
          game_id: 1,
          task_id: 1,
          level: "easy",
          result_percent: Decimal.new("100"),
          clan_id: nil,
          was_cheated: false
        },
        %{
          tournament_id: tournament.id,
          user_id: user.id,
          user_name: user.name,
          user_lang: "python",
          score: 200,
          duration_sec: 40,
          round_position: 1,
          game_id: 2,
          task_id: 2,
          level: "easy",
          result_percent: Decimal.new("100"),
          clan_id: nil,
          was_cheated: false
        }
      ])

      assert %{^user_id => %{score: 300, place: 1}} = TournamentResult.get_user_ranking(tournament)
    end

    test "ranking tiebreak: equal score and time -> lower user_id ranks higher (semifinal place)" do
      tournament = insert(:tournament, type: "swiss", ranking_type: "by_user")
      low = insert(:user, name: "low")
      high = insert(:user, name: "high")
      # Гарантируем low.id < high.id независимо от порядка вставки.
      {low, high} = if low.id <= high.id, do: {low, high}, else: {high, low}

      Repo.insert_all(TournamentResult, [
        result_row(tournament.id, low, 1),
        result_row(tournament.id, high, 2)
      ])

      ranking = TournamentResult.get_user_ranking(tournament)

      # Одинаковые score и duration_sec — выше тот, у кого меньше id (выше место в полуфинале).
      assert ranking[low.id].place == 1
      assert ranking[high.id].place == 2
    end

    defp result_row(tournament_id, user, game_id) do
      %{
        tournament_id: tournament_id,
        user_id: user.id,
        user_name: user.name,
        user_lang: "js",
        score: 100,
        duration_sec: 30,
        round_position: 0,
        game_id: game_id,
        task_id: game_id,
        level: "easy",
        result_percent: Decimal.new("100"),
        clan_id: nil,
        was_cheated: false
      }
    end

    test "win_loss: cheater gets 0, opponent gets win as compensation" do
      task = insert(:task, level: "easy")
      cheater = insert(:user, name: "cheater")
      fair1 = insert(:user, name: "fair-1")
      fair2 = insert(:user, name: "fair-2")
      fair3 = insert(:user, name: "fair-3")

      tournament =
        insert(:tournament,
          type: "swiss",
          ranking_type: "by_user",
          score_strategy: "win_loss",
          current_round_position: 0,
          cheater_ids: [cheater.id]
        )

      # Cheater won against fair1
      insert_game(task, tournament, cheater, fair1, 10, 100.0, 0.0)
      # Normal game
      insert_game(task, tournament, fair2, fair3, 15, 100.0, 0.0)

      TournamentResult.upsert_results(tournament)

      results = TournamentResult |> Repo.all() |> Enum.sort_by(& &1.user_id)

      assert [
               %{user_id: cheater_id, was_cheated: true, score: 0},
               %{user_id: fair1_id, was_cheated: false, score: 1},
               %{user_id: fair2_id, was_cheated: false, score: 1},
               %{user_id: fair3_id, was_cheated: false, score: 0}
             ] = results

      assert [cheater.id, fair1.id, fair2.id, fair3.id] == [cheater_id, fair1_id, fair2_id, fair3_id]
    end

    test "win_loss: opponent who beat cheater gets normal win" do
      task = insert(:task, level: "easy")
      cheater = insert(:user, name: "cheater")
      fair1 = insert(:user, name: "fair-1")

      tournament =
        insert(:tournament,
          type: "swiss",
          ranking_type: "by_user",
          score_strategy: "win_loss",
          current_round_position: 0,
          cheater_ids: [cheater.id]
        )

      # Fair player won against cheater
      insert_game(task, tournament, fair1, cheater, 10, 100.0, 0.0)

      TournamentResult.upsert_results(tournament)

      results = TournamentResult |> Repo.all() |> Enum.sort_by(& &1.user_id)

      assert [
               %{user_id: cheater_id, was_cheated: true, score: 0},
               %{user_id: fair1_id, was_cheated: false, score: 1}
             ] = results

      assert [cheater.id, fair1.id] == [cheater_id, fair1_id]
    end

    test "win_loss: timeout with cheater gives opponent normal loss score" do
      task = insert(:task, level: "easy")
      cheater = insert(:user, name: "cheater")
      fair1 = insert(:user, name: "fair-1")

      tournament =
        insert(:tournament,
          type: "swiss",
          ranking_type: "by_user",
          score_strategy: "win_loss",
          current_round_position: 0,
          cheater_ids: [cheater.id]
        )

      # Timeout — neither won
      insert_game(task, tournament, cheater, fair1, 60, 40.0, 50.0)

      TournamentResult.upsert_results(tournament)

      results = TournamentResult |> Repo.all() |> Enum.sort_by(& &1.user_id)

      assert [
               %{user_id: cheater_id, was_cheated: true, score: 0},
               %{user_id: fair1_id, was_cheated: false, score: 0}
             ] = results

      assert [cheater.id, fair1.id] == [cheater_id, fair1_id]
    end

    test "75_percentile: cheater gets 0, opponent who won gets normal score" do
      task = insert(:task, level: "easy")
      cheater = insert(:user, name: "cheater")
      fair1 = insert(:user, name: "fair-1")
      fair2 = insert(:user, name: "fair-2")
      fair3 = insert(:user, name: "fair-3")

      tournament =
        insert(:tournament,
          type: "swiss",
          ranking_type: "by_user",
          score_strategy: "75_percentile",
          current_round_position: 0,
          cheater_ids: [cheater.id]
        )

      # Fair1 won against cheater
      insert_game(task, tournament, fair1, cheater, 20, 100.0, 0.0)
      # Normal game for base_score reference
      insert_game(task, tournament, fair2, fair3, 30, 100.0, 0.0)

      TournamentResult.upsert_results(tournament)

      results = TournamentResult |> Repo.all() |> Enum.sort_by(& &1.user_id)

      cheater_result = Enum.find(results, &(&1.user_id == cheater.id))
      fair1_result = Enum.find(results, &(&1.user_id == fair1.id))
      fair2_result = Enum.find(results, &(&1.user_id == fair2.id))

      # Cheater always gets 0
      assert cheater_result.was_cheated == true
      assert cheater_result.score == 0

      # Fair1 beat cheater — gets normal win score, not penalized
      assert fair1_result.was_cheated == false
      assert fair1_result.score > 0

      # Fair2 won normally — also gets score
      assert fair2_result.was_cheated == false
      assert fair2_result.score > 0
    end

    test "75_percentile: opponent who lost to cheater gets base_score compensation" do
      task = insert(:task, level: "easy")
      cheater = insert(:user, name: "cheater")
      fair1 = insert(:user, name: "fair-1")
      fair2 = insert(:user, name: "fair-2")
      fair3 = insert(:user, name: "fair-3")

      tournament =
        insert(:tournament,
          type: "swiss",
          ranking_type: "by_user",
          score_strategy: "75_percentile",
          current_round_position: 0,
          cheater_ids: [cheater.id]
        )

      # Cheater won against fair1
      insert_game(task, tournament, cheater, fair1, 20, 100.0, 30.0)
      # Normal game to establish base_score
      insert_game(task, tournament, fair2, fair3, 30, 100.0, 0.0)

      TournamentResult.upsert_results(tournament)

      results = TournamentResult |> Repo.all() |> Enum.sort_by(& &1.user_id)

      cheater_result = Enum.find(results, &(&1.user_id == cheater.id))
      fair1_result = Enum.find(results, &(&1.user_id == fair1.id))

      assert cheater_result.was_cheated == true
      assert cheater_result.score == 0

      # Fair1 lost to cheater — gets base_score as compensation
      assert fair1_result.was_cheated == false
      assert fair1_result.score > 0
    end

    test "75_percentile: timeout with cheater gives opponent normal timeout score" do
      task = insert(:task, level: "easy")
      cheater = insert(:user, name: "cheater")
      fair1 = insert(:user, name: "fair-1")
      fair2 = insert(:user, name: "fair-2")
      fair3 = insert(:user, name: "fair-3")

      tournament =
        insert(:tournament,
          type: "swiss",
          ranking_type: "by_user",
          score_strategy: "75_percentile",
          current_round_position: 0,
          cheater_ids: [cheater.id]
        )

      # Timeout with cheater — fair1 had some progress
      insert_game(task, tournament, cheater, fair1, 60, 40.0, 50.0)
      # Normal game to establish base_score
      insert_game(task, tournament, fair2, fair3, 30, 100.0, 0.0)

      TournamentResult.upsert_results(tournament)

      results = TournamentResult |> Repo.all() |> Enum.sort_by(& &1.user_id)

      cheater_result = Enum.find(results, &(&1.user_id == cheater.id))
      fair1_result = Enum.find(results, &(&1.user_id == fair1.id))

      assert cheater_result.was_cheated == true
      assert cheater_result.score == 0

      # Fair1 in timeout with cheater — gets normal timeout score based on their result_percent
      assert fair1_result.was_cheated == false
      assert fair1_result.score > 0
    end

    test "75_percentile: cheater win excluded from percentile, honest win included" do
      task = insert(:task, level: "easy")
      cheater = insert(:user, name: "cheater")
      fair1 = insert(:user, name: "fair-1")
      fair2 = insert(:user, name: "fair-2")
      fair3 = insert(:user, name: "fair-3")

      tournament =
        insert(:tournament,
          type: "swiss",
          ranking_type: "by_user",
          score_strategy: "75_percentile",
          current_round_position: 0,
          cheater_ids: [cheater.id]
        )

      # Cheater won in 5s — should NOT count in percentile (would skew base_score)
      insert_game(task, tournament, cheater, fair1, 5, 100.0, 30.0)
      # Fair2 won in 100s — this counts in percentile
      insert_game(task, tournament, fair2, fair3, 100, 100.0, 0.0)

      TournamentResult.upsert_results(tournament)

      results = Repo.all(TournamentResult)

      fair2_result = Enum.find(results, &(&1.user_id == fair2.id))

      # With only 1 winner in percentile (fair2 at 100s), base_score = 100
      # If cheater's 5s were included, base_score would be ~28.75 (much lower)
      # fair2 is the sole winner, so score = base_score * 2 (fastest = max multiplier)
      # base_score = 100, score = 100 * 2 * 100/100 = 200
      assert fair2_result.score == 200
    end

    test "75_percentile: losing to a bot faster than every human winner keeps the multiplier at 2x" do
      task = insert(:task, level: "easy")
      winner = insert(:user, name: "winner")
      loser = insert(:user, name: "loser")
      bot_loser = insert(:user, name: "bot-loser")

      tournament =
        insert(:tournament,
          type: "swiss",
          ranking_type: "by_user",
          score_strategy: "75_percentile",
          current_round_position: 0
        )

      # The only human win sets base_score = min = max = 390s.
      insert_game(task, tournament, winner, loser, 390, 100.0, 0.0)

      # Bot won in 208s; bot-won games are left out of the min/max durations.
      insert(:game,
        state: "game_over",
        level: task.level,
        duration_sec: 208,
        players: [
          %{id: bot_loser.id, name: bot_loser.name, result_percent: 52.0, result: "lost", is_bot: false},
          %{id: -1, name: "Codebot", result_percent: 100.0, result: "won", is_bot: true}
        ],
        tournament_id: tournament.id,
        task: task
      )

      TournamentResult.upsert_results(tournament)

      bot_loser_result = Enum.find(Repo.all(TournamentResult), &(&1.user_id == bot_loser.id))

      # Unclamped this was 390 * (2 + 182) * 0.52 = 37_315.
      assert bot_loser_result.score == round(390 * 2 * 0.52)
    end

    test "75_percentile: game-level was_cheated flag penalizes both players" do
      task = insert(:task, level: "easy")
      user1 = insert(:user, name: "user-1")
      user2 = insert(:user, name: "user-2")

      tournament =
        insert(:tournament,
          type: "swiss",
          ranking_type: "by_user",
          score_strategy: "75_percentile",
          current_round_position: 0,
          cheater_ids: []
        )

      # Game-level cheated flag (e.g. match-fixing) — both players penalized
      insert(:game,
        state: "game_over",
        level: task.level,
        duration_sec: 10,
        was_cheated: true,
        players: build_players(user1, user2, 100.0, 0.0),
        tournament_id: tournament.id,
        task: task
      )

      TournamentResult.upsert_results(tournament)

      results = TournamentResult |> Repo.all() |> Enum.sort_by(& &1.user_id)

      assert [
               %{user_id: u1_id, was_cheated: true, score: 0},
               %{user_id: u2_id, was_cheated: true, score: 0}
             ] = results

      assert [user1.id, user2.id] == [u1_id, u2_id]
    end

    test "recalculate_results rebuilds all rounds with cheater penalized and opponent compensated" do
      task = insert(:task, level: "easy")
      cheater = insert(:user, name: "cheater")
      fair1 = insert(:user, name: "fair-1")
      fair2 = insert(:user, name: "fair-2")
      fair3 = insert(:user, name: "fair-3")

      tournament =
        insert(:tournament,
          type: "swiss",
          ranking_type: "by_user",
          score_strategy: "win_loss",
          state: "finished",
          current_round_position: 1,
          cheater_ids: [cheater.id]
        )

      # Stale result from before cheater was flagged
      insert(:tournament_result,
        tournament_id: tournament.id,
        user_id: cheater.id,
        user_name: cheater.name,
        user_lang: "js",
        score: 1,
        duration_sec: 10,
        round_position: 0,
        result_percent: Decimal.new("100"),
        game_id: 1,
        task_id: task.id,
        level: "easy",
        clan_id: nil,
        was_cheated: false
      )

      # Round 1: cheater won against fair1
      insert_game(task, tournament, cheater, fair1, 10, 100.0, 0.0)

      # Round 1: normal game
      insert(:game,
        state: "game_over",
        level: task.level,
        duration_sec: 20,
        players: build_players(fair2, fair3, 100.0, 0.0),
        tournament_id: tournament.id,
        task: task,
        round_position: 1
      )

      Codebattle.Tournament.Context.recalculate_results(tournament.id)

      results =
        TournamentResult
        |> Repo.all()
        |> Enum.sort_by(&{&1.round_position, &1.user_id})

      # Cheater penalized, opponent NOT penalized
      assert [
               %{round_position: 0, user_id: cheater_id, was_cheated: true, score: 0},
               %{round_position: 0, user_id: fair1_id, was_cheated: false, score: 1},
               %{round_position: 1, user_id: fair2_id, was_cheated: false, score: 1},
               %{round_position: 1, user_id: fair3_id, was_cheated: false, score: 0}
             ] = results

      assert [cheater.id, fair1.id, fair2.id, fair3.id] == [cheater_id, fair1_id, fair2_id, fair3_id]

      user_results =
        TournamentUserResult
        |> where([tur], tur.tournament_id == ^tournament.id)
        |> order_by([tur], asc: tur.place)
        |> Repo.all()

      # fair1 gets compensation win, ranks alongside fair2
      assert [
               %{user_id: _, place: 1, is_cheater: false},
               %{user_id: _, place: 2, is_cheater: false},
               %{user_id: _, place: 3, is_cheater: false},
               %{user_id: ^cheater_id, place: 4, score: 0, is_cheater: true}
             ] = user_results
    end

    test "graded tournaments award points for partial score but not for zero score" do
      tournament =
        insert(:tournament,
          type: "swiss",
          ranking_type: "by_user",
          grade: "rookie"
        )

      winner = insert(:user, name: "winner")
      no_wins = insert(:user, name: "no-wins")
      no_score = insert(:user, name: "no-score")

      Repo.insert_all(TournamentResult, [
        %{
          tournament_id: tournament.id,
          user_id: winner.id,
          user_name: winner.name,
          user_lang: "js",
          score: 100,
          duration_sec: 30,
          round_position: 0,
          game_id: 1,
          task_id: 1,
          level: "easy",
          result_percent: Decimal.new("100"),
          clan_id: nil,
          was_cheated: false
        },
        %{
          tournament_id: tournament.id,
          user_id: no_wins.id,
          user_name: no_wins.name,
          user_lang: "rb",
          score: 60,
          duration_sec: 40,
          round_position: 0,
          game_id: 2,
          task_id: 2,
          level: "easy",
          result_percent: Decimal.new("50"),
          clan_id: nil,
          was_cheated: false
        },
        %{
          tournament_id: tournament.id,
          user_id: no_score.id,
          user_name: no_score.name,
          user_lang: "py",
          score: 0,
          duration_sec: 50,
          round_position: 0,
          game_id: 3,
          task_id: 3,
          level: "easy",
          result_percent: Decimal.new("100"),
          clan_id: nil,
          was_cheated: false
        }
      ])

      TournamentUserResult.upsert_results(tournament)

      assert [
               %{user_id: winner_id, place: 1, points: 8, score: 100, wins_count: 1},
               %{user_id: no_wins_id, place: 2, points: 4, score: 60, wins_count: 0},
               %{user_id: no_score_id, place: 3, points: 0, score: 0, wins_count: 1}
             ] =
               TournamentUserResult
               |> where([tur], tur.tournament_id == ^tournament.id)
               |> order_by([tur], asc: tur.place)
               |> Repo.all()

      assert [winner.id, no_wins.id, no_score.id] == [winner_id, no_wins_id, no_score_id]
    end

    test "calculates results correctly by_percentile" do
      [clan1, clan2, clan3, clan4, clan5, clan6, clan7, clan8] =
        Enum.map(1..8, fn i -> insert(:clan, name: "c#{i}", long_name: "l#{i}") end)

      task1 = insert(:task, level: "elementary", name: "t1")
      task2 = insert(:task, level: "easy", name: "t2")
      task3 = insert(:task, level: "medium", name: "t3")
      task4 = insert(:task, level: "hard", name: "t4")

      [user11, user12, user13, user14, user15, user16, user17] =
        Enum.map(1..7, fn i -> insert(:user, name: "u1#{i}", clan_id: clan1.id) end)

      [user21, user22, user23, user24, user25, user26] =
        Enum.map(1..6, fn i -> insert(:user, name: "u2#{i}", clan_id: clan2.id) end)

      [user31, user32, user33, user34, user35] =
        Enum.map(1..5, fn i -> insert(:user, name: "u3#{i}", clan_id: clan3.id) end)

      [user41, user42, user43, user44] =
        Enum.map(1..4, fn i -> insert(:user, name: "u4#{i}", clan_id: clan4.id) end)

      [user51, user52, user53] =
        Enum.map(1..3, fn i -> insert(:user, name: "u5#{i}", clan_id: clan5.id) end)

      [user61, user62] =
        Enum.map(1..2, fn i -> insert(:user, name: "u6#{i}", clan_id: clan6.id) end)

      user71 = insert(:user, name: "u71", clan_id: clan7.id)
      user81 = insert(:user, name: "u81", clan_id: clan8.id)

      tournament =
        insert(:tournament, type: "swiss", ranking_type: "by_user")

      insert_game(task4, tournament, user11, user21, 100, 100.0, 70.0)
      insert_game(task4, tournament, user12, user22, 200, 100.0, 60.0)
      insert_game(task4, tournament, user13, user23, 400, 100.0, 50.0)
      insert_game(task4, tournament, user14, user24, 600, 100.0, 40.0)
      insert_game(task4, tournament, user15, user25, 800, 100.0, 30.0)
      insert_game(task4, tournament, user16, user26, 1000, 100.0, 20.0)
      insert_game(task4, tournament, user17, user81, 1200, 100.0, 10.0)

      insert_game(task3, tournament, user11, user21, 100, 100.0, 90.0)
      insert_game(task3, tournament, user12, user22, 120, 100.0, 80.0)
      insert_game(task3, tournament, user13, user23, 140, 100.0, 70.0)
      insert_game(task3, tournament, user14, user24, 160, 100.0, 60.0)
      insert_game(task3, tournament, user31, user41, 180, 100.0, 50.0)
      insert_game(task3, tournament, user32, user42, 200, 100.0, 40.0)
      insert_game(task3, tournament, user33, user43, 220, 100.0, 30.0)
      insert_game(task3, tournament, user34, user44, 240, 100.0, 20.0)
      insert_game(task3, tournament, user35, user71, 260, 100.0, 10.0)

      insert_game(task2, tournament, user11, user21, 10, 100.0, 90.0)
      insert_game(task2, tournament, user12, user22, 12, 100.0, 80.0)
      insert_game(task2, tournament, user13, user23, 14, 100.0, 70.0)
      insert_game(task2, tournament, user51, user61, 16, 100.0, 60.0)
      insert_game(task2, tournament, user52, user62, 18, 100.0, 50.0)
      insert_game(task2, tournament, user53, user71, 20, 100.0, 40.0)

      insert_game(task1, tournament, user11, user21, 100, 100.0, 10.0)
      insert_game(task1, tournament, user71, user81, 10, 80.0, 5.0)

      TournamentResult.upsert_results(tournament)

      assert [
               %{clan: "c1", name: "u11", place: 1, score: 1105},
               %{clan: "c1", name: "u12", place: 2, score: 857},
               %{clan: "c1", name: "u13", place: 3, score: 783},
               %{clan: "c2", name: "u21", place: 4, score: 714},
               %{clan: "c1", name: "u14", place: 5, score: 692},
               %{clan: "c2", name: "u22", place: 6, score: 572},
               %{clan: "c2", name: "u23", place: 7, score: 445},
               %{clan: "c1", name: "u15", place: 8, score: 409},
               %{clan: "c1", name: "u16", place: 9, score: 355},
               %{clan: "c2", name: "u24", place: 10, score: 321},
               %{clan: "c1", name: "u17", place: 11, score: 300},
               %{clan: "c3", name: "u31", place: 12, score: 210},
               %{clan: "c3", name: "u32", place: 13, score: 192},
               %{clan: "c3", name: "u33", place: 14, score: 175},
               %{clan: "c3", name: "u34", place: 15, score: 158},
               %{clan: "c3", name: "u35", place: 16, score: 140},
               %{clan: "c2", name: "u25", place: 17, score: 123},
               %{clan: "c4", name: "u41", place: 18, score: 105},
               %{clan: "c4", name: "u42", place: 19, score: 77},
               %{clan: "c2", name: "u26", place: 20, score: 71},
               %{clan: "c7", name: "u71", place: 21, score: 59},
               %{clan: "c4", name: "u43", place: 22, score: 52},
               %{clan: "c4", name: "u44", place: 23, score: 32},
               %{clan: "c8", name: "u81", place: 24, score: 32},
               %{clan: "c5", name: "u51", place: 25, score: 18},
               %{clan: "c5", name: "u52", place: 26, score: 15},
               %{clan: "c5", name: "u53", place: 27, score: 12},
               %{clan: "c6", name: "u61", place: 28, score: 10},
               %{clan: "c6", name: "u62", place: 29, score: 8}
             ] =
               tournament
               |> TournamentResult.get_user_ranking()
               |> Map.values()
               |> Enum.sort_by(& &1.place)

      assert [
               %{
                 clan_rank: 1,
                 total_duration_sec: 310,
                 total_score: 1105,
                 user_name: "u11",
                 wins_count: 4
               },
               %{
                 clan_rank: 1,
                 total_duration_sec: 332,
                 total_score: 857,
                 user_name: "u12",
                 wins_count: 3
               },
               %{
                 clan_rank: 1,
                 total_duration_sec: 554,
                 total_score: 783,
                 user_name: "u13",
                 wins_count: 3
               },
               %{
                 clan_rank: 1,
                 total_duration_sec: 760,
                 total_score: 692,
                 user_name: "u14",
                 wins_count: 2
               },
               %{
                 clan_rank: 1,
                 total_duration_sec: 800,
                 total_score: 409,
                 user_name: "u15",
                 wins_count: 1
               },
               %{
                 clan_rank: 2,
                 total_duration_sec: 310,
                 total_score: 714,
                 user_name: "u21",
                 wins_count: 0
               },
               %{
                 clan_rank: 2,
                 total_duration_sec: 332,
                 total_score: 572,
                 user_name: "u22",
                 wins_count: 0
               },
               %{
                 clan_rank: 2,
                 total_duration_sec: 554,
                 total_score: 445,
                 user_name: "u23",
                 wins_count: 0
               },
               %{
                 clan_rank: 2,
                 total_duration_sec: 760,
                 total_score: 321,
                 user_name: "u24",
                 wins_count: 0
               },
               %{
                 clan_rank: 2,
                 total_duration_sec: 800,
                 total_score: 123,
                 user_name: "u25",
                 wins_count: 0
               },
               %{
                 clan_rank: 3,
                 total_duration_sec: 180,
                 total_score: 210,
                 user_name: "u31",
                 wins_count: 1
               },
               %{
                 clan_rank: 3,
                 total_duration_sec: 200,
                 total_score: 192,
                 user_name: "u32",
                 wins_count: 1
               },
               %{
                 clan_rank: 3,
                 total_duration_sec: 220,
                 total_score: 175,
                 user_name: "u33",
                 wins_count: 1
               },
               %{
                 clan_rank: 3,
                 total_duration_sec: 240,
                 total_score: 158,
                 user_name: "u34",
                 wins_count: 1
               },
               %{
                 clan_rank: 3,
                 total_duration_sec: 260,
                 total_score: 140,
                 user_name: "u35",
                 wins_count: 1
               },
               %{
                 clan_rank: 4,
                 total_duration_sec: 180,
                 total_score: 105,
                 user_name: "u41",
                 wins_count: 0
               },
               %{
                 clan_rank: 4,
                 total_duration_sec: 200,
                 total_score: 77,
                 user_name: "u42",
                 wins_count: 0
               },
               %{
                 clan_rank: 4,
                 total_duration_sec: 220,
                 total_score: 52,
                 user_name: "u43",
                 wins_count: 0
               },
               %{
                 clan_rank: 4,
                 total_duration_sec: 240,
                 total_score: 32,
                 user_name: "u44",
                 wins_count: 0
               },
               %{
                 clan_rank: 5,
                 total_duration_sec: 290,
                 total_score: 59,
                 user_name: "u71",
                 wins_count: 0
               },
               %{
                 clan_rank: 6,
                 total_duration_sec: 16,
                 total_score: 18,
                 user_name: "u51",
                 wins_count: 1
               },
               %{
                 clan_rank: 6,
                 total_duration_sec: 18,
                 total_score: 15,
                 user_name: "u52",
                 wins_count: 1
               },
               %{
                 clan_rank: 6,
                 total_duration_sec: 20,
                 total_score: 12,
                 user_name: "u53",
                 wins_count: 1
               },
               %{
                 clan_rank: 7,
                 total_duration_sec: 1210,
                 total_score: 32,
                 user_name: "u81",
                 wins_count: 0
               }
             ] = TournamentResult.get_top_users_by_clan_ranking(tournament)

      assert [
               %{
                 level: "medium",
                 max: Decimal.new("260.00"),
                 min: Decimal.new("100.00"),
                 name: "t3",
                 p25: Decimal.new("140.00"),
                 p5: Decimal.new("108.00"),
                 p50: Decimal.new("180.00"),
                 p75: Decimal.new("236.00"),
                 p95: Decimal.new("252.00"),
                 round_position: 0,
                 task_id: task3.id,
                 wins_count: 9
               },
               %{
                 level: "hard",
                 max: Decimal.new("1200.00"),
                 min: Decimal.new("100.00"),
                 name: "t4",
                 p25: Decimal.new("300.00"),
                 p5: Decimal.new("130.00"),
                 p50: Decimal.new("600.00"),
                 p75: Decimal.new("1020.00"),
                 p95: Decimal.new("1140.00"),
                 round_position: 0,
                 task_id: task4.id,
                 wins_count: 7
               },
               %{
                 level: "easy",
                 max: Decimal.new("20.00"),
                 min: Decimal.new("10.00"),
                 name: "t2",
                 p25: Decimal.new("12.50"),
                 p5: Decimal.new("10.50"),
                 p50: Decimal.new("15.00"),
                 p75: Decimal.new("18.50"),
                 p95: Decimal.new("19.50"),
                 round_position: 0,
                 task_id: task2.id,
                 wins_count: 6
               },
               %{
                 level: "elementary",
                 max: Decimal.new("100.00"),
                 min: Decimal.new("100.00"),
                 name: "t1",
                 p25: Decimal.new("100.00"),
                 p5: Decimal.new("100.00"),
                 p50: Decimal.new("100.00"),
                 p75: Decimal.new("100.00"),
                 p95: Decimal.new("100.00"),
                 round_position: 0,
                 task_id: task1.id,
                 wins_count: 1
               }
             ] == TournamentResult.get_tasks_ranking(tournament)

      assert [
               %{clan_name: "c1", game_id: _, score: 600, user_id: _, user_name: "u11"},
               %{clan_name: "c1", game_id: _, score: 573, user_id: _, user_name: "u12"},
               %{clan_name: "c1", game_id: _, score: 518, user_id: _, user_name: "u13"},
               %{clan_name: "c1", game_id: _, score: 464, user_id: _, user_name: "u14"},
               %{clan_name: "c1", game_id: _, score: 409, user_id: _, user_name: "u15"},
               %{clan_name: "c1", game_id: _, score: 355, user_id: _, user_name: "u16"},
               %{clan_name: "c1", game_id: _, score: 300, user_id: _, user_name: "u17"}
             ] = TournamentResult.get_top_user_by_task_ranking(tournament, task4.id)

      assert [
               %{user_name: "u11", score: 280, clan_id: _, clan_name: "c1", game_id: _},
               %{user_name: "u12", score: 262, clan_id: _, clan_name: "c1", game_id: _},
               %{user_name: "u13", score: 245, clan_id: _, clan_name: "c1", game_id: _},
               %{user_name: "u14", score: 228, clan_id: _, clan_name: "c1", game_id: _},
               %{user_name: "u31", score: 210, clan_id: _, clan_name: "c3", game_id: _},
               %{user_name: "u32", score: 192, clan_id: _, clan_name: "c3", game_id: _},
               %{user_name: "u33", score: 175, clan_id: _, clan_name: "c3", game_id: _},
               %{user_name: "u34", score: 158, clan_id: _, clan_name: "c3", game_id: _},
               %{
                 user_name: "u35",
                 score: 140,
                 clan_id: _,
                 clan_name: "c3",
                 game_id: _,
                 user_id: _
               }
             ] = TournamentResult.get_top_user_by_task_ranking(tournament, task3.id)

      assert [
               %{user_name: "u11", score: 25, clan_id: _, clan_name: "c1", game_id: _},
               %{user_name: "u12", score: 22, clan_id: _, clan_name: "c1", game_id: _},
               %{user_name: "u13", score: 20, clan_id: _, clan_name: "c1", game_id: _},
               %{user_name: "u51", score: 18, clan_id: _, clan_name: "c5", game_id: _},
               %{user_name: "u52", score: 15, clan_id: _, clan_name: "c5", game_id: _},
               %{user_name: "u53", score: 12, clan_id: _, clan_name: "c5", game_id: _}
             ] = TournamentResult.get_top_user_by_task_ranking(tournament, task2.id)

      assert [
               %{
                 user_name: "u11",
                 user_id: _,
                 score: 200,
                 clan_id: _,
                 clan_name: "c1",
                 game_id: _,
                 clan_long_name: "l1"
               }
             ] = TournamentResult.get_top_user_by_task_ranking(tournament, task1.id)

      # Solve-time charts run from 0 to the task's time to solve (180s by default), stretched
      # when a solve took longer; every winning solve lands in exactly one bucket.
      assert_duration_distribution(TournamentResult.get_task_duration_distribution(tournament, task1.id), 180, 1)
      assert_duration_distribution(TournamentResult.get_task_duration_distribution(tournament, task2.id), 180, 6)
      assert_duration_distribution(TournamentResult.get_task_duration_distribution(tournament, task3.id), 260, 9)
      assert_duration_distribution(TournamentResult.get_task_duration_distribution(tournament, task4.id), 1200, 7)

      assert [
               %{
                 clan_name: "c1",
                 performance: 643,
                 player_count: 7,
                 radius: 7,
                 total_score: 4501
               },
               %{
                 clan_name: "c2",
                 performance: 374,
                 player_count: 6,
                 radius: 6,
                 total_score: 2246
               },
               %{clan_name: "c3", performance: 175, player_count: 5, radius: 5, total_score: 875},
               %{clan_name: "c4", performance: 66, player_count: 4, radius: 4, total_score: 266},
               %{clan_name: "c7", performance: 59, player_count: 1, radius: 1, total_score: 59},
               %{clan_name: "c5", performance: 15, player_count: 3, radius: 3, total_score: 45},
               %{clan_name: "c8", performance: 32, player_count: 1, radius: 1, total_score: 32},
               %{clan_name: "c6", performance: 9, player_count: 2, radius: 2, total_score: 18}
             ] = TournamentResult.get_clans_bubble_distribution(tournament)
    end

    test "get_top_user_by_task_ranking includes users without clan" do
      task = insert(:task, level: "easy", name: "solo")
      tournament = insert(:tournament, type: "swiss", ranking_type: "by_user")

      user_with_clan = insert(:user, name: "with-clan", clan_id: insert(:clan, name: "c1", long_name: "l1").id)
      user_without_clan = insert(:user, name: "without-clan")
      opponent = insert(:user, name: "opponent")

      insert_game(task, tournament, user_without_clan, opponent, 10, 100.0, 0.0)
      insert_game(task, tournament, user_with_clan, opponent, 20, 100.0, 0.0)

      TournamentResult.upsert_results(tournament)

      assert [
               %{
                 user_name: "without-clan",
                 clan_id: nil,
                 clan_name: nil,
                 clan_long_name: nil
               },
               %{
                 user_name: "with-clan",
                 clan_id: _,
                 clan_name: "c1",
                 clan_long_name: "l1"
               }
             ] = TournamentResult.get_top_user_by_task_ranking(tournament, task.id)
    end

    test "get_langs_distribution counts each player once, by the language of their latest game" do
      tournament = insert(:tournament, type: "swiss", ranking_type: "by_user")

      row = fn id, user_id, lang, score, percent ->
        %{
          id: id,
          tournament_id: tournament.id,
          user_id: user_id,
          user_name: "u#{user_id}",
          user_lang: lang,
          score: score,
          duration_sec: 10,
          round_position: 1,
          game_id: id,
          task_id: 1,
          level: "easy",
          result_percent: Decimal.new(percent),
          clan_id: nil,
          was_cheated: false
        }
      end

      Repo.insert_all(TournamentResult, [
        # u1 switched from python to dlang: counted as dlang, with both games' score.
        row.(9_000_001, 1, "python", 10, "100"),
        row.(9_000_002, 1, "dlang", 20, "100"),
        row.(9_000_003, 2, "dlang", 4, "50"),
        row.(9_000_004, 3, "python", 30, "100")
      ])

      assert [
               %{lang: "dlang", player_count: 2, total_score: 34, performance: 17, wins_count: 2},
               %{lang: "python", player_count: 1, total_score: 30, performance: 30, wins_count: 1}
             ] = TournamentResult.get_langs_distribution(tournament)
    end

    test "get_tasks_ranking sorts tasks by round position" do
      tournament = insert(:tournament, type: "swiss", ranking_type: "by_user")
      task_round_1 = insert(:task, level: "easy", name: "round-1")
      task_round_2 = insert(:task, level: "medium", name: "round-2")

      Repo.insert_all(TournamentResult, [
        %{
          tournament_id: tournament.id,
          user_id: 1,
          user_name: "u1",
          user_lang: "js",
          score: 10,
          duration_sec: 10,
          round_position: 1,
          game_id: 1,
          task_id: task_round_2.id,
          level: "medium",
          result_percent: Decimal.new("100"),
          clan_id: nil,
          was_cheated: false
        },
        %{
          tournament_id: tournament.id,
          user_id: 2,
          user_name: "u2",
          user_lang: "js",
          score: 20,
          duration_sec: 20,
          round_position: 0,
          game_id: 2,
          task_id: task_round_1.id,
          level: "easy",
          result_percent: Decimal.new("100"),
          clan_id: nil,
          was_cheated: false
        }
      ])

      task_round_1_id = task_round_1.id
      task_round_2_id = task_round_2.id

      assert [
               %{name: "round-1", round_position: 0, task_id: ^task_round_1_id},
               %{name: "round-2", round_position: 1, task_id: ^task_round_2_id}
             ] = TournamentResult.get_tasks_ranking(tournament)
    end

    defp insert_game(task, tournament, user1, user2, duration_sec, percent1, percent2) do
      state =
        if percent1 == 100.0 or percent2 == 100.0 do
          "game_over"
        else
          "timeout"
        end

      insert(:game,
        state: state,
        level: task.level,
        duration_sec: duration_sec,
        players: build_players(user1, user2, percent1, percent2),
        tournament_id: tournament.id,
        task: task
      )
    end

    defp build_players(user1, user2, p1, p2) do
      [
        %{
          id: user1.id,
          name: user1.name,
          clan_id: user1.clan_id,
          result_percent: p1,
          result: get_result(p1)
        },
        %{
          id: user2.id,
          name: user2.name,
          clan_id: user2.clan_id,
          result_percent: p2,
          result: get_result(p2)
        }
      ]
    end

    def get_result(100.0), do: "won"
    def get_result(_), do: "lost"
  end

  describe "static_base_score strategy" do
    setup do
      tournament =
        insert(:tournament,
          type: "swiss",
          ranking_type: "by_user",
          score_strategy: "static_base_score",
          round_timeout_seconds: 100,
          current_round_position: 0
        )

      task = insert(:task, level: "easy", base_score: 100, time_to_solve_sec: 100)
      {:ok, tournament: tournament, task: task}
    end

    # tournament_results.score is an integer column; the numeric score is truncated on insert.
    defp score_by_user(tournament) do
      TournamentResult
      |> where([tr], tr.tournament_id == ^tournament.id)
      |> Repo.all()
      |> Map.new(&{&1.user_id, &1.score})
    end

    test "fastest winner gets 2x, slower winner scales toward 1x at time_to_solve_sec, losers get 0.75",
         %{tournament: tournament, task: task} do
      fast = insert(:user, name: "fast")
      slow = insert(:user, name: "slow")
      loser1 = insert(:user, name: "loser1")
      loser2 = insert(:user, name: "loser2")

      # Same task, two winning games -> min_winner_time = 20, time_to_solve_sec = 100.
      insert_game(task, tournament, fast, loser1, 20, 100.0, 80.0)
      insert_game(task, tournament, slow, loser2, 60, 100.0, 40.0)

      TournamentResult.upsert_results(tournament)
      scores = score_by_user(tournament)

      # fast (min time): factor 1 + (100-20)/(100-20) = 2 -> 100 * 2 = 200
      assert scores[fast.id] == 200
      # slow: factor 1 + (100-60)/(100-20) = 1.5 -> 100 * 1.5 = 150
      assert scores[slow.id] == 150
      # losers: 0.75 * 100 * result_percent/100
      assert scores[loser1.id] == 60
      assert scores[loser2.id] == 30
    end

    test "winner slower than time_to_solve_sec is clamped to 1x",
         %{tournament: tournament} do
      fast = insert(:user, name: "fast")
      slow = insert(:user, name: "slow")
      task = insert(:task, level: "easy", base_score: 100, time_to_solve_sec: 30)

      # min_winner_time = 10, time_to_solve_sec = 30
      insert_game(task, tournament, fast, insert(:user, name: "l1"), 10, 100.0, 0.0)
      insert_game(task, tournament, slow, insert(:user, name: "l2"), 40, 100.0, 0.0)

      TournamentResult.upsert_results(tournament)
      scores = score_by_user(tournament)

      # fast: factor 2 -> 200
      assert scores[fast.id] == 200
      # slow (40s > 30s time_to_solve): factor clamps to 1 -> 100
      assert scores[slow.id] == 100
    end

    test "stores both calculated scores in the live match player results",
         %{tournament: tournament, task: task} do
      winner = insert(:user, name: "winner")
      loser = insert(:user, name: "loser")
      game = insert_game(task, tournament, winner, loser, 20, 100.0, 80.0)
      matches_table = Matches.create_table(tournament.id)
      live_tournament = %{tournament | matches_table: matches_table}

      Matches.put_match(live_tournament, %Match{
        id: 7,
        game_id: game.id,
        round_position: tournament.current_round_position,
        player_ids: [winner.id, loser.id],
        player_results: %{
          winner.id => %{result: "won", result_percent: 100.0},
          loser.id => %{result: "lost", result_percent: 80.0}
        },
        state: "game_over"
      })

      TournamentResult.upsert_results(live_tournament)

      match = Matches.get_match(live_tournament, 7)
      assert match.player_results[winner.id].score == 200
      assert match.player_results[loser.id].score == 60
    end

    test "ladder winner score is match-local and matches the immediate formula",
         %{tournament: tournament, task: task} do
      winner = insert(:user, name: "ladder-winner")
      loser = insert(:user, name: "ladder-loser")
      ladder = %{tournament | type: "ladder"}

      insert_game(task, ladder, winner, loser, 20, 100.0, 80.0)
      TournamentResult.upsert_results(ladder)
      scores = score_by_user(ladder)

      # winner: 100 * (2 - 20/100) = 180; loser: 100 * 0.75 * 80% = 60
      assert scores[winner.id] == 180
      assert scores[loser.id] == 60
    end

    test "timeout (both lost) scores 0.5 * base_score * result_percent / 100",
         %{tournament: tournament, task: task} do
      u1 = insert(:user, name: "to-1")
      u2 = insert(:user, name: "to-2")

      # neither reached 100% -> insert_game marks the game as "timeout"
      insert_game(task, tournament, u1, u2, 100, 40.0, 60.0)

      TournamentResult.upsert_results(tournament)
      scores = score_by_user(tournament)

      assert scores[u1.id] == 20
      assert scores[u2.id] == 30
    end

    test "cheater scores 0, the honest loser to a cheater gets full base_score as compensation" do
      task = insert(:task, level: "easy", base_score: 100, time_to_solve_sec: 100)
      cheater = insert(:user, name: "cheater")
      fair = insert(:user, name: "fair")

      tournament =
        insert(:tournament,
          type: "swiss",
          ranking_type: "by_user",
          score_strategy: "static_base_score",
          round_timeout_seconds: 100,
          current_round_position: 0,
          cheater_ids: [cheater.id]
        )

      # Cheater "won" (100%), honest player lost with 80% tests.
      insert_game(task, tournament, cheater, fair, 20, 100.0, 80.0)

      TournamentResult.upsert_results(tournament)
      scores = score_by_user(tournament)

      assert scores[cheater.id] == 0
      assert scores[fair.id] == 100
    end
  end

  describe "remaining result branches" do
    test "returns an unknown score strategy unchanged" do
      tournament = insert(:tournament, score_strategy: "future_strategy")
      assert TournamentResult.upsert_results(tournament) == tournament
    end

    test "builds clan-enabled user ranking and excludes cheated rows" do
      clan = insert(:clan, name: "Ranking clan")
      tournament = insert(:tournament, ranking_type: "by_user")
      honest = insert(:user, clan_id: clan.id)
      cheater = insert(:user, clan_id: clan.id)
      honest_id = honest.id

      insert(:tournament_result,
        tournament_id: tournament.id,
        user_id: honest.id,
        user_name: honest.name,
        clan_id: clan.id,
        score: 20,
        duration_sec: 5,
        was_cheated: false
      )

      insert(:tournament_result,
        tournament_id: tournament.id,
        user_id: cheater.id,
        user_name: cheater.name,
        clan_id: clan.id,
        score: 100,
        duration_sec: 1,
        was_cheated: true
      )

      assert %{clan: "Ranking clan", place: 1, score: 20} =
               TournamentResult.get_user_ranking(tournament)[honest_id]
    end

    test "static base score tolerates a live table without the matching game" do
      tournament =
        insert(:tournament,
          type: "swiss",
          ranking_type: "by_user",
          score_strategy: "static_base_score",
          current_round_position: 0
        )

      task = insert(:task, level: "easy", base_score: 100, time_to_solve_sec: nil)
      winner = insert(:user)
      loser = insert(:user)
      insert_game(task, tournament, winner, loser, 20, 100.0, 0.0)

      matches_table = Matches.create_table(tournament.id)
      live_tournament = %{tournament | matches_table: matches_table}

      assert TournamentResult.upsert_results(live_tournament) == live_tournament
      assert TournamentResult.get_user_ranking(tournament)[winner.id].score > 100
      assert Matches.get_matches(live_tournament) == []
    end

    test "awards the final paid place for every season grade" do
      for {grade, places} <- [{"challenger", 4}, {"pro", 7}, {"masters", 10}, {"grand_slam", 11}] do
        tournament = insert(:tournament, type: "swiss", ranking_type: "by_user", grade: grade)
        users = insert_list(places, :user)

        rows =
          users
          |> Enum.with_index(1)
          |> Enum.map(fn {user, place} ->
            %{
              tournament_id: tournament.id,
              user_id: user.id,
              user_name: user.name,
              user_lang: "js",
              score: places - place + 1,
              duration_sec: place,
              round_position: 0,
              game_id: place,
              task_id: place,
              level: "easy",
              result_percent: Decimal.new("100"),
              clan_id: nil,
              was_cheated: false
            }
          end)

        Repo.insert_all(TournamentResult, rows)
        TournamentUserResult.upsert_results(tournament)

        assert %{points: 2} =
                 Repo.get_by!(TournamentUserResult,
                   tournament_id: tournament.id,
                   user_id: List.last(users).id
                 )
      end
    end

    test "handles open, unknown, and nil-cheater tournament result modes" do
      user = insert(:user)
      tournament = insert(:tournament, type: "swiss", ranking_type: "by_user", grade: "open")

      Repo.insert!(%TournamentResult{
        tournament_id: tournament.id,
        user_id: user.id,
        user_name: user.name,
        score: 1,
        duration_sec: 1,
        result_percent: Decimal.new("100"),
        was_cheated: false
      })

      assert %{points: 0} =
               tournament
               |> Map.put(:cheater_ids, nil)
               |> TournamentUserResult.upsert_results()
               |> then(fn _ -> Repo.get_by!(TournamentUserResult, tournament_id: tournament.id, user_id: user.id) end)

      unsupported = %{type: "individual", ranking_type: "by_user"}
      assert TournamentUserResult.upsert_results(unsupported) == unsupported
    end
  end

  defp assert_duration_distribution(buckets, scale_max, solves) do
    assert hd(buckets).start == 0
    assert List.last(buckets).end == scale_max
    assert length(buckets) <= 20

    buckets
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.each(fn [left, right] -> assert left.end == right.start end)

    assert buckets |> Enum.map(& &1.wins_count) |> Enum.sum() == solves
  end
end
