defmodule Codebattle.Vibe.Worker do
  @moduledoc false

  use Oban.Worker, queue: :vibe, max_attempts: 10

  import Ecto.Query

  alias Codebattle.Repo
  alias Codebattle.Vibe.Client
  alias Codebattle.Vibe.Context
  alias Codebattle.Vibe.Match
  alias Codebattle.Vibe.Submission
  alias Codebattle.Vibe.Tournament

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"match_id" => match_id}} = job) do
    match = Repo.get(Match, match_id)

    cond do
      # Deleted by a tournament restart.
      is_nil(match) -> {:cancel, :match_deleted}
      not Client.configured?() -> {:snooze, 300}
      Context.terminal?(match) -> publish(match)
      true -> dispatch(match, job)
    end
  end

  defp dispatch(match, job) do
    case reserve(match) do
      {:ok, match} -> play(match, job)
      {:error, :quota} -> {:snooze, 30}
    end
  end

  # One request: the runner plays the match and answers with the result and the recording.
  # A lost answer is safe to retry, the match is simply played again from the stored spec.
  defp play(match, job) do
    expected_id = to_string(match.id)
    match = match |> Ecto.Changeset.change(status: "running") |> Repo.update!()

    case Client.run(match.id, match.spec |> Map.delete("builtins") |> Map.put("seats", seats(match))) do
      {:ok, %{"match_id" => ^expected_id, "status" => status} = outcome} when status in ["completed", "rejected"] ->
        case recording(outcome["recording"]) do
          {:ok, bytes} -> finish(match, outcome, bytes)
          error -> retry_or_fail(match, job, error)
        end

      {:error, 429} ->
        match |> Ecto.Changeset.change(started_at: nil, status: "queued") |> Repo.update!()
        {:snooze, 5}

      {:error, status} when status in [400, 401, 413, 415, 422] ->
        fail(
          match,
          "runner_rejected",
          "The runner refused this match (HTTP #{status}); usually a runner/Codebattle version mismatch."
        )

      error ->
        retry_or_fail(match, job, error)
    end
  end

  defp retry_or_fail(match, %Oban.Job{attempt: attempt, max_attempts: max}, error) do
    if attempt >= max do
      fail(match, "runner_unavailable", "The runner could not play this match after #{max} attempts.")
    else
      {:error, error}
    end
  end

  # A ranked match that could not be played does not count as "this lineup already played":
  # clearing the fingerprint lets the next hourly run start the round again.
  # The reason goes into the result so the player (and their assistant) can see what happened.
  defp fail(match, code, message) do
    hint =
      if match.automatic,
        do: "Run the check again: run_vibe_practice with this version's submission_id (or \"Check again\" in My bots).",
        else: "The round will be retried at the next hourly run."

    error = %{"code" => code, "message" => message, "retry" => hint}
    match = match |> Ecto.Changeset.change(status: "infra_error", result: %{"error" => error}) |> Repo.update!()

    if match.mode == "ranked" and not Regex.match?(~r/^\d+:s/, match.schedule_key || "") do
      Repo.update_all(from(t in Tournament, where: t.id == ^match.tournament_id), set: [round_fingerprint: nil])
    end

    publish(match)
  end

  defp finish(match, outcome, bytes) do
    # The recording lives in its own column; keep only its metadata in the stored outcome.
    outcome =
      if is_map(outcome["recording"]), do: update_in(outcome, ["recording"], &Map.delete(&1, "data")), else: outcome

    {:ok, saved} = Repo.transaction(fn -> persist_outcome(match.id, outcome, bytes) end)
    publish(saved)
  end

  defp publish(saved) do
    Context.match_finished(saved)

    Phoenix.PubSub.broadcast(
      Codebattle.PubSub,
      "vibe:tournament:#{saved.tournament_id}",
      {:vibe_match_finished, Map.take(saved, [:id, :mode, :status, :schedule_key])}
    )

    :ok
  end

  defp reserve(match) do
    Repo.transaction(fn ->
      tournament = Repo.one!(from t in Tournament, where: t.id == ^match.tournament_id, lock: "FOR UPDATE")
      match = Repo.get!(Match, match.id)
      reserve_start(match, tournament)
    end)
  end

  defp reserve_start(%Match{started_at: started_at} = match, _tournament) when not is_nil(started_at), do: match

  defp reserve_start(match, tournament) do
    now = DateTime.utc_now()
    if match.mode == "sandbox" and quota_used?(match, tournament, now), do: Repo.rollback(:quota)
    Repo.update!(Ecto.Changeset.change(match, started_at: now))
  end

  defp quota_used?(match, tournament, now) do
    cutoff = DateTime.add(now, -3600, :second)

    runs =
      from m in Match,
        where: m.mode == "sandbox" and m.tournament_id == ^tournament.id and m.started_at > ^cutoff

    Repo.aggregate(runs, :count) >= tournament.sandbox_limit or
      (not match.automatic and
         Repo.aggregate(from(m in runs, where: not m.automatic), :count) >=
           max(1, div(tournament.sandbox_limit, 4)))
  end

  defp seats(match) do
    subs =
      from(s in Submission, where: s.id in ^Enum.reject(match.submission_ids, &is_nil/1))
      |> Repo.all()
      |> Map.new(&{&1.id, &1})

    match
    |> Context.lineup()
    |> Enum.with_index(1)
    |> Enum.map(fn
      {{:player, _user_id, id}, seat} ->
        sub = Map.fetch!(subs, id)

        %{
          "seat" => seat,
          "kind" => "submission",
          "submission_id" => to_string(id),
          "source_code" => sub.source_code,
          "language" => sub.language
        }

      {{:bot, bot}, seat} ->
        %{"seat" => seat, "kind" => "builtin", "bot_id" => bot}
    end)
  end

  defp persist_outcome(id, outcome, recording) do
    current = Repo.one!(from m in Match, where: m.id == ^id, lock: "FOR UPDATE")

    if Context.terminal?(current) do
      current
    else
      Repo.update!(Ecto.Changeset.change(current, status: outcome["status"], result: outcome, recording: recording))
    end
  end

  defp recording(nil), do: {:ok, nil}

  defp recording(%{"data" => data, "size_bytes" => size, "sha256" => digest}) when size in 1..262_144 do
    with {:ok, bytes} when byte_size(bytes) == size <- Base.decode64(data),
         ^digest <- Base.encode16(:crypto.hash(:sha256, bytes), case: :lower) do
      {:ok, bytes}
    else
      _ -> {:error, :corrupt_recording}
    end
  end

  defp recording(_metadata), do: {:error, :invalid_recording}
end
