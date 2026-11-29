defmodule Codebattle.Vibe.WorkerTest do
  # Global runner config and a real HTTP listener: not async.
  use Codebattle.DataCase, async: false

  alias Codebattle.Vibe.Context
  alias Codebattle.Vibe.Match
  alias Codebattle.Vibe.Worker

  defmodule FakeRunner do
    @moduledoc false
    @behaviour Plug

    import Plug.Conn

    def init(test), do: test

    def call(%{method: "POST", path_info: ["internal", "v1", "matches", id]} = conn, test) do
      {:ok, body, conn} = read_body(conn)
      send(test, {:runner_request, id, get_req_header(conn, "authorization"), Jason.decode!(body)})

      case :persistent_term.get({__MODULE__, :reply}) do
        {:status, status} ->
          send_resp(conn, status, ~s({"error":{"code":"busy"}}))

        {kind, recording} ->
          digest = if kind == :corrupt, do: String.duplicate("0", 64), else: sha256(recording)

          outcome = %{
            "match_id" => id,
            "status" => "completed",
            "result" => %{"turns_played" => 12, "placements" => [%{"seat" => 1, "score" => 7, "place" => 1}]},
            "validation" => %{"status" => "passed"},
            "recording" => %{
              "format_version" => 2,
              "size_bytes" => byte_size(recording),
              "sha256" => digest,
              "data" => Base.encode64(recording)
            }
          }

          conn |> put_resp_content_type("application/json") |> send_resp(200, Jason.encode!(outcome))
      end
    end

    defp sha256(bytes), do: Base.encode16(:crypto.hash(:sha256, bytes), case: :lower)
  end

  @token String.duplicate("t", 32)

  setup do
    server = start_supervised!({Bandit, plug: {FakeRunner, self()}, ip: :loopback, port: 0})
    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)
    previous = Map.new([:vibe_runner_url, :vibe_runner_token], &{&1, Application.get_env(:codebattle, &1)})
    Application.put_env(:codebattle, :vibe_runner_url, "http://127.0.0.1:#{port}")
    Application.put_env(:codebattle, :vibe_runner_token, @token)

    on_exit(fn ->
      Enum.each(previous, fn {key, value} -> Application.put_env(:codebattle, key, value) end)
      :persistent_term.erase({FakeRunner, :reply})
    end)

    now = DateTime.utc_now()
    {:ok, tournament} = Context.create_tournament("Snakes", DateTime.add(now, -60), DateTime.add(now, 60), 15, "snakes")
    %{tournament: tournament, user: insert(:user)}
  end

  test "one request plays the sandbox match and stores the result and recording", context do
    recording = <<"VIBE", 2, 2, 137::little-64, 0>>
    :persistent_term.put({FakeRunner, :reply}, {:outcome, recording})

    {:ok, %{match_id: id}} =
      Context.submit(context.tournament.id, context.user.id, "def decide(o):\n    return {'move': 'north'}", "k1")

    assert_received {:runner_request, request_id, ["Bearer " <> @token], spec}
    assert request_id == to_string(id)
    assert spec["mode"] == "sandbox"
    assert spec["game"]["engine_version"] == "snakes-v1"

    assert [%{"kind" => "submission"}, %{"bot_id" => "apple-chaser-v1"}, %{"bot_id" => "space-keeper-v1"}, _] =
             spec["seats"]

    match = Repo.get!(Match, id)
    assert match.status == "completed"
    assert match.recording == recording
    assert match.result["validation"] == %{"status" => "passed"}
    refute Map.has_key?(match.result["recording"], "data"), "the recording is stored once, in its column"
  end

  test "a busy runner puts the match back in the queue", context do
    :persistent_term.put({FakeRunner, :reply}, {:status, 429})

    {:ok, %{match_id: id}} =
      Context.submit(context.tournament.id, context.user.id, "def decide(o):\n    return {'move': 'east'}", "k2")

    assert_received {:runner_request, _, _, _}
    match = Repo.get!(Match, id)
    assert match.status == "queued"
    assert is_nil(match.started_at)
    assert is_nil(match.recording)
  end

  test "a corrupted recording is not stored", context do
    :persistent_term.put({FakeRunner, :reply}, {:corrupt, <<"VIBE", 2, 2, 1::little-64, 0>>})

    {:ok, %{match_id: id}} =
      Context.submit(context.tournament.id, context.user.id, "def decide(o):\n    return {'move': 'west'}", "k3")

    match = Repo.get!(Match, id)
    assert match.status == "running", "left for the next attempt"
    assert is_nil(match.recording)
  end

  test "after the last failed attempt the match becomes infra_error", context do
    :persistent_term.put({FakeRunner, :reply}, {:status, 503})

    {:ok, %{match_id: id}} =
      Context.submit(context.tournament.id, context.user.id, "def decide(o):\n    return {'move': 'south'}", "k4")

    assert Repo.get!(Match, id).status == "running"
    last = %Oban.Job{args: %{"match_id" => id}, attempt: 10, max_attempts: 10}
    assert :ok = Worker.perform(last)
    assert Repo.get!(Match, id).status == "infra_error"
  end

  test "a ranked match the runner refuses lets the next hourly run retry the round", context do
    :persistent_term.put({FakeRunner, :reply}, {:status, 422})
    tournament = Repo.update!(Ecto.Changeset.change(context.tournament, round_fingerprint: "played"))

    match =
      Repo.insert!(%Match{
        tournament_id: tournament.id,
        mode: "ranked",
        spec: %{"game" => %{"name" => "snakes", "engine_version" => "snakes-v1"}},
        submission_ids: [],
        user_ids: []
      })

    assert :ok = Worker.perform(%Oban.Job{args: %{"match_id" => match.id}, attempt: 1, max_attempts: 10})
    failed = Repo.get!(Match, match.id)
    assert failed.status == "infra_error"
    assert %{"error" => %{"code" => "runner_rejected", "message" => message}} = failed.result
    assert message =~ "422"
    assert is_nil(Context.get(tournament.id).round_fingerprint)
  end

  test "a check that failed for infrastructure reasons runs again and can unlock the version", context do
    :persistent_term.put({FakeRunner, :reply}, {:status, 422})

    {:ok, %{match_id: check, submission_id: submission}} =
      Context.submit(context.tournament.id, context.user.id, "def decide(o):\n    return {'move': 'stay'}", "k9")

    assert %{status: "infra_error", result: %{"error" => %{"retry" => retry}}} = Repo.get!(Match, check)
    assert retry =~ "run_vibe_practice"
    assert {:error, :validation_required} = Context.enter(context.tournament.id, context.user.id, submission)

    # The runner is back: practice re-runs the same automatic check instead of a new match.
    :persistent_term.put({FakeRunner, :reply}, {:outcome, <<"VIBE", 2, 2, 137::little-64, 0>>})
    assert {:ok, %{id: ^check}} = Context.practice(context.tournament.id, context.user.id, submission)
    assert %{status: "completed", automatic: true} = Repo.get!(Match, check)
    assert {:ok, _} = Context.enter(context.tournament.id, context.user.id, submission)
  end
end
