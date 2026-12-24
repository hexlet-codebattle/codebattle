defmodule CodebattleWeb.GameChannelAITest do
  use CodebattleWeb.ChannelCase

  alias Codebattle.AI.Proxy
  alias Codebattle.AI.TestHTTP
  alias Codebattle.Game
  alias Codebattle.User.AISettings
  alias CodebattleWeb.GameChannel
  alias CodebattleWeb.UserSocket
  alias Phoenix.Socket.Broadcast

  setup do
    Application.put_env(:codebattle, Proxy, http_client: TestHTTP)
    on_exit(fn -> Application.delete_env(:codebattle, Proxy) end)

    user1 = insert(:user, rating: 1001)
    user2 = insert(:user, rating: 1002)
    insert(:task, level: "easy")

    {:ok, socket1} = connect(UserSocket, %{"token" => user_socket_token(user1)})
    {:ok, socket2} = connect(UserSocket, %{"token" => user_socket_token(user2)})

    {:ok, user1: user1, user2: user2, socket1: socket1, socket2: socket2}
  end

  defp game_topic(game), do: "game:" <> to_string(game.id)

  defp start_playing_game(user1, user2) do
    {:ok, game} = Game.Context.create_game(%{state: "playing", players: [user1, user2], level: "easy"})
    game
  end

  defp ai_ok_response do
    {:ok, 200,
     %{
       "choices" => [
         %{
           "message" => %{
             "content" =>
               ~s|{"target_line": 2, "location": "Line 2, solution", "issue": "Off by one", "direction": "Check the index."}|
           }
         }
       ]
     }}
  end

  defp put_ai_state(game_id, user_id, state) do
    Cachex.put(:ai_advisor_cache, {GameChannel, :ai_state, game_id, user_id}, state)
  end

  # The Fake executor fails for `solve_percent_33`, which records a failed check on the player.
  defp fail_check(socket) do
    push(socket, "check_result", %{editor_text: "solve_percent_33", lang_slug: "js"})
    assert_push("user:check_received", %{})
    assert_broadcast("user:check_complete", %{check_result: %{status: "failure"}})
  end

  describe "join reply ai payload" do
    test "includes my settings without the api key and opponent settings", %{user1: user1, user2: user2, socket1: socket1} do
      {:ok, _} =
        AISettings.upsert(user1, %{
          "provider" => "anthropic",
          "default_model" => "claude-3-5-sonnet",
          "api_key" => "sk-ant-secret"
        })

      {:ok, _} =
        AISettings.upsert(user2, %{
          "provider" => "openai",
          "default_model" => "gpt-4o-mini",
          "api_key" => "sk-openai-secret"
        })

      game = start_playing_game(user1, user2)
      {:ok, reply, _socket} = subscribe_and_join(socket1, GameChannel, game_topic(game))

      assert reply.ai.me.connected == true
      assert reply.ai.me.provider == "anthropic"
      assert reply.ai.me.model == "claude-3-5-sonnet"
      assert reply.ai.me.hint_quota_left == 10

      assert reply.ai.opponent.user_id == user2.id
      assert reply.ai.opponent.connected == true
      assert reply.ai.opponent.provider == "openai"

      refute inspect(reply.ai) =~ "secret"
    end

    test "without settings reports disconnected", %{user1: user1, user2: user2, socket1: socket1} do
      game = start_playing_game(user1, user2)
      {:ok, reply, _socket} = subscribe_and_join(socket1, GameChannel, game_topic(game))

      assert reply.ai.me.connected == false
      assert reply.ai.me.enabled == false
      assert reply.ai.opponent.connected == false
    end
  end

  describe "ai:test_connection" do
    test "verifies and persists a new api key", %{user1: user1, user2: user2, socket1: socket1} do
      TestHTTP.set_response({:ok, 200, %{}})
      game = start_playing_game(user1, user2)
      {:ok, _reply, socket1} = subscribe_and_join(socket1, GameChannel, game_topic(game))

      ref =
        push(socket1, "ai:test_connection", %{
          "provider" => "anthropic",
          "model" => "claude-3-5-sonnet",
          "api_key" => "sk-ant-new"
        })

      assert_reply(ref, :ok, %{status: "active", provider: "anthropic", model: "claude-3-5-sonnet"})

      settings = AISettings.get_by_user_id(user1.id)
      assert settings.provider == "anthropic"
      assert settings.model == "claude-3-5-sonnet"
      assert AISettings.connected?(settings)
      assert {:ok, "sk-ant-new"} = AISettings.api_key(settings)
      refute inspect(settings) =~ "sk-ant-new"
    end

    test "uses the saved key when no key is sent", %{user1: user1, user2: user2, socket1: socket1} do
      {:ok, _} =
        AISettings.upsert(user1, %{"provider" => "openai", "default_model" => "gpt-4o-mini", "api_key" => "sk-saved"})

      TestHTTP.set_response({:ok, 200, %{}})
      game = start_playing_game(user1, user2)
      {:ok, _reply, socket1} = subscribe_and_join(socket1, GameChannel, game_topic(game))

      ref = push(socket1, "ai:test_connection", %{"provider" => "openai", "model" => "gpt-4o-mini"})
      assert_reply(ref, :ok, %{status: "active"})

      request = TestHTTP.last_request()
      assert Enum.any?(request.headers, fn {name, value} -> name == "authorization" and value == "Bearer sk-saved" end)
    end

    test "returns an error for an invalid key without saving", %{user1: user1, user2: user2, socket1: socket1} do
      TestHTTP.set_response({:ok, 401, %{}})
      game = start_playing_game(user1, user2)
      {:ok, _reply, socket1} = subscribe_and_join(socket1, GameChannel, game_topic(game))

      ref =
        push(socket1, "ai:test_connection", %{"provider" => "openai", "model" => "gpt-4o-mini", "api_key" => "sk-bad"})

      assert_reply(ref, :error, %{reason: "unauthorized", message: "Invalid API key"})

      refute AISettings.connected?(AISettings.get_by_user_id(user1.id))
    end

    test "errors when there is neither a saved nor a sent key", %{user1: user1, user2: user2, socket1: socket1} do
      game = start_playing_game(user1, user2)
      {:ok, _reply, socket1} = subscribe_and_join(socket1, GameChannel, game_topic(game))

      ref = push(socket1, "ai:test_connection", %{"provider" => "openai", "model" => "gpt-4o-mini"})
      assert_reply(ref, :error, %{reason: "missing_api_key"})
    end

    test "rejects unsupported providers", %{user1: user1, user2: user2, socket1: socket1} do
      game = start_playing_game(user1, user2)
      {:ok, _reply, socket1} = subscribe_and_join(socket1, GameChannel, game_topic(game))

      ref = push(socket1, "ai:test_connection", %{"provider" => "bogus", "model" => "m"})
      assert_reply(ref, :error, %{reason: "unsupported_provider"})
    end
  end

  describe "ai:opt_out / ai:opt_in / ai:disconnect" do
    test "persists opt-out and broadcasts settings", %{user1: user1, user2: user2, socket1: socket1} do
      {:ok, _} =
        AISettings.upsert(user1, %{"provider" => "openai", "default_model" => "gpt-4o-mini", "api_key" => "sk-key"})

      game = start_playing_game(user1, user2)
      topic = game_topic(game)
      {:ok, _reply, socket1} = subscribe_and_join(socket1, GameChannel, topic)

      ref = push(socket1, "ai:opt_out", %{})
      assert_reply(ref, :ok, %{enabled: false})

      refute AISettings.get_by_user_id(user1.id)

      assert_receive %Broadcast{
        topic: ^topic,
        event: "game:ai_settings_updated",
        payload: %{user_id: user_id, ai: %{enabled: false}}
      }

      assert user_id == user1.id
    end

    test "disconnect clears the key", %{user1: user1, user2: user2, socket1: socket1} do
      {:ok, _} =
        AISettings.upsert(user1, %{"provider" => "openai", "default_model" => "gpt-4o-mini", "api_key" => "sk-key"})

      game = start_playing_game(user1, user2)
      {:ok, _reply, socket1} = subscribe_and_join(socket1, GameChannel, game_topic(game))

      ref = push(socket1, "ai:disconnect", %{})
      assert_reply(ref, :ok, %{ai: %{connected: false}})
      refute AISettings.connected?(AISettings.get_by_user_id(user1.id))
    end
  end

  describe "ai:dismiss_hint" do
    test "broadcasts dismiss hint event to all participants", %{user1: user1, user2: user2, socket1: socket1} do
      game = start_playing_game(user1, user2)
      topic = game_topic(game)
      {:ok, _reply, socket1} = subscribe_and_join(socket1, GameChannel, topic)

      push(socket1, "ai:dismiss_hint", %{})

      assert_receive %Broadcast{
        topic: ^topic,
        event: "game:opponent_ai_dismiss_hint",
        payload: %{user_id: user_id}
      }

      assert user_id == user1.id
    end
  end

  describe "ai:typing" do
    test "broadcasts typing state to the room", %{user1: user1, user2: user2, socket1: socket1} do
      game = start_playing_game(user1, user2)
      topic = game_topic(game)
      {:ok, _reply, socket1} = subscribe_and_join(socket1, GameChannel, topic)

      push(socket1, "ai:typing", %{"typing" => true, "draft" => "why does it fail"})

      assert_receive %Broadcast{
        topic: ^topic,
        event: "game:opponent_ai_typing",
        payload: %{user_id: user_id, typing: true, draft: "why does it fail"}
      }

      assert user_id == user1.id
    end
  end

  describe "ai:request_hint" do
    test "requires a failed check first", %{user1: user1, user2: user2, socket1: socket1} do
      {:ok, _} =
        AISettings.upsert(user1, %{"provider" => "openai", "default_model" => "gpt-4o-mini", "api_key" => "sk-key"})

      game = start_playing_game(user1, user2)
      {:ok, _reply, socket1} = subscribe_and_join(socket1, GameChannel, game_topic(game))

      ref = push(socket1, "ai:request_hint", %{"prompt" => "why?", "line" => 1})
      assert_reply(ref, :error, %{reason: "no_failed_check"})
    end

    test "rejects when the game is in initial/waiting state", %{user1: user1, user2: user2, socket1: socket1} do
      {:ok, _} =
        AISettings.upsert(user1, %{"provider" => "openai", "default_model" => "gpt-4o-mini", "api_key" => "sk-key"})

      {:ok, game} = Game.Context.create_game(%{state: "waiting_opponent", players: [user1, user2], level: "easy"})
      {:ok, _reply, socket1} = subscribe_and_join(socket1, GameChannel, game_topic(game))

      ref = push(socket1, "ai:request_hint", %{"prompt" => "why?", "line" => 1})
      assert_reply(ref, :error, %{reason: "game_not_playing"})
    end

    test "returns a hint, decrements quota and broadcasts to the room", %{user1: user1, user2: user2, socket1: socket1} do
      {:ok, _} =
        AISettings.upsert(user1, %{"provider" => "openai", "default_model" => "gpt-4o-mini", "api_key" => "sk-key"})

      TestHTTP.set_response(ai_ok_response())
      game = start_playing_game(user1, user2)
      topic = game_topic(game)
      {:ok, _reply, socket1} = subscribe_and_join(socket1, GameChannel, topic)
      fail_check(socket1)

      ref = push(socket1, "ai:request_hint", %{"prompt" => "why?", "line" => 2})
      assert_reply(ref, :ok, %{prompt_id: prompt_id, status: "processing", hint_quota_left: 10})
      assert is_binary(prompt_id)

      assert_receive %Broadcast{
        topic: ^topic,
        event: "game:opponent_ai_processing",
        payload: %{prompt_id: ^prompt_id, user_id: user_id, provider: "openai", model: "gpt-4o-mini"}
      }

      assert user_id == user1.id

      assert_receive %Broadcast{
        topic: ^topic,
        event: "game:opponent_ai_hint",
        payload: %{
          id: hint_id,
          prompt_id: ^prompt_id,
          user_id: ^user_id,
          target_line: 2,
          hint_quota_left: 9,
          cooldown_seconds: 8,
          diagnostic: %{location: "Line 2, solution", issue: "Off by one", direction: "Check the index."},
          prompt: "why?"
        }
      }

      assert is_binary(hint_id)

      assert {:ok, %{hints_used: 1}} = Cachex.get(:ai_advisor_cache, {GameChannel, :ai_state, game.id, user1.id})
    end

    test "enforces cooldown and reports the remaining seconds", %{user1: user1, user2: user2, socket1: socket1} do
      {:ok, _} =
        AISettings.upsert(user1, %{"provider" => "openai", "default_model" => "gpt-4o-mini", "api_key" => "sk-key"})

      TestHTTP.set_response(ai_ok_response())
      game = start_playing_game(user1, user2)
      {:ok, _reply, socket1} = subscribe_and_join(socket1, GameChannel, game_topic(game))
      fail_check(socket1)

      put_ai_state(game.id, user1.id, %{hints_used: 1, cooldown_until: System.monotonic_time(:millisecond) + 40_000})

      ref = push(socket1, "ai:request_hint", %{"prompt" => "again", "line" => 2})
      assert_reply(ref, :error, %{reason: "Cooldown active", cooldown_seconds: cooldown})

      assert cooldown in 38..40
    end

    test "broadcasts an error when the provider fails", %{user1: user1, user2: user2, socket1: socket1} do
      {:ok, _} =
        AISettings.upsert(user1, %{"provider" => "openai", "default_model" => "gpt-4o-mini", "api_key" => "sk-key"})

      TestHTTP.set_response({:ok, 429, %{}})
      game = start_playing_game(user1, user2)
      topic = game_topic(game)
      {:ok, _reply, socket1} = subscribe_and_join(socket1, GameChannel, topic)
      fail_check(socket1)

      push(socket1, "ai:request_hint", %{"prompt" => "why?", "line" => 2})

      assert_receive %Broadcast{
        topic: ^topic,
        event: "game:opponent_ai_error",
        payload: %{user_id: user_id, reason: "rate_limited"}
      }

      assert user_id == user1.id
    end

    test "stops processing with a timeout error when the model never answers", %{
      user1: user1,
      user2: user2,
      socket1: socket1
    } do
      {:ok, _} =
        AISettings.upsert(user1, %{"provider" => "openai", "default_model" => "gpt-4o-mini", "api_key" => "sk-key"})

      Application.put_env(:codebattle, :ai_request_timeout, 200)
      on_exit(fn -> Application.delete_env(:codebattle, :ai_request_timeout) end)

      # The provider keeps the connection open and never answers: the task-level
      # timeout must fire instead of leaving the game stuck in `ai_processing?`.
      TestHTTP.set_response(fn _url, _headers, _body, _opts ->
        Process.sleep(:infinity)
      end)

      game = start_playing_game(user1, user2)
      topic = game_topic(game)
      {:ok, _reply, socket1} = subscribe_and_join(socket1, GameChannel, topic)
      fail_check(socket1)

      ref = push(socket1, "ai:request_hint", %{"prompt" => "why?", "line" => 2})
      assert_reply(ref, :ok, %{status: "processing", hint_quota_left: 10})

      assert_receive %Broadcast{
        topic: ^topic,
        event: "game:opponent_ai_processing",
        payload: %{user_id: user_id, provider: "openai", model: "gpt-4o-mini"}
      }

      assert user_id == user1.id

      assert_receive %Broadcast{
                       topic: ^topic,
                       event: "game:opponent_ai_error",
                       payload: %{user_id: user_id, reason: "timeout"}
                     },
                     5000

      assert user_id == user1.id
    end

    test "rejects when quota is exhausted", %{user1: user1, user2: user2, socket1: socket1} do
      {:ok, _} =
        AISettings.upsert(user1, %{"provider" => "openai", "default_model" => "gpt-4o-mini", "api_key" => "sk-key"})

      game = start_playing_game(user1, user2)
      {:ok, _reply, socket1} = subscribe_and_join(socket1, GameChannel, game_topic(game))
      fail_check(socket1)
      put_ai_state(game.id, user1.id, %{hints_used: 10, cooldown_until: nil})

      ref = push(socket1, "ai:request_hint", %{"prompt" => "why?", "line" => 1})
      assert_reply(ref, :error, %{reason: "quota_exceeded"})
    end

    test "rejects when AI is disabled or has no key", %{user1: user1, user2: user2, socket1: socket1} do
      game = start_playing_game(user1, user2)
      {:ok, _reply, socket1} = subscribe_and_join(socket1, GameChannel, game_topic(game))
      fail_check(socket1)

      ref = push(socket1, "ai:request_hint", %{"prompt" => "why?", "line" => 1})
      assert_reply(ref, :error, %{reason: "ai_disabled"})

      {:ok, _} = AISettings.upsert(user1, %{"provider" => "openai", "default_model" => "gpt-4o-mini"})

      ref = push(socket1, "ai:request_hint", %{"prompt" => "why?", "line" => 1})
      assert_reply(ref, :error, %{reason: "missing_api_key"})
    end

    test "rejects an empty prompt", %{user1: user1, user2: user2, socket1: socket1} do
      game = start_playing_game(user1, user2)
      {:ok, _reply, socket1} = subscribe_and_join(socket1, GameChannel, game_topic(game))

      ref = push(socket1, "ai:request_hint", %{"prompt" => "   ", "line" => 1})
      assert_reply(ref, :error, %{reason: "empty_prompt"})
    end
  end
end
