defmodule Codebattle.Vibe.Admin do
  @moduledoc "VibeBattle administration: the overview numbers and the tasks (one per runner game)."

  import Ecto.Query

  alias Codebattle.Repo
  alias Codebattle.Vibe.Context
  alias Codebattle.Vibe.Match
  alias Codebattle.Vibe.Submission
  alias Codebattle.Vibe.Task
  alias Codebattle.Vibe.Tournament

  @doc "Platform totals, every tournament with its numbers and every task with its usage."
  def overview(now \\ DateTime.utc_now()) do
    matches = match_counts()
    submissions = submission_counts()
    tasks = tasks()
    task_names = Map.new(tasks, &{&1.id, Task.title(&1.task)})

    tournaments =
      Tournament
      |> order_by(desc: :opens_at)
      |> Repo.all()
      |> Enum.map(&tournament_row(&1, now, task_names, matches, submissions))

    %{totals: totals(now), tournaments: tournaments, tasks: tasks, failures: recent_failures()}
  end

  defp tournament_row(tournament, now, task_names, matches, submissions) do
    count = fn mode, statuses ->
      Enum.sum(for status <- statuses, do: Map.get(matches, {tournament.id, mode, status}, 0))
    end

    {players, versions} = Map.get(submissions, tournament.id, {0, 0})

    %{
      id: tournament.id,
      title: tournament.title,
      task: task_names[tournament.task_id],
      status: Context.status(tournament, now),
      opens_at: tournament.opens_at,
      closes_at: tournament.closes_at,
      interval_minutes: tournament.interval_minutes,
      rounds: tournament.wave,
      last_round_at: tournament.last_round_at,
      players: players,
      submissions: versions,
      ranked: count.("ranked", ["completed"]),
      sandbox: count.("sandbox", ["completed", "rejected"]),
      queue: count.("ranked", ["queued", "running"]) + count.("sandbox", ["queued", "running"]),
      errors: count.("ranked", ["infra_error"]) + count.("sandbox", ["infra_error"])
    }
  end

  defp match_counts do
    from(m in Match,
      group_by: [m.tournament_id, m.mode, m.status],
      select: {m.tournament_id, m.mode, m.status, count()}
    )
    |> Repo.all()
    |> Map.new(fn {id, mode, status, n} -> {{id, mode, status}, n} end)
  end

  defp submission_counts do
    from(s in Submission,
      group_by: s.tournament_id,
      select: {s.tournament_id, count(s.user_id, :distinct), count()}
    )
    |> Repo.all()
    |> Map.new(fn {id, players, versions} -> {id, {players, versions}} end)
  end

  defp totals(now) do
    day_ago = DateTime.add(now, -86_400)

    %{
      tournaments: Repo.aggregate(Tournament, :count),
      players: Repo.one(from(s in Submission, select: count(s.user_id, :distinct))),
      submissions: Repo.aggregate(Submission, :count),
      ranked: Repo.aggregate(from(m in Match, where: m.mode == "ranked" and m.status == "completed"), :count),
      sandbox: Repo.aggregate(from(m in Match, where: m.mode == "sandbox"), :count),
      queue: Repo.aggregate(from(m in Match, where: m.status in ["queued", "running"]), :count),
      errors_24h: Repo.aggregate(from(m in Match, where: m.status == "infra_error" and m.updated_at > ^day_ago), :count)
    }
  end

  defp recent_failures do
    Repo.all(
      from(m in Match,
        where: m.status == "infra_error",
        order_by: [desc: m.updated_at],
        limit: 10,
        select: %{id: m.id, tournament_id: m.tournament_id, mode: m.mode, result: m.result, at: m.updated_at}
      )
    )
  end

  @doc "Every task with how many tournaments play it."
  def tasks do
    usage = Map.new(Repo.all(from(t in Tournament, group_by: t.task_id, select: {t.task_id, count()})))

    from(t in Task, order_by: t.slug)
    |> Repo.all()
    |> Enum.map(fn task ->
      %{
        id: task.id,
        task: task,
        tournaments: Map.get(usage, task.id, 0),
        custom_spec: task.spec not in [nil, %{}],
        overrides: map_size(task.settings || %{}) > 0
      }
    end)
  end

  def get_task(id), do: Repo.get(Task, id)

  def create_task(attrs), do: %Task{} |> Task.changeset(attrs) |> Repo.insert()

  @doc "The slug is what match specs and recordings refer to, so it is fixed once a tournament plays the task."
  def update_task(%Task{} = task, attrs) do
    attrs = if in_use?(task), do: Map.delete(attrs, "slug"), else: attrs
    task |> Task.changeset(attrs) |> Repo.update()
  end

  @doc "Only a task no tournament plays can be deleted."
  def delete_task(%Task{} = task) do
    if in_use?(task), do: {:error, :in_use}, else: Repo.delete(task)
  end

  def in_use?(%Task{id: id}), do: Repo.exists?(from(t in Tournament, where: t.task_id == ^id))

  @doc "The runner's catalogue (`GET /internal/v1/games`): slug => title, engine version, built-in bots."
  def runner_games do
    case Codebattle.Vibe.Client.games() do
      {:ok, %{"games" => games}} when is_list(games) -> {:ok, Map.new(games, &{&1["name"], &1})}
      {:error, reason} -> {:error, reason}
      _ -> {:error, :unexpected_response}
    end
  end
end
