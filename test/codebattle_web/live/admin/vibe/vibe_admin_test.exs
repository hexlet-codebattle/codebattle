defmodule CodebattleWeb.Live.Admin.VibeAdminTest do
  use CodebattleWeb.ConnCase, async: false

  alias Codebattle.Vibe.Admin
  alias Codebattle.Vibe.Context
  alias Codebattle.Vibe.Task
  alias Codebattle.Vibe.Tournament

  setup %{conn: conn} do
    %{conn: log_in_user(conn, insert(:admin).id)}
  end

  defp snakes_task, do: Repo.get_by!(Task, slug: "snakes")

  test "the overview lists tournaments and tasks with their numbers", %{conn: conn} do
    now = DateTime.utc_now()

    {:ok, tournament} =
      Context.create_tournament("Snake Cup", DateTime.add(now, -60), DateTime.add(now, 3600), 15, "snakes")

    {:ok, _view, html} = live(conn, "/admin/vibe")

    assert html =~ "Snake Cup"
    assert html =~ "active"
    assert html =~ "Snake Arena"
    assert html =~ "/admin/vibe/tournaments/#{tournament.id}/edit"
  end

  test "creates a tournament with localized texts", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/admin/vibe/tournaments/new")
    task = snakes_task()

    view
    |> form("form",
      tournament: %{
        title: "Winter Vibe",
        task_id: task.id,
        opens_at: "2030-01-01T10:00",
        closes_at: "2030-01-08T10:00",
        interval_minutes: "60",
        sandbox_limit: "50",
        description: %{en: "Hello", ru: "Привет", es: "", zh: ""},
        rules: %{en: "", ru: "", es: "", zh: ""}
      }
    )
    |> render_submit()

    assert_redirect(view, "/admin/vibe")

    tournament = Repo.get_by!(Tournament, title: "Winter Vibe")
    assert tournament.task_id == task.id
    assert tournament.sandbox_limit == 50
    assert tournament.description == %{"en" => "Hello", "ru" => "Привет"}
    assert tournament.rules == %{}
    assert tournament.opens_at == ~U[2030-01-01 10:00:00.000000Z]
  end

  test "shows errors for an invalid schedule", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/admin/vibe/tournaments/new")

    html =
      view
      |> form("form", tournament: %{title: "Bad", opens_at: "2030-01-08T10:00", closes_at: "2030-01-01T10:00"})
      |> render_submit()

    assert html =~ "Could not save"
    refute Repo.get_by(Tournament, title: "Bad")
  end

  test "lifecycle buttons open, cancel and delete a tournament", %{conn: conn} do
    now = DateTime.utc_now()

    {:ok, tournament} =
      Context.create_tournament("Later Cup", DateTime.add(now, 3600), DateTime.add(now, 7200), 15, "snakes")

    {:ok, view, _html} = live(conn, "/admin/vibe")

    view |> element(~s(button[phx-value-action="start"][phx-value-id="#{tournament.id}"])) |> render_click()
    assert Context.status(Repo.reload!(tournament)) == "active"

    view |> element(~s(button[phx-value-action="cancel"][phx-value-id="#{tournament.id}"])) |> render_click()
    assert Repo.reload!(tournament).state == "canceled"

    html = view |> element(~s(button[phx-value-action="delete"][phx-value-id="#{tournament.id}"])) |> render_click()
    assert html =~ "Tournament deleted"
    refute Repo.get(Tournament, tournament.id)
  end

  test "creates a task for a runner game, then a tournament that plays it", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/admin/vibe/tasks/new")

    html =
      view
      |> form("#vibe-task-form", task: %{slug: "Bad Slug", title: "X", engine_version: "x-v1", builtins: "a"})
      |> render_submit()

    assert html =~ "slug use lowercase"

    html =
      view
      |> form("#vibe-task-form",
        task: %{slug: "tron", title: "X", engine_version: "x-v1", builtins: "a", settings: ~s({"ranked": {"nope": 1}})}
      )
      |> render_submit()

    assert html =~ "settings must map"

    view
    |> form("#vibe-task-form",
      task: %{
        slug: "tron",
        title: "Light Cycles",
        engine_version: "tron-v1",
        builtins: "wall-hugger-v1, chaser-v1",
        description: %{en: "Ride", ru: "", es: "", zh: ""},
        rules: %{en: "", ru: "", es: "", zh: ""},
        spec: %{en: "# Spec {{limits}}", ru: "", es: "", zh: ""},
        settings: ~s({"ranked": {"cpu_budget_ms": 5000}})
      }
    )
    |> render_submit()

    assert_redirect(view, "/admin/vibe")
    task = Repo.get_by!(Task, slug: "tron")
    assert task.builtins == ~w(wall-hugger-v1 chaser-v1)
    assert task.description == %{"en" => "Ride"}
    assert Task.limits(task, "ranked")["cpu_budget_ms"] == 5000

    now = DateTime.utc_now()
    {:ok, tournament} = Context.create_tournament("Tron Cup", DateTime.add(now, -60), DateTime.add(now, 3600), 15, "tron")

    assert tournament.task_id == task.id
    assert Context.game_title("tron") == "Light Cycles"
    assert Context.description(tournament, nil, "ru") == "Ride"
    assert Context.task_description(task, nil, "ru") =~ "| 5 с |"

    # One task per runner game; the slug is fixed once a tournament plays the task.
    assert {:error, %Ecto.Changeset{}} =
             Admin.create_task(%{
               "slug" => "tron",
               "title" => "Again",
               "engine_version" => "tron-v1",
               "builtins" => ["a"]
             })

    {:ok, task} = Admin.update_task(task, %{"slug" => "renamed", "title" => "Cycles"})
    assert task.slug == "tron"
    assert task.title == "Cycles"
    assert {:error, :in_use} = Admin.delete_task(task)

    {:ok, _view, html} = live(conn, "/admin/vibe")
    assert html =~ "tron-v1"
  end

  test "a task used by a tournament cannot be deleted", %{conn: conn} do
    task = snakes_task()
    now = DateTime.utc_now()
    {:ok, _tournament} = Context.create_tournament("Cup", DateTime.add(now, 60), DateTime.add(now, 3600), 15, "snakes")

    assert {:error, :in_use} = Admin.delete_task(task)
    {:ok, _view, html} = live(conn, "/admin/vibe")
    refute html =~ ~s(phx-click="delete_task" phx-value-id="#{task.id}")
  end
end
