defmodule CodebattleWeb.GameChannel do
  @moduledoc false
  use CodebattleWeb, :channel

  alias Codebattle.AI.Advisor
  alias Codebattle.AI.Proxy
  alias Codebattle.Game.Context
  alias Codebattle.Game.Server
  alias Codebattle.Tournament
  alias Codebattle.User.AISettings
  alias CodebattleWeb.Api.GameView

  require Logger

  @telemetry_limit_window_ms 10_000
  @max_editor_summaries_per_window 20
  @max_editor_summary_events_per_window 2_000

  @ai_hint_quota 10
  @ai_cooldown_seconds 8
  @ai_max_prompt_length 500
  @ai_max_test_output_length 2_000

  # Hard upper bound for a single AI hint request. The HTTP client already has
  # a timeout, but a provider that keeps the connection open can still leave the
  # task hanging forever, which would leave the game stuck in `ai_processing?`
  # (infinite spinner, no hint or error). This backstop guarantees the task
  # always resolves so the spinner is always stopped.
  defp ai_request_timeout, do: Application.get_env(:codebattle, :ai_request_timeout, 30_000)

  def join("game:" <> game_id, _payload, socket) do
    game = Context.get_game!(game_id)

    Codebattle.PubSub.subscribe("game:#{game.id}")

    if FunWithFlags.enabled?(:async_game_score_on_join) do
      send(self(), :load_head_to_head)
    end

    if game.tournament_id && !socket.assigns.current_user.is_bot do
      join_tournament_game(game, socket, game_id)
    else
      join_regular_game(game, socket, game_id)
    end
  rescue
    e ->
      Logger.error(inspect(e))
      Logger.error(Exception.format_stacktrace(__STACKTRACE__))
      {:ok, %{error: "Game not found"}, socket}
  end

  defp join_regular_game(game, socket, game_id) do
    head_to_head = maybe_fetch_head_to_head(game)

    {:ok,
     %{
       game: GameView.render_game(game, head_to_head),
       ai: ai_join_payload(game, socket.assigns.current_user)
     },
     socket
     |> assign(game_id: game_id, tournament_id: nil, follow_id: nil, banned?: false)
     |> assign_editor_summary_rate_limit()
     |> assign_ai_state()}
  end

  defp join_tournament_game(game, socket, game_id) do
    player_ids = Enum.map(game.players, & &1.id)
    user_id = socket.assigns.current_user.id
    is_player? = user_id in player_ids
    tournament = Tournament.Context.get_tournament_info(game.tournament_id)
    head_to_head = maybe_fetch_head_to_head(game)

    {follow_id, active_game_id} =
      get_follow_and_active_game_id(tournament, user_id, player_ids, game.tournament_id)

    Codebattle.PubSub.subscribe("tournament:#{game.tournament_id}:common")

    current_player =
      if is_player? do
        Tournament.Helpers.get_player(tournament, user_id)
      end

    ranking = ranking_around(tournament, current_player)

    in_main_draw =
      match?(%{draw_index: draw_index, max_draw_index: draw_index}, current_player)

    game_params =
      game
      |> GameView.render_game(head_to_head)
      |> Map.put(:hide_banned_player_controls, !!Map.get(tournament, :exclude_banned_players))

    {:ok,
     %{
       active_game_id: active_game_id,
       game: game_params,
       ai: ai_join_payload(game, socket.assigns.current_user),
       current_player: current_player,
       in_main_draw: in_main_draw,
       tournament: %{
         event_id: tournament.event_id,
         tournament_id: game.tournament_id,
         ranking: ranking,
         live_games: live_games(tournament),
         state: tournament.state,
         type: tournament.type,
         meta: Tournament.Helpers.public_meta(tournament.meta),
         break_state: tournament.break_state,
         last_round_started_at: tournament.last_round_started_at,
         last_round_ended_at: tournament.last_round_ended_at,
         next_round_at: Map.get(tournament, :next_round_at),
         # The round this game belongs to; the tournament may have moved on since it started.
         game_round_position: Map.get(game, :round_position),
         round_durations: Map.get(tournament, :round_durations),
         server_time: DateTime.utc_now(:millisecond),
         break_duration_seconds: tournament.break_duration_seconds,
         current_round_timeout_seconds: Tournament.Helpers.current_round_timeout_seconds(tournament),
         task_ids: tournament.task_ids,
         rounds_limit: tournament.rounds_limit,
         current_round_position: tournament.current_round_position
       }
     },
     socket
     |> assign(
       tournament_id: game.tournament_id,
       banned?: match?(%{state: "banned"}, current_player),
       game_id: game_id,
       follow_id: follow_id
     )
     |> assign_editor_summary_rate_limit()
     |> assign_ai_state()}
  end

  # The top five plus the viewer's own row (when they play in this tournament).
  defp ranking_around(tournament, current_player) do
    entries =
      tournament
      |> Tournament.Ranking.get_first(5)
      |> Enum.concat([Tournament.Ranking.get_by_player(tournament, current_player)])
      |> Enum.filter(& &1)
      |> Enum.uniq_by(& &1.id)

    %{entries: entries}
  end

  # Keep the sidebar small and send only the public player fields it displays.
  defp live_games(tournament) do
    tournament
    |> Tournament.Helpers.get_matches("playing")
    |> Enum.reject(&is_nil(&1.game_id))
    |> Enum.sort_by(& &1.id, :desc)
    |> Enum.take(5)
    |> Enum.map(fn match ->
      players =
        tournament
        |> Tournament.Helpers.get_players(match.player_ids)
        |> Enum.reject(&is_nil/1)
        |> Enum.map(&Map.take(&1, [:id, :name, :lang]))

      %{game_id: match.game_id, players: players}
    end)
  end

  defp maybe_fetch_head_to_head(game) do
    if FunWithFlags.enabled?(:async_game_score_on_join) do
      nil
    else
      Context.fetch_head_to_head(game)
    end
  end

  defp get_follow_and_active_game_id(tournament, user_id, player_ids, tournament_id) do
    if user_id in player_ids do
      Codebattle.PubSub.subscribe("tournament:#{tournament_id}:player:#{user_id}")

      active_game_id = Tournament.Helpers.get_active_game_id(tournament, user_id)

      {user_id, active_game_id}
    else
      {nil, nil}
    end
  end

  def terminate(_reason, socket) do
    {:noreply, socket}
  end

  def handle_in("editor:lang", payload, socket) do
    game_id = socket.assigns.game_id

    game = Context.get_game!(game_id)
    user = socket.assigns.current_user

    %{"lang_slug" => lang_slug} = payload

    Codebattle.PubSub.broadcast(
      "game:editor_lang_changed",
      %{game_id: game.id, user_id: user.id, editor_lang: lang_slug}
    )

    {:noreply, socket}
  end

  def handle_in("editor:data", payload, socket) do
    game_id = socket.assigns.game_id
    user = socket.assigns.current_user

    %{"editor_text" => editor_text, "lang_slug" => lang_slug} = payload

    case Context.update_editor_data(game_id, user, editor_text, lang_slug) do
      {:ok, _game} ->
        broadcast_from!(socket, "editor:data", %{
          user_id: user.id,
          lang_slug: lang_slug,
          editor_text: editor_text
        })

        {:noreply, socket}

      {:error, reason} ->
        {:reply, {:error, %{reason: reason}}, socket}
    end
  end

  def handle_in("editor:summary", payload, socket) do
    if socket.assigns.current_user.is_bot or socket.assigns.current_user.is_guest do
      {:noreply, socket}
    else
      with false <- FunWithFlags.enabled?(:editor_summary_disabled),
           %{summary: summary, lang_slug: lang_slug, summary_event_count: summary_event_count} <-
             parse_editor_summary_payload(payload),
           {:ok, socket} <- allow_editor_summary?(socket, summary_event_count) do
        store_editor_summary(socket, summary, lang_slug)
      else
        true ->
          {:noreply, socket}

        {:error, :editor_summary_rate_limited} ->
          {:reply, {:error, %{reason: :editor_summary_rate_limited}}, socket}
      end
    end
  end

  def handle_in("editor:cursor_position", payload, socket) do
    broadcast_from!(socket, "editor:cursor_position", %{
      user_id: socket.assigns.current_user.id,
      offset: payload["offset"]
    })

    {:noreply, socket}
  end

  def handle_in("editor:cursor_selection", payload, socket) do
    broadcast_from!(socket, "editor:cursor_selection", %{
      user_id: socket.assigns.current_user.id,
      start_offset: payload["start_offset"],
      end_offset: payload["end_offset"]
    })

    {:noreply, socket}
  end

  def handle_in("editor:scroll_position", payload, socket) do
    broadcast_from!(socket, "editor:scroll_position", %{
      user_id: socket.assigns.current_user.id,
      scroll_top: payload["scroll_top"],
      scroll_left: payload["scroll_left"]
    })

    {:noreply, socket}
  end

  def handle_in("like", %{"liked_user_id" => user_id}, socket) do
    broadcast_from!(socket, "like", %{
      user_id: user_id
    })

    {:noreply, socket}
  end

  def handle_in("dislike", %{"disliked_user_id" => user_id}, socket) do
    broadcast_from!(socket, "dislike", %{
      user_id: user_id
    })

    {:noreply, socket}
  end

  def handle_in("give_up", _, socket) do
    game_id = socket.assigns.game_id
    user = socket.assigns.current_user

    case Context.give_up(game_id, user) do
      {:ok, game} ->
        broadcast!(socket, "user:give_up", %{
          players: game.players,
          state: game.state,
          msg: gettext("%{name} gave up!", name: user.name)
        })

        {:noreply, socket}

      {:error, reason} ->
        {:reply, {:error, %{reason: reason}}, socket}
    end
  end

  def handle_in("check_result", payload, socket) do
    game_id = socket.assigns.game_id
    user = socket.assigns.current_user

    broadcast_from!(socket, "user:start_check", %{user_id: user.id})
    # The check below blocks until it's done; tell the player now that their run arrived,
    # so a long wait reads as the checker's and not the connection's.
    push(socket, "user:check_received", %{})

    %{"editor_text" => editor_text, "lang_slug" => lang_slug} = payload

    case Context.check_result(game_id, %{
           user: user,
           editor_text: editor_text,
           editor_lang: lang_slug
         }) do
      {:ok, game, %{solution_status: solution_status, check_result: check_result} = result} ->
        if failed_check_status?(check_result) do
          Cachex.put(:ai_advisor_cache, ai_failed_key(game.id, user.id), true)
        end

        broadcast!(socket, "user:check_complete", %{
          solution_status: solution_status,
          user_id: user.id,
          state: game.state,
          players: game.players,
          check_result: check_result,
          award: game.award,
          post_timeout: Map.get(result, :post_timeout, false)
        })

        {:noreply, socket}

      {:error, reason} ->
        {:reply, {:error, %{reason: reason}}, socket}
    end
  end

  def handle_in("ai:opt_out", _payload, socket) do
    user = socket.assigns.current_user
    {:ok, settings} = AISettings.set_enabled(user, false)

    socket = assign(socket, :ai_credentials, nil)
    broadcast_ai_settings(socket, user.id, settings)
    {:reply, {:ok, %{enabled: false, ai: AISettings.public_view(settings)}}, socket}
  end

  def handle_in("ai:opt_in", _payload, socket) do
    user = socket.assigns.current_user
    {:ok, settings} = AISettings.set_enabled(user, true)

    socket = assign_ai_credentials(socket, settings)
    broadcast_ai_settings(socket, user.id, settings)
    {:reply, {:ok, %{enabled: true, ai: AISettings.public_view(settings)}}, socket}
  end

  def handle_in("ai:disconnect", _payload, socket) do
    user = socket.assigns.current_user
    {:ok, _} = AISettings.clear_api_key(user)
    settings = AISettings.get_by_user_id(user.id)

    socket = assign(socket, :ai_credentials, nil)
    {:reply, {:ok, %{ai: AISettings.public_view(settings)}}, socket}
  end

  def handle_in("ai:typing", payload, socket) do
    user = socket.assigns.current_user
    typing = payload["typing"] == true
    draft = payload |> Map.get("draft", "") |> to_string() |> String.slice(0, 500)

    broadcast_from!(socket, "game:opponent_ai_typing", %{
      user_id: user.id,
      typing: typing,
      draft: draft
    })

    {:noreply, socket}
  end

  def handle_in("ai:dismiss_hint", _payload, socket) do
    user = socket.assigns.current_user

    Server.update_playbook(socket.assigns.game_id, :ai_dismiss_hint, %{
      id: user.id
    })

    broadcast!(socket, "game:opponent_ai_dismiss_hint", %{
      user_id: user.id
    })

    {:noreply, socket}
  end

  def handle_in("ai:request_hint", payload, socket) do
    user = socket.assigns.current_user
    prompt = payload["prompt"] |> to_string() |> String.trim()
    line = normalize_ai_line(payload["line"])

    cond do
      prompt == "" ->
        {:reply, {:error, %{reason: "empty_prompt", message: "Ask a question first"}}, socket}

      String.length(prompt) > @ai_max_prompt_length ->
        {:reply, {:error, %{reason: "prompt_too_long", message: "Question is too long"}}, socket}

      true ->
        handle_ai_request_hint(socket, user, prompt, line)
    end
  end

  def handle_in("ai:test_connection", payload, socket) do
    user = socket.assigns.current_user

    with :ok <- validate_ai_connection_params(user, payload),
         {:ok, key} <- resolve_api_key(socket, user, payload["api_key"]) do
      provider = payload["provider"]
      model = String.trim(payload["model"])
      api_url = payload["api_url"]
      opts = if provider == "custom", do: [api_url: api_url], else: []
      handle_test_connection(socket, user, provider, model, key, payload["api_key"], api_url, opts)
    else
      {:error, reason, message} ->
        {:reply, {:error, %{reason: reason, message: message}}, socket}
    end
  end

  def handle_in("game:head_to_head", _, socket) do
    game_id = socket.assigns.game_id
    head_to_head = Context.fetch_head_to_head_by_game_id(game_id)

    {:reply, {:ok, %{head_to_head: head_to_head}}, socket}
  end

  # Fresh standings for the game page's tournament sidebar.
  def handle_in("tournament:ranking", _, %{assigns: %{tournament_id: tournament_id}} = socket)
      when not is_nil(tournament_id) do
    case Tournament.Context.get_info(tournament_id) do
      %{} = tournament ->
        current_player = Tournament.Helpers.get_player(tournament, socket.assigns.current_user.id)

        {:reply,
         {:ok,
          %{
            ranking: ranking_around(tournament, current_player),
            current_player: current_player,
            live_games: live_games(tournament)
          }}, socket}

      _ ->
        {:reply, {:error, %{reason: :tournament_not_found}}, socket}
    end
  end

  def handle_in("tournament:ranking", _, socket) do
    {:reply, {:error, %{reason: :not_a_tournament_game}}, socket}
  end

  def handle_in("rematch:send_offer", _, socket) do
    game_id = socket.assigns.game_id
    user = socket.assigns.current_user

    game_id
    |> Context.rematch_send_offer(user)
    |> handle_rematch_result(socket)
  end

  def handle_in("rematch:reject_offer", _, socket) do
    game_id = socket.assigns.game_id

    game_id
    |> Context.rematch_reject()
    |> handle_rematch_result(socket)
  end

  def handle_in("rematch:cancel_offer", _, socket) do
    socket.assigns.game_id
    |> Context.rematch_cancel(socket.assigns.current_user)
    |> handle_rematch_result(socket)
  end

  def handle_in("rematch:accept_offer", _, socket) do
    game_id = socket.assigns.game_id
    user = socket.assigns.current_user

    game_id
    |> Context.rematch_send_offer(user)
    |> handle_rematch_result(socket)
  end

  def handle_in("matchmaking:pause", _, socket) do
    send_matchmaking_event(
      socket.assigns.tournament_id,
      :matchmaking_pause,
      %{
        user_id: socket.assigns.current_user.id
      }
    )

    {:noreply, socket}
  end

  def handle_in("matchmaking:resume", _, socket) do
    send_matchmaking_event(
      socket.assigns.tournament_id,
      :matchmaking_resume,
      %{
        user_id: socket.assigns.current_user.id
      }
    )

    {:noreply, socket}
  end

  def handle_in("matchmaking:restart", _, socket) do
    send_matchmaking_event(
      socket.assigns.tournament_id,
      :matchmaking_restart,
      %{
        user_id: socket.assigns.current_user.id
      }
    )

    {:noreply, socket}
  end

  def handle_in("player:follow", %{"user_id" => user_id}, socket) do
    if socket.assigns.tournament_id do
      Codebattle.PubSub.subscribe("tournament:#{socket.assigns.tournament_id}:player:#{user_id}")
    end

    {:noreply, assign(socket, follow_id: user_id)}
  end

  def handle_in("player:unfollow", %{"user_id" => user_id}, socket) do
    if socket.assigns.tournament_id do
      Codebattle.PubSub.unsubscribe("tournament:#{socket.assigns.tournament_id}:player:#{user_id}")
    end

    {:noreply, assign(socket, follow_id: nil)}
  end

  def handle_in("enter_pass_code", %{"pass_code" => pass_code}, socket) do
    game_id = socket.assigns.game_id

    game_id
    |> Context.unlock_game(pass_code)
    |> case do
      :ok ->
        broadcast_from!(socket, "game:unlocked", %{})
        {:reply, {:ok, %{result: true}}, socket}

      {:error, reason} ->
        {:reply, {:error, %{result: false, reason: reason}}, socket}
    end
  end

  # TODO: only for show tournaments
  def handle_in("tournament:start_round", _params, socket) do
    if socket.assigns.tournament_id do
      tournament_id = socket.assigns.tournament_id

      Tournament.Context.handle_event(tournament_id, :start_round_force, %{})
    end

    {:noreply, socket}
  end

  def handle_in(type, params, socket) do
    Logger.warning("Unexpected message: #{inspect(type)}, params: #{inspect(params)}")
    {:noreply, socket}
  end

  defp assign_editor_summary_rate_limit(socket) do
    now_ms = System.monotonic_time(:millisecond)

    assign(socket, :editor_summary_rate_limit, %{
      window_started_at_ms: now_ms,
      summary_count: 0,
      event_count: 0
    })
  end

  defp allow_editor_summary?(socket, summary_event_count) do
    now_ms = System.monotonic_time(:millisecond)
    state = socket.assigns[:editor_summary_rate_limit] || %{}
    window_started_at_ms = Map.get(state, :window_started_at_ms, now_ms)

    state =
      if now_ms - window_started_at_ms >= @telemetry_limit_window_ms do
        %{
          window_started_at_ms: now_ms,
          summary_count: 0,
          event_count: 0
        }
      else
        state
      end

    next_summary_count = Map.get(state, :summary_count, 0) + 1
    next_event_count = Map.get(state, :event_count, 0) + summary_event_count

    if next_summary_count > @max_editor_summaries_per_window ||
         next_event_count > @max_editor_summary_events_per_window do
      {:error, :editor_summary_rate_limited}
    else
      {:ok,
       assign(socket, :editor_summary_rate_limit, %{
         state
         | summary_count: next_summary_count,
           event_count: next_event_count
       })}
    end
  end

  defp parse_editor_summary_payload(payload) do
    summary = payload["summary"] || %{}

    %{
      summary: summary,
      lang_slug: payload["lang_slug"] || payload["langSlug"],
      summary_event_count: normalize_non_negative_integer(summary["event_count"] || summary["eventCount"])
    }
  end

  defp store_editor_summary(socket, summary, lang_slug) do
    game_id = socket.assigns.game_id
    user = socket.assigns.current_user

    case Context.store_editor_summary(game_id, user, summary, lang_slug) do
      {:ok, _result} ->
        {:noreply, socket}

      {:error, %Ecto.Changeset{} = changeset} ->
        Logger.warning("Failed to persist editor summary: #{inspect(changeset.errors)}")
        {:reply, {:error, %{reason: :invalid_editor_summary}}, socket}

      {:error, reason} ->
        {:reply, {:error, %{reason: reason}}, socket}
    end
  end

  defp normalize_non_negative_integer(value) when is_integer(value) and value >= 0, do: value

  defp normalize_non_negative_integer(value) when is_binary(value) do
    case Integer.parse(value) do
      {integer, ""} when integer >= 0 -> integer
      _ -> 0
    end
  end

  defp normalize_non_negative_integer(_value), do: 0

  def handle_info(%{event: "user:banned", payload: %{player: player}}, socket) do
    user_id = socket.assigns.current_user.id

    socket =
      if user_id == player.id do
        assign(socket, banned?: true)
      else
        socket
      end

    push(socket, "user:banned", %{user_id: player.id})
    {:noreply, socket}
  end

  def handle_info(%{event: "user:unbanned", payload: %{player: player}}, socket) do
    user_id = socket.assigns.current_user.id

    socket =
      if user_id == player.id do
        assign(socket, banned?: false)
      else
        socket
      end

    push(socket, "user:unbanned", %{user_id: player.id})
    {:noreply, socket}
  end

  def handle_info(%{event: "game:terminated", payload: payload}, socket) do
    push(socket, "game:timeout", payload)
    {:noreply, socket}
  end

  def handle_info(%{event: "game:toggle_visible", payload: payload}, socket) do
    push(socket, "game:toggle_visible", payload)
    {:noreply, socket}
  end

  def handle_info(%{event: "game:unlocked"}, socket) do
    push(socket, "game:unlocked", %{})
    {:noreply, socket}
  end

  def handle_info(%{event: "tournament:match:upserted", payload: payload}, socket) do
    if payload.match.state == "playing" do
      push(socket, "tournament:game:created", %{game_id: payload.match.game_id})
    end

    {:noreply, socket}
  end

  def handle_info(%{event: "tournament:round_created", payload: payload}, socket) do
    push(socket, "tournament:round_created", %{tournament: payload.tournament})

    {:noreply, socket}
  end

  def handle_info(%{event: "tournament:round_finished", payload: payload}, socket) do
    push(socket, "tournament:round_finished", %{tournament: payload.tournament})

    {:noreply, socket}
  end

  def handle_info(%{event: "tournament:finished", payload: payload}, socket) do
    push(socket, "tournament:finished", %{tournament: payload.tournament})

    {:noreply, socket}
  end

  def handle_info(%{event: "tournament:game:wait", payload: payload}, socket) do
    push(socket, "tournament:game:wait", %{type: payload.type})

    {:noreply, socket}
  end

  def handle_info(%{event: "game:finished", payload: payload}, socket) do
    if payload.game_state == "timeout" do
      push(socket, "game:timeout", payload)
    end

    {:noreply, socket}
  end

  # An opponent joined a waiting game: its creator's page switches to the battle.
  def handle_info(%{event: "game:updated", payload: %{game: game}}, socket) do
    push(socket, "game:updated", %{state: game.state})
    {:noreply, socket}
  end

  def handle_info(:load_head_to_head, socket) do
    game_id = socket.assigns.game_id
    head_to_head = Context.fetch_head_to_head_by_game_id(game_id)
    push(socket, "game:head_to_head", %{head_to_head: head_to_head})

    {:noreply, socket}
  end

  def handle_info({:ai_hint_result, ref, result, prompt, provider, model, prompt_id}, socket) do
    if socket.assigns[:ai_request_ref] == ref do
      user = socket.assigns.current_user
      game_id = Context.get_game!(socket.assigns.game_id).id
      now = System.monotonic_time(:millisecond)

      case result do
        {:ok, diagnostic} ->
          hint_id = Ecto.UUID.generate()
          state = get_ai_state(game_id, user.id)
          hints_used = state.hints_used + 1
          quota_left = max(@ai_hint_quota - hints_used, 0)

          put_ai_state(game_id, user.id, %{
            hints_used: hints_used,
            cooldown_until: now + @ai_cooldown_seconds * 1_000
          })

          Server.update_playbook(socket.assigns.game_id, :ai_hint_complete, %{
            id: user.id,
            hint_id: hint_id,
            prompt_id: prompt_id,
            mode: "bug_advisor",
            status: "ok",
            target_line: diagnostic.target_line,
            prompt: prompt,
            provider: provider,
            model: model,
            cooldown_seconds: @ai_cooldown_seconds,
            diagnostic: %{
              location: diagnostic.location,
              issue: diagnostic.issue,
              direction: diagnostic.direction
            }
          })

          broadcast!(socket, "game:opponent_ai_hint", %{
            id: hint_id,
            prompt_id: prompt_id,
            user_id: user.id,
            target_line: diagnostic.target_line,
            hint_quota_left: quota_left,
            cooldown_seconds: @ai_cooldown_seconds,
            diagnostic: %{
              location: diagnostic.location,
              issue: diagnostic.issue,
              direction: diagnostic.direction
            },
            prompt: prompt
          })

          {:noreply, assign(socket, ai_processing?: false, ai_request_ref: nil)}

        {:error, reason, message} ->
          Server.update_playbook(socket.assigns.game_id, :ai_hint_complete, %{
            id: user.id,
            prompt_id: prompt_id,
            status: "error",
            reason: to_string(reason),
            message: message,
            provider: provider,
            model: model
          })

          broadcast!(socket, "game:opponent_ai_error", %{
            prompt_id: prompt_id,
            user_id: user.id,
            reason: to_string(reason),
            message: message
          })

          {:noreply, assign(socket, ai_processing?: false, ai_request_ref: nil)}
      end
    else
      {:noreply, socket}
    end
  end

  # Tournament broadcasts this channel does not forward (joins, results, ...) arrive
  # here for every game of a large tournament; logging them would flood the logger.
  def handle_info(_message, socket) do
    {:noreply, socket}
  end

  defp assign_ai_state(socket) do
    user = socket.assigns.current_user
    connection = AISettings.get_by_user_id(user.id)

    ai_credentials =
      if AISettings.connected?(connection) do
        case AISettings.api_key(connection) do
          {:ok, key} ->
            %{
              provider: connection.provider,
              model: connection.model,
              api_url: connection.api_url,
              api_key: key
            }

          _ ->
            nil
        end
      end

    assign(socket, ai_processing?: false, ai_request_ref: nil, ai_credentials: ai_credentials)
  end

  defp ai_join_payload(game, user) do
    players = game.players || []

    players_ai =
      Map.new(players, fn player ->
        settings = opponent_settings(player)

        view =
          if settings do
            settings
            |> AISettings.public_view()
            |> Map.put(:user_id, player.id)
            |> Map.merge(%{
              hint_quota_left: get_quota_left(game.id, player.id),
              cooldown_seconds: get_cooldown_left(game.id, player.id)
            })
          else
            %{user_id: player.id, enabled: false, connected: false}
          end

        {to_string(player.id), view}
      end)

    opponent = Enum.find(players, &(&1.id != user.id))
    opponent_settings = opponent_settings(opponent)

    me_settings = AISettings.get_by_user_id(user.id)

    me_view =
      me_settings
      |> AISettings.public_view()
      |> Map.merge(%{
        hint_quota_left: get_quota_left(game.id, user.id),
        cooldown_seconds: get_cooldown_left(game.id, user.id)
      })

    %{
      me: me_view,
      opponent: opponent_view(opponent, opponent_settings),
      players: players_ai
    }
  end

  defp opponent_settings(nil), do: nil

  defp opponent_settings(%{is_bot: true}), do: nil
  defp opponent_settings(%{is_guest: true}), do: nil
  defp opponent_settings(%{id: id}), do: AISettings.get_by_user_id(id)

  defp opponent_view(nil, _settings), do: nil
  defp opponent_view(%{is_bot: true}, _settings), do: nil
  defp opponent_view(%{is_guest: true}, _settings), do: nil

  defp opponent_view(%{id: id}, settings) do
    settings
    |> AISettings.public_view()
    |> Map.put(:user_id, id)
  end

  defp assign_ai_credentials(socket, connection) do
    if AISettings.connected?(connection) do
      assign(socket, :ai_credentials, %{
        provider: connection.provider,
        model: Map.get(connection, :model) || Map.get(connection, :default_model),
        api_url: connection.api_url,
        encrypted_api_key: connection.encrypted_api_key
      })
    else
      assign(socket, :ai_credentials, nil)
    end
  end

  defp broadcast_ai_settings(socket, user_id, settings) do
    broadcast!(socket, "game:ai_settings_updated", %{
      user_id: user_id,
      ai: AISettings.public_view(settings)
    })
  end

  defp resolve_api_key(socket, user, api_key) when is_binary(api_key) and api_key != "" do
    case String.trim(api_key) do
      "" -> resolve_saved_api_key(socket, user)
      trimmed -> {:ok, trimmed}
    end
  end

  defp resolve_api_key(socket, user, _api_key), do: resolve_saved_api_key(socket, user)

  defp resolve_saved_api_key(socket, user) do
    case socket.assigns[:ai_credentials] do
      %{encrypted_api_key: encrypted} when is_binary(encrypted) ->
        case Codebattle.Crypto.decrypt(encrypted) do
          {:ok, key} -> {:ok, key}
          _ -> {:error, "invalid_api_key", "Saved API key could not be decrypted"}
        end

      _ ->
        case AISettings.api_key(AISettings.get_by_user_id(user.id)) do
          {:ok, key} -> {:ok, key}
          _ -> {:error, "missing_api_key", "Add your API key"}
        end
    end
  end

  defp validate_ai_connection_params(user, payload) do
    provider = payload["provider"]
    model = payload["model"]
    api_url = payload["api_url"]

    cond do
      not Codebattle.AI.Config.valid_provider_and_model?(provider, model, user) ->
        if provider == "custom" and not Codebattle.User.admin_or_moderator?(user) do
          {:error, "forbidden", "Custom provider is restricted to administrators"}
        else
          {:error, "unsupported_provider", "Unsupported provider or model"}
        end

      String.trim(model) == "" ->
        {:error, "missing_model", "Select a model"}

      provider == "custom" and (not is_binary(api_url) or not String.starts_with?(api_url, ["http://", "https://"])) ->
        {:error, "invalid_api_url", "Enter a valid HTTP(S) API URL"}

      true ->
        :ok
    end
  end

  defp handle_test_connection(socket, user, provider, model, key, new_api_key, api_url, opts) do
    case Proxy.verify_credentials(provider, key, model, opts) do
      {:ok, %{status: :active}} ->
        attrs =
          %{"provider" => provider, "default_model" => model}
          |> maybe_put_api_key(new_api_key)
          |> maybe_put_api_url(api_url)

        case AISettings.upsert(user, attrs) do
          {:ok, settings} ->
            socket = assign_ai_credentials(socket, settings)
            broadcast_ai_settings(socket, user.id, settings)

            {:reply,
             {:ok,
              %{
                status: "active",
                provider: provider,
                model: model,
                ai: AISettings.public_view(settings)
              }}, socket}

          {:error, _changeset} ->
            {:reply, {:error, %{reason: "save_failed", message: "Could not save AI settings"}}, socket}
        end

      {:error, reason, message} ->
        {:reply, {:error, %{reason: to_string(reason), message: message}}, socket}
    end
  end

  defp maybe_put_api_url(attrs, api_url) when is_binary(api_url) and api_url != "" do
    Map.put(attrs, "api_url", api_url)
  end

  defp maybe_put_api_url(attrs, _api_url), do: attrs

  defp maybe_put_api_key(attrs, api_key) when is_binary(api_key) do
    if String.trim(api_key) == "", do: attrs, else: Map.put(attrs, "api_key", api_key)
  end

  defp maybe_put_api_key(attrs, _api_key), do: attrs

  defp handle_ai_request_hint(socket, user, prompt, line) do
    game = Context.get_game!(socket.assigns.game_id)

    if game.use_ai do
      game_id = game.id
      now = System.monotonic_time(:millisecond)
      state = get_ai_state(game_id, user.id)
      cooldown_left = cooldown_left(state, now)
      quota_left = max(@ai_hint_quota - state.hints_used, 0)

      cond do
        game.state not in ["playing", "game_over", "timeout", "canceled"] ->
          {:reply, {:error, %{reason: "game_not_playing", message: "AI hints are available only during or after a game"}},
           socket}

        not failed_check?(game, user.id) ->
          {:reply,
           {:error, %{reason: "no_failed_check", message: "Run tests and get a failure before asking for a hint"}},
           socket}

        Map.get(socket.assigns, :ai_processing?, false) ->
          {:reply, {:error, %{reason: "processing", message: "AI is already analyzing your code"}}, socket}

        cooldown_left > 0 ->
          {:reply, {:error, %{reason: "Cooldown active", message: "Cooldown active", cooldown_seconds: cooldown_left}},
           socket}

        quota_left <= 0 ->
          {:reply, {:error, %{reason: "quota_exceeded", message: "No hints left in this game"}}, socket}

        true ->
          start_ai_request(socket, game, user, prompt, line, quota_left)
      end
    else
      {:reply, {:error, %{reason: "ai_forbidden", message: "AI Assistant is disabled for this game"}}, socket}
    end
  end

  defp start_ai_request(socket, game, user, prompt, _line, quota_left) do
    case fetch_or_resolve_creds(socket, user) do
      {:ok, creds} ->
        launch_ai_task_with_creds(socket, game, user, creds, prompt, quota_left)

      {:error, reason, message} ->
        {:reply, {:error, %{reason: reason, message: message}}, socket}
    end
  end

  defp fetch_or_resolve_creds(socket, user) do
    case socket.assigns[:ai_credentials] do
      %{encrypted_api_key: encrypted} = creds when is_binary(encrypted) ->
        {:ok, creds}

      _ ->
        resolve_user_creds(user)
    end
  end

  defp resolve_user_creds(user) do
    settings = AISettings.get_by_user_id(user.id)

    cond do
      is_nil(settings) ->
        {:error, "ai_disabled", "AI Assistant is turned off"}

      not AISettings.connected?(settings) ->
        {:error, "missing_api_key", "Add your API key"}

      true ->
        {:ok,
         %{
           provider: settings.provider,
           model: Map.get(settings, :model) || Map.get(settings, :default_model),
           api_url: settings.api_url,
           encrypted_api_key: settings.encrypted_api_key
         }}
    end
  end

  defp launch_ai_task_with_creds(socket, game, user, creds, prompt, quota_left) do
    prompt_id = Ecto.UUID.generate()
    provider = creds.provider
    model = creds.model

    Server.update_playbook(socket.assigns.game_id, :ai_request_hint, %{
      id: user.id,
      prompt_id: prompt_id,
      prompt: prompt,
      provider: provider,
      model: model,
      mode: "bug_advisor"
    })

    broadcast!(socket, "game:opponent_ai_processing", %{
      prompt_id: prompt_id,
      user_id: user.id,
      provider: provider,
      model: model
    })

    spawn_ai_advisor_task(socket, game, user, creds, prompt_id, prompt, quota_left)
  end

  defp spawn_ai_advisor_task(socket, game, user, creds, prompt_id, prompt, quota_left) do
    provider = creds.provider
    model = creds.model
    encrypted_key = creds.encrypted_api_key

    params = %{
      mode: :bug_advisor,
      task: task_description(game),
      code: editor_text(game, user.id),
      lang: editor_lang(game, user.id),
      test_output: test_output(game, user.id),
      user_prompt: prompt
    }

    channel_pid = self()
    ref = make_ref()
    opts = if provider == "custom" and creds[:api_url], do: [api_url: creds.api_url], else: []

    Task.Supervisor.start_child(task_supervisor(), fn ->
      task = Task.async(fn -> perform_ai_hint_request(encrypted_key, provider, model, params, opts) end)

      result = parse_ai_task_yield(Task.yield(task, ai_request_timeout()) || Task.shutdown(task))

      send(channel_pid, {:ai_hint_result, ref, result, prompt, provider, model, prompt_id})
    end)

    socket = assign(socket, ai_processing?: true, ai_request_ref: ref)

    {:reply,
     {:ok,
      %{prompt_id: prompt_id, status: "processing", hint_quota_left: quota_left, cooldown_seconds: @ai_cooldown_seconds}},
     socket}
  end

  defp perform_ai_hint_request(encrypted_key, provider, model, params, opts) do
    case Codebattle.Crypto.decrypt(encrypted_key) do
      {:ok, key} ->
        try do
          Advisor.request_hint(provider, key, model, params, opts)
        rescue
          e ->
            {:error, :internal_error, Exception.message(e)}
        catch
          kind, reason ->
            {:error, :internal_error, "#{kind}: #{inspect(reason)}"}
        end

      {:error, _reason} ->
        {:error, :invalid_api_key, "Saved API key could not be decrypted"}
    end
  end

  defp parse_ai_task_yield({:ok, {:ok, diagnostic}}), do: {:ok, diagnostic}
  defp parse_ai_task_yield({:ok, {:error, reason, message}}) when is_binary(message), do: {:error, reason, message}
  defp parse_ai_task_yield({:ok, {:error, reason}}), do: {:error, reason, "AI request failed: #{inspect(reason)}"}
  defp parse_ai_task_yield({:ok, other}), do: {:error, :unexpected_response, "Unexpected response: #{inspect(other)}"}
  defp parse_ai_task_yield(nil), do: {:error, :timeout, "The model did not answer in time"}

  defp task_supervisor do
    :codebattle
    |> Application.get_env(Codebattle.AI, [])
    |> Keyword.get(:task_supervisor, Codebattle.AI.TaskSupervisor)
  end

  defp get_quota_left(game_id, user_id) do
    state = get_ai_state(game_id, user_id)
    max(@ai_hint_quota - state.hints_used, 0)
  end

  defp get_cooldown_left(game_id, user_id) do
    state = get_ai_state(game_id, user_id)
    now = System.monotonic_time(:millisecond)
    cooldown_left(state, now)
  end

  defp cooldown_left(%{cooldown_until: until}, now) when is_integer(until) do
    (until - now) |> max(0) |> div(1_000)
  end

  defp cooldown_left(_state, _now), do: 0

  defp ai_state_key(game_id, user_id), do: {__MODULE__, :ai_state, game_id, user_id}

  defp get_ai_state(game_id, user_id) do
    case Cachex.get(:ai_advisor_cache, ai_state_key(game_id, user_id)) do
      {:ok, %{} = state} -> Map.merge(%{hints_used: 0, cooldown_until: nil}, state)
      _ -> %{hints_used: 0, cooldown_until: nil}
    end
  end

  defp put_ai_state(game_id, user_id, state) do
    Cachex.put(:ai_advisor_cache, ai_state_key(game_id, user_id), state)
  end

  defp failed_check?(game, user_id) do
    case Cachex.get(:ai_advisor_cache, ai_failed_key(game.id, user_id)) do
      {:ok, true} ->
        true

      _ ->
        case player_by_id(game, user_id) do
          %{check_result: %{status: status}} when status in ["failure", "error"] -> true
          _ -> false
        end
    end
  end

  defp ai_failed_key(game_id, user_id), do: {__MODULE__, :ai_failed, game_id, user_id}

  defp failed_check_status?(%{status: status}) when status in ["failure", "error"], do: true
  defp failed_check_status?(_check_result), do: false

  defp normalize_ai_line(line) when is_integer(line) and line > 0, do: line

  defp normalize_ai_line(line) when is_binary(line) do
    case Integer.parse(line) do
      {value, _} when value > 0 -> value
      _ -> 1
    end
  end

  defp normalize_ai_line(_line), do: 1

  defp task_description(%{task: %{description_en: description}}) when is_binary(description) and description != "",
    do: description

  defp task_description(%{task: %{description_ru: description}}) when is_binary(description) and description != "",
    do: description

  defp task_description(%{task: %{name: name}}) when is_binary(name), do: name
  defp task_description(_game), do: ""

  defp player_by_id(game, user_id), do: Enum.find(game.players, &(&1.id == user_id))

  defp editor_text(game, user_id) do
    case player_by_id(game, user_id) do
      nil -> ""
      player -> player.editor_text || ""
    end
  end

  defp editor_lang(game, user_id) do
    case player_by_id(game, user_id) do
      nil -> ""
      player -> player.editor_lang || ""
    end
  end

  defp test_output(game, user_id) do
    case player_by_id(game, user_id) do
      %{check_result: %{result: result, output: output}} ->
        [result, output]
        |> Enum.reject(&(&1 in [nil, ""]))
        |> Enum.join("\n")
        |> String.slice(0, @ai_max_test_output_length)

      _ ->
        ""
    end
  end

  defp handle_rematch_result(result, socket) do
    case result do
      {:rematch_status_updated, game} ->
        broadcast!(socket, "rematch:status_updated", %{
          rematch_state: game.rematch_state,
          rematch_initiator_id: game.rematch_initiator_id
        })

        {:noreply, socket}

      {:rematch_accepted, game} ->
        broadcast!(socket, "rematch:accepted", %{game_id: game.id})
        {:noreply, socket}

      {:error, reason} ->
        {:reply, {:error, %{reason: reason}}, socket}
    end
  end

  defp send_matchmaking_event(tournament_id, event, payload) do
    if tournament_id do
      Tournament.Context.handle_event(tournament_id, event, payload)
    else
      Logger.error("GameChannel.handle_in:matchmaking:event: unexpected state")
    end
  end
end
