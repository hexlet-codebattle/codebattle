defmodule Codebattle.Game.Engine do
  @moduledoc false
  import Codebattle.Game.Auth
  import Codebattle.Game.Helpers

  alias Codebattle.Bot
  alias Codebattle.Chat
  alias Codebattle.CodeCheck
  alias Codebattle.CssTask
  alias Codebattle.Game
  alias Codebattle.Game.BotDetection
  alias Codebattle.Playbook
  alias Codebattle.Repo
  alias Codebattle.SqlTask
  alias Codebattle.User
  alias Codebattle.UserGame

  require Logger

  @default_timeout div(to_timeout(minute: 30), 1000)
  @max_timeout div(to_timeout(hour: 2), 1000)

  def create_game(%{task: %{type: expriment_type}} = params) when expriment_type in ["css", "sql"] do
    locked = Map.get(params, :locked, false)
    award = Map.get(params, :award, nil)
    use_chat = Map.get(params, :use_chat, true)
    use_timer = Map.get(params, :use_timer, true)
    state = "playing"
    type = params[:type] || "duo"
    mode = params[:mode] || "standard"
    use_ai = if mode == "training", do: false, else: Map.get(params, :use_ai, true)
    visibility_type = params[:visibility_type] || "public"
    timeout_seconds = params[:timeout_seconds] || @default_timeout
    [creator | _] = params.players
    opponent = Bot.Context.build()
    tournament_id = params[:tournament_id]

    module =
      if expriment_type == "css" do
        CssTask
      else
        SqlTask
      end

    task = module.create_empty(creator.id)

    players = build_players([creator, opponent], task, creator)

    game_params =
      put_task(
        %{
          state: state,
          level: task.level,
          locked: locked,
          award: award,
          use_chat: use_chat,
          use_ai: use_ai,
          use_timer: use_timer,
          ref: params[:ref],
          round_id: params[:round_id],
          task_type: task.type,
          mode: mode,
          type: type,
          visibility_type: visibility_type,
          timeout_seconds: min(timeout_seconds, @max_timeout),
          tournament_id: tournament_id,
          players: players,
          player_ids: Enum.map(players, & &1.id),
          starts_at: TimeHelper.utc_now()
        },
        task
      )

    with :ok <- check_auth(players, mode, tournament_id),
         {:ok, game} <- insert_game(game_params),
         game = fill_virtual_fields(game),
         game = mark_as_live(game),
         {:ok, _} <- Game.GlobalSupervisor.start_game(game),
         :ok <- start_timeout_timer(game),
         :ok <- broadcast_game_created(game) do
      {:ok, game}
    end
  end

  def create_game(params) do
    # TODO: add support for tags
    task =
      params[:task] ||
        Codebattle.Task.get_task_by_level(params[:level] || get_random_level())

    locked = Map.get(params, :locked, false)
    award = Map.get(params, :award, nil)
    use_chat = Map.get(params, :use_chat, true)
    use_timer = Map.get(params, :use_timer, true)
    state = params[:state] || get_state_from_params(params)
    type = params[:type] || "duo"
    mode = params[:mode] || "standard"
    use_ai = if mode == "training", do: false, else: Map.get(params, :use_ai, true)
    # TODO: show it only after game finished
    # award_text = params[:award_text]
    visibility_type = params[:visibility_type] || "public"
    timeout_seconds = params[:timeout_seconds] || @default_timeout
    [creator | _] = params.players
    tournament_id = params[:tournament_id]
    players = build_players(params.players, task, creator)

    with :ok <- check_auth(players, mode, tournament_id),
         {:ok, game} <-
           insert_game(%{
             state: state,
             level: task.level,
             locked: locked,
             award: award,
             use_chat: use_chat,
             use_ai: use_ai,
             use_timer: use_timer,
             ref: params[:ref],
             round_id: params[:round_id],
             round_position: params[:round_position],
             mode: mode,
             type: type,
             visibility_type: visibility_type,
             timeout_seconds: min(timeout_seconds, @max_timeout),
             tournament_id: tournament_id,
             task: task,
             task_type: task.type,
             players: players,
             player_ids: Enum.map(players, & &1.id),
             starts_at: TimeHelper.utc_now()
           }),
         game = fill_virtual_fields(game),
         game = mark_as_live(game),
         {:ok, _} <- Game.GlobalSupervisor.start_game(game),
         :ok <- maybe_fire_playing_game_side_effects(game),
         :ok <- broadcast_game_created(game) do
      {:ok, game}
    end
  end

  # for tournaments games to decrease db queries
  def bulk_create_games(games_params) do
    now = TimeHelper.utc_now()

    to_insert =
      Enum.map(games_params, fn params ->
        type = params[:type] || "duo"
        mode = params[:mode] || "standard"
        visibility_type = params[:visibility_type] || "public"

        task =
          params[:task] ||
            Codebattle.Task.get_task_by_level(params[:level] || get_random_level())

        %{
          level: task.level,
          mode: mode,
          players: build_players(params.players, task),
          player_ids: Enum.map(params.players, & &1.id),
          ref: params[:ref],
          round_id: params[:round_id],
          grade: params[:grade],
          round_position: params[:round_position],
          starts_at: now,
          state: params.state,
          task_id: task.id,
          task_type: task.type,
          timeout_seconds: min(params.timeout_seconds, @max_timeout),
          tournament_id: params.tournament_id,
          type: type,
          use_chat: Map.get(params, :use_chat, true),
          use_ai: Map.get(params, :use_ai, true),
          use_timer: params.use_timer,
          visibility_type: visibility_type,
          inserted_at: now,
          updated_at: now
        }
      end)

    Game
    |> Repo.insert_all(to_insert, returning: true)
    |> then(fn {_count, games} -> games end)
    |> Enum.zip(games_params)
    |> Enum.map(fn {game, params} ->
      game = fill_virtual_fields(game)
      game = mark_as_live(game)
      # The row may have fallen back to a task by level; the live game must carry that same task.
      game = Map.put(game, :task, params[:task] || (game.task_id && Codebattle.Task.get(game.task_id)))
      game = Map.put(game, :locked, params[:locked] || false)
      game = Map.put(game, :award, params[:award])
      {:ok, _} = Game.GlobalSupervisor.start_game(game)
      :ok = maybe_fire_playing_game_side_effects(game)
      broadcast_game_created(game)
      game
    end)
  end

  def join_game(game, user) do
    now = TimeHelper.utc_now()

    with :ok <- check_auth(user, game.mode, game.tournament_id),
         players = game.players ++ [Game.Player.build(user, %{task: get_game_task(game)})],
         {:ok, {_old_game_state, game}} <-
           fire_transition(game.id, :join, %{
             players: players,
             starts_at: now
           }),
         update_game!(game, %{
           players: players,
           player_ids: Enum.map(players, & &1.id),
           state: "playing",
           starts_at: now,
           task_id: task_id(game.task),
           css_task_id: task_id(game.css_task),
           sql_task_id: task_id(game.sql_task),
           task_type: game.task_type
         }),
         :ok <- maybe_fire_playing_game_side_effects(game),
         :ok <- broadcast_game_updated(game) do
      {:ok, game}
    end
  end

  def check_result(game, params) do
    cond do
      # Only players may submit; otherwise a spectator's passing check would finish the game
      # with every real player marked as lost.
      !player?(game, params.user.id) ->
        {:error, :not_a_player}

      # The UI locks a banned player's editor, but the server must reject the check too:
      # otherwise a banned or kicked tournament player could still win the game.
      banned_player?(game, params.user.id) ->
        {:error, :banned}

      game.state == "timeout" ->
        post_timeout_check(game, params)

      timeout_expired?(game) ->
        with {:ok, _game} <- trigger_timeout(game) do
          {:error, :game_timeout}
        end

      true ->
        do_check_result(game, params)
    end
  end

  defp banned_player?(game, user_id), do: Enum.any?(game.players, &(&1.id == user_id and &1.is_banned))

  # After a timeout the game process stays alive for `post_timeout_minutes/1`, and until it is
  # terminated players may still check their solution. The check changes nothing: no FSM
  # transition, no playbook records, no global events — game results, tournament scores
  # (computed from the stored players) and ratings stay as they were at the timeout.
  defp post_timeout_check(game, %{user: user, editor_text: editor_text, editor_lang: editor_lang}) do
    cond do
      !player?(game, user.id) ->
        {:error, :not_a_player}

      FunWithFlags.enabled?(:post_timeout_check_disabled) ->
        {:error, :game_timeout}

      true ->
        check_result =
          CodeCheck.check_solution(get_game_task(game), editor_text, editor_lang, %{
            user_id: user.id,
            game_id: game.id,
            tournament_id: game.tournament_id
          })

        {:ok, game, %{check_result: check_result, solution_status: false, post_timeout: true}}
    end
  end

  defp do_check_result(game, params) do
    %{user: user, editor_text: editor_text, editor_lang: editor_lang} = params

    # TODO: maybe drop editor_text here
    Game.Server.update_playbook(game.id, :start_check, %{
      id: user.id,
      editor_text: editor_text,
      editor_lang: editor_lang
    })

    Codebattle.PubSub.broadcast("game:check_started", %{
      game: game,
      user_id: user.id
    })

    check_result =
      CodeCheck.check_solution(get_game_task(game), editor_text, editor_lang, %{
        user_id: user.id,
        game_id: game.id,
        tournament_id: game.tournament_id
      })

    # TODO: maybe drop editor_text here
    Codebattle.PubSub.broadcast("game:check_completed", %{
      game: game,
      user_id: user.id,
      check_result: check_result
    })

    Game.Server.update_playbook(game.id, :check_complete, %{
      id: user.id,
      check_result: check_result,
      editor_text: editor_text,
      editor_lang: editor_lang
    })

    case check_result.status do
      "ok" ->
        {:ok, {old_game_state, new_game}} =
          fire_transition(game.id, :check_success, %{
            id: user.id,
            check_result: check_result,
            editor_text: editor_text,
            editor_lang: editor_lang
          })

        case {old_game_state, new_game.state} do
          {"playing", "game_over"} ->
            Game.Server.update_playbook(game.id, :game_over, %{
              id: user.id,
              lang: editor_lang
            })

            {:ok, _game} = store_result!(new_game, params)

            Codebattle.PubSub.broadcast("game:finished", %{game: new_game})
            BotDetection.schedule_analysis_after_game(new_game)

            store_playbook_async(new_game)

            {:ok, new_game, %{check_result: check_result, solution_status: true}}

          _ ->
            {:ok, new_game, %{check_result: check_result, solution_status: false}}
        end

      _ ->
        {:ok, {_old_game_state, new_game}} =
          fire_transition(game.id, :check_failure, %{
            id: user.id,
            check_result: check_result,
            editor_text: editor_text,
            editor_lang: editor_lang
          })

        {:ok, new_game, %{check_result: check_result, solution_status: false}}
    end
  end

  def give_up(game, user) do
    if player?(game, user.id), do: do_give_up(game, user), else: {:error, :not_a_player}
  end

  defp do_give_up(game, user) do
    case fire_transition(game.id, :give_up, %{id: user.id}) do
      {:ok, {_old_game_state, new_game}} ->
        {:ok, _game} = store_result!(new_game)
        Codebattle.PubSub.broadcast("game:finished", %{game: new_game})
        BotDetection.schedule_analysis_after_game(new_game)
        store_playbook_async(new_game)
        {:ok, new_game}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def cancel_game(game, user) do
    with %Game.Player{} = player <- get_player(game, user.id),
         :ok <- player_can_cancel_game?(game, player) do
      update_game!(game, %{state: "canceled"})
      # Terminated as canceled, so open game pages show the canceled screen.
      terminate_game(%{game | state: "canceled"})
    end
  end

  @spec terminate_game(game_id :: integer | Game.t()) :: :ok
  def terminate_game(game_id) when is_integer(game_id) do
    Game.GlobalSupervisor.terminate_game(game_id)
    :ok
  end

  def terminate_game(%Game{} = game) do
    if game.is_live do
      Game.GlobalSupervisor.terminate_game(game.id)

      if game.tournament_id do
        :noop
      else
        Codebattle.PubSub.broadcast("game:terminated", %{game: game})
        # Lobby chat invites to this game (posted on creation) would now lead nowhere.
        Chat.delete_game_messages(:lobby, game.id, game.player_ids)
      end

      :ok
    else
      :ok
    end
  end

  def rematch_send_offer(%{is_bot: true} = game, _user), do: start_rematch(game)

  def rematch_send_offer(game, user) do
    case fire_transition(game.id, :rematch_send_offer, %{player_id: user.id}) do
      {:ok, {_old_game_state, %{rematch_state: "accepted"} = game}} -> start_rematch(game)
      {:ok, {_old_game_state, game}} -> {:rematch_status_updated, game}
      {:error, reason} -> {:error, reason}
    end
  end

  defp start_rematch(game) do
    case create_rematch_game(game) do
      {:ok, new_game} ->
        if is_nil(game.tournament_id) do
          :ok = Chat.copy_messages({:game, game.id}, {:game, new_game.id})
        end

        Game.GlobalSupervisor.terminate_game(game.id)
        {:rematch_accepted, new_game}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def rematch_cancel(game, user) do
    case fire_transition(game.id, :rematch_cancel, %{player_id: user.id}) do
      {:ok, {_old_game_state, new_game}} -> {:rematch_status_updated, new_game}
      {:error, reason} -> {:error, reason}
    end
  end

  def rematch_reject(game) do
    case fire_transition(game.id, :rematch_reject) do
      {:ok, {_old_game_state, new_game}} -> {:rematch_status_updated, new_game}
      {:error, reason} -> {:error, reason}
    end
  end

  def unlock_game(game) do
    fire_transition(game.id, :unlock_game)
  end

  def update_editor_data(game, %{id: user_id} = params) do
    if player?(game, user_id), do: do_update_editor_data(game, params), else: {:error, :not_a_player}
  end

  defp do_update_editor_data(game, params) do
    case fire_transition(game.id, :update_editor_data, params) do
      {:ok, {_old_game_state, game}} -> {:ok, game}
      {:error, reason} -> {:error, reason}
    end
  end

  def store_playbook_async(game) do
    {:ok, playbook_records} = Game.Server.get_playbook_records(game.id)

    if Application.get_env(:codebattle, :store_playbook_async) do
      Task.start(fn ->
        Playbook.Context.store_playbook(playbook_records, game.id)
      end)
    else
      Playbook.Context.store_playbook(playbook_records, game.id)
    end
  end

  def store_result!(game, params \\ %{}) do
    Repo.transaction(fn ->
      Enum.each(game.players, fn player ->
        create_user_game!(%{
          game_id: game.id,
          is_bot: player.is_bot,
          user_id: if(player.is_guest, do: User.guest_id(), else: player.id),
          result: player.result,
          creator: player.creator,
          rating: player.rating,
          rating_diff: player.rating_diff,
          lang: player.editor_lang,
          playbook_id: Map.get(player, :playbook_id)
        })

        update_user!(player, game)
      end)

      update_game!(game, %{
        state: get_state(game),
        players: get_players(game),
        duration_sec: params[:duration_sec] || game.duration_sec,
        finishes_at: game.finishes_at
      })
    end)
  end

  defp update_user!(%{is_guest: true}, _game), do: :noop
  defp update_user!(%{is_bot: true}, _game), do: :noop

  defp update_user!(player, %Game{task_type: "sql"}) do
    User
    |> Repo.get!(player.id)
    |> User.rating_changeset(%{
      rating: player.rating,
      db_type: player.editor_lang
    })
    |> Repo.update!()
  end

  defp update_user!(player, %Game{task_type: "css"}) do
    User
    |> Repo.get!(player.id)
    |> User.rating_changeset(%{
      rating: player.rating,
      style_lang: player.editor_lang
    })
    |> Repo.update!()
  end

  defp update_user!(player, _game) do
    User
    |> Repo.get!(player.id)
    |> User.rating_changeset(%{
      rating: player.rating,
      lang: player.editor_lang
    })
    |> Repo.update!()
  end

  @spec update_game!(Game.t(), map()) :: Game.t()
  def update_game!(%Game{} = game, params) do
    params =
      if Map.has_key?(params, :players) do
        Map.put(params, :players, sanitize_players(params.players))
      else
        params
      end

    case Repo.get(Game, game.id) do
      nil ->
        game

      game ->
        game
        |> Game.changeset(params)
        |> Repo.update!()
    end
  end

  def create_user_game!(params) do
    %UserGame{} |> UserGame.changeset(params) |> Repo.insert!()
  end

  def toggle_ban_player(%Game{} = game, player_id) do
    case fire_transition(game.id, :toggle_ban_player, %{id: player_id}) do
      {:ok, {_old_game_state, new_game}} -> {:ok, new_game}
      {:error, reason} -> {:error, reason}
    end
  end

  def trigger_timeout(%Game{state: "game_over"} = game) do
    terminate_game_after(game, 1)
    {:ok, game}
  end

  def trigger_timeout(%Game{} = game) do
    Logger.debug("Trigger timeout for game: #{game.id}")

    case fire_transition(game.id, :timeout, %{}) do
      {:ok, {old_game_state, new_game}} ->
        {:ok, maybe_finalize_timeout(game, old_game_state, new_game)}

      {:error, :handoff_in_progress} ->
        {:error, :handoff_in_progress}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp maybe_finalize_timeout(game, old_game_state, %{state: "timeout"} = new_game)
       when old_game_state in ["waiting_opponent", "playing"] do
    updated_game =
      update_game!(new_game, %{
        state: get_state(new_game),
        players: get_players(new_game),
        duration_sec: new_game.duration_sec,
        finishes_at: new_game.finishes_at
      })

    Codebattle.PubSub.broadcast("game:finished", %{game: updated_game})
    BotDetection.schedule_analysis_after_game(updated_game)
    terminate_game_after(game, post_timeout_minutes(game))
    store_playbook_async(game)
    updated_game
  end

  defp maybe_finalize_timeout(_game, _old_game_state, new_game), do: new_game

  # How long a timed-out game process lives on; players can check solutions meanwhile.
  def post_timeout_minutes(%{tournament_id: tournament_id}) when not is_nil(tournament_id), do: 1
  def post_timeout_minutes(_game), do: 15

  defp maybe_fire_playing_game_side_effects(%{state: "playing"} = game) do
    init_playbook(game)
    run_bots(game)
    start_timeout_timer(game)
    :ok
  end

  defp maybe_fire_playing_game_side_effects(_game), do: :ok

  defp init_playbook(game) do
    Game.Server.init_playbook(game.id)
  end

  defp run_bots(%{type: "solo"}), do: :noop
  defp run_bots(game), do: Bot.Context.start_bots(game)

  defp start_timeout_timer(game) do
    Game.TimeoutServer.start_timer(game.id, game.timeout_seconds)
  end

  defp broadcast_game_created(game) do
    Codebattle.PubSub.broadcast("game:created", %{game: game})
    :ok
  end

  defp broadcast_game_updated(game) do
    Codebattle.PubSub.broadcast("game:updated", %{game: game})
    :ok
  end

  defp terminate_game_after(game, minutes) do
    Game.TimeoutServer.terminate_after(game.id, minutes)
  end

  defp insert_game(params) do
    %Game{}
    |> Game.changeset(params)
    |> Repo.insert()
  end

  defp create_rematch_game(game) do
    create_game(%{
      level: game.level,
      type: game.type,
      mode: game.mode,
      visibility_type: game.visibility_type,
      timeout_seconds: game.timeout_seconds,
      task_type: game.task_type,
      players: game.players,
      state: "playing"
    })
  end

  defp get_state_from_params(%{type: "solo", players: [_user]}), do: "playing"
  defp get_state_from_params(%{players: [_user1, _user2]}), do: "playing"
  defp get_state_from_params(%{players: [_user]}), do: "waiting_opponent"

  defp get_random_level, do: Enum.random(Codebattle.Task.levels())

  defp check_auth(_, "training", _), do: :ok
  defp check_auth(_, _, tournament_id) when not is_nil(tournament_id), do: :ok
  defp check_auth(players, "standard", _), do: player_can_play_game?(players)

  defp fire_transition(game_id, transition, params \\ %{})

  defp fire_transition(game_id, transition, params) do
    Game.Server.fire_transition(game_id, transition, params)
  end

  defp build_players(players, task, creator \\ nil) do
    Enum.map(players, fn player ->
      Game.Player.build(player, %{
        creator: creator && player.id == creator.id,
        task: task
      })
    end)
  end

  defp sanitize_players(players) do
    Enum.map(players, fn player ->
      editor_text = Utils.sanitize_jsonb(player.editor_text)

      player
      |> Map.take([
        :id,
        :result,
        :result_percent,
        :name,
        :clan_id,
        :is_bot,
        :lang,
        :editor_lang,
        :rating,
        :rating_diff,
        :rank
      ])
      |> Map.put(:editor_text, editor_text)
    end)
  end

  defp put_task(params, %CssTask{} = task), do: Map.put(params, :css_task, task)
  defp put_task(params, %SqlTask{} = task), do: Map.put(params, :sql_task, task)

  # Live games hold task structs (atom keys); `Map.get(task, "id")` used to null the DB task_id on join.
  defp task_id(%{id: id}), do: id
  defp task_id(%{"id" => id}), do: id
  defp task_id(_task), do: nil

  defp get_game_task(%{task_type: "css"} = game), do: game.css_task
  defp get_game_task(%{task_type: "sql"} = game), do: game.sql_task
  defp get_game_task(game), do: game.task
end
