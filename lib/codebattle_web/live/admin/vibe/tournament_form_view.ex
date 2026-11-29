defmodule CodebattleWeb.Live.Admin.Vibe.TournamentFormView do
  @moduledoc "Create or edit a VibeBattle tournament: schedule, task, limits and localized texts."
  use CodebattleWeb, :live_view

  import CodebattleWeb.Live.Admin.Vibe.FormComponents

  alias Codebattle.Vibe.Admin
  alias Codebattle.Vibe.Context
  alias Codebattle.Vibe.Texts

  @impl true
  def mount(params, _session, socket) do
    tasks = Admin.tasks()

    case tournament(socket.assigns.live_action, params) do
      {:ok, tournament} ->
        {:ok,
         assign(socket,
           page_title: "VibeBattle tournament · Admin",
           tournament: tournament,
           tasks: tasks,
           form: form_values(tournament, tasks),
           locale: "en",
           errors: []
         )}

      :error ->
        {:ok, socket |> put_flash(:error, "Tournament not found") |> push_navigate(to: "/admin/vibe")}
    end
  end

  defp tournament(:new, _params), do: {:ok, nil}

  defp tournament(:edit, %{"id" => id}) do
    with {id, ""} <- Integer.parse(id),
         %{} = tournament <- Context.get(id) do
      {:ok, tournament}
    else
      _ -> :error
    end
  end

  defp form_values(nil, tasks) do
    now = DateTime.utc_now()
    task = List.first(tasks)

    %{
      "title" => "",
      "task_id" => task && to_string(task.id),
      "opens_at" => local(DateTime.add(now, 3600)),
      "closes_at" => local(DateTime.add(now, 7 * 86_400)),
      "interval_minutes" => "60",
      "sandbox_limit" => "100",
      "description" => %{},
      "rules" => %{}
    }
  end

  defp form_values(tournament, _tasks) do
    %{
      "title" => tournament.title,
      "task_id" => to_string(tournament.task_id),
      "opens_at" => local(tournament.opens_at),
      "closes_at" => local(tournament.closes_at),
      "interval_minutes" => to_string(tournament.interval_minutes),
      "sandbox_limit" => to_string(tournament.sandbox_limit),
      "description" => tournament.description || %{},
      "rules" => tournament.rules || %{}
    }
  end

  # <input type="datetime-local"> in UTC.
  defp local(datetime), do: Calendar.strftime(datetime, "%Y-%m-%dT%H:%M")

  defp utc(value) when is_binary(value) do
    case NaiveDateTime.from_iso8601(if String.length(value) == 16, do: value <> ":00", else: value) do
      {:ok, naive} -> DateTime.to_iso8601(DateTime.from_naive!(naive, "Etc/UTC"))
      _ -> nil
    end
  end

  defp utc(_value), do: nil

  @impl true
  def handle_event("locale", %{"locale" => locale}, socket), do: {:noreply, assign(socket, locale: Texts.locale(locale))}

  def handle_event("validate", %{"tournament" => params}, socket),
    do: {:noreply, assign(socket, form: Map.merge(socket.assigns.form, params))}

  def handle_event("defaults", _params, socket) do
    form = socket.assigns.form
    task = task(socket.assigns.tasks, form["task_id"])

    form =
      form
      |> Map.put("description", fill(form["description"], task && task.description))
      |> Map.put("rules", fill(form["rules"], task && task.rules))

    {:noreply, assign(socket, form: form)}
  end

  def handle_event("save", %{"tournament" => params}, socket) do
    form = Map.merge(socket.assigns.form, params)

    attrs = %{
      "title" => String.trim(form["title"] || ""),
      "task_id" => form["task_id"],
      "opens_at" => utc(form["opens_at"]),
      "closes_at" => utc(form["closes_at"]),
      "interval_minutes" => form["interval_minutes"],
      "sandbox_limit" => form["sandbox_limit"],
      "description" => compact_texts(form["description"]),
      "rules" => compact_texts(form["rules"])
    }

    case save(socket.assigns.tournament, attrs) do
      {:ok, tournament} ->
        {:noreply,
         socket
         |> put_flash(:info, "Saved “#{tournament.title}”")
         |> push_navigate(to: "/admin/vibe")}

      {:error, reason} ->
        {:noreply, assign(socket, form: form, errors: error_lines(reason))}
    end
  end

  defp save(nil, attrs) do
    case Context.admin_create(attrs) do
      {:error, :invalid} -> {:error, :invalid_title_task_or_schedule}
      result -> result
    end
  end

  defp save(tournament, attrs) do
    Context.update_tournament(tournament, Map.delete(attrs, "task_id"))
  end

  defp task(tasks, task_id) do
    case Enum.find(tasks, &(to_string(&1.id) == task_id)) do
      nil -> nil
      row -> row.task
    end
  end

  # Empty languages take the task's default text.
  defp fill(texts, defaults) do
    Map.new(Texts.locales(), fn locale ->
      current = Map.get(texts || %{}, locale, "")
      {locale, if(String.trim(current) == "", do: Map.get(defaults || %{}, locale, ""), else: current)}
    end)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="admin-overview vibe-admin">
      <header class="admin-overview-header">
        <h1>{if @tournament, do: "Edit tournament", else: "New tournament"}</h1>
        <div class="vibe-actions">
          <a
            :if={@tournament}
            href={"/vibe/tournaments/#{@tournament.id}"}
            target="_blank"
            class="admin-action-secondary"
          >
            Open page
          </a>
          <.link navigate="/admin/vibe" class="admin-action-secondary">Back</.link>
        </div>
      </header>

      <.errors errors={@errors} />

      <form
        id="vibe-tournament-form"
        class="admin-card vibe-form"
        phx-change="validate"
        phx-submit="save"
      >
        <div class="vibe-form-grid">
          <div class="vibe-field vibe-span-2">
            <label for="vibe-title">Title</label>
            <input
              id="vibe-title"
              class="vibe-input"
              name="tournament[title]"
              value={@form["title"]}
              maxlength="100"
              required
            />
          </div>

          <div class="vibe-field vibe-span-2">
            <label for="vibe-task">Task</label>
            <select
              id="vibe-task"
              class="vibe-input"
              name="tournament[task_id]"
              disabled={@tournament != nil}
            >
              <option
                :for={task <- @tasks}
                value={task.id}
                selected={to_string(task.id) == @form["task_id"]}
              >
                {Codebattle.Vibe.Task.title(task.task)} ({task.task.slug})
              </option>
            </select>
            <small :if={@tournament} class="vibe-hint">The task is fixed once the tournament exists.</small>
          </div>

          <div class="vibe-field">
            <label for="vibe-opens">Opens (UTC)</label>
            <input
              id="vibe-opens"
              type="datetime-local"
              class="vibe-input"
              name="tournament[opens_at]"
              value={@form["opens_at"]}
              required
            />
          </div>
          <div class="vibe-field">
            <label for="vibe-closes">Closes (UTC)</label>
            <input
              id="vibe-closes"
              type="datetime-local"
              class="vibe-input"
              name="tournament[closes_at]"
              value={@form["closes_at"]}
              required
            />
          </div>
          <div class="vibe-field">
            <label for="vibe-interval">Round interval, minutes</label>
            <input
              id="vibe-interval"
              type="number"
              min="1"
              max="1440"
              class="vibe-input"
              name="tournament[interval_minutes]"
              value={@form["interval_minutes"]}
            />
            <small class="vibe-hint">The hourly job plays a round only when a bot changed.</small>
          </div>
          <div class="vibe-field">
            <label for="vibe-sandbox">Sandbox runs per player</label>
            <input
              id="vibe-sandbox"
              type="number"
              min="1"
              max="10000"
              class="vibe-input"
              name="tournament[sandbox_limit]"
              value={@form["sandbox_limit"]}
            />
          </div>
        </div>

        <div class="vibe-field-row">
          <button type="button" class="admin-action-secondary" phx-click="defaults">
            Fill empty languages with the task's texts
          </button>
        </div>

        <.localized
          name="tournament[description]"
          label="Description (markdown)"
          values={@form["description"]}
          locale={@locale}
          rows={8}
        />
        <.localized
          name="tournament[rules]"
          label="Rules (markdown)"
          values={@form["rules"]}
          locale={@locale}
          rows={14}
        />

        <div class="vibe-field-row">
          <button type="submit" class="admin-action-primary" phx-disable-with="Saving…">
            {if @tournament, do: "Save changes", else: "Create tournament"}
          </button>
        </div>
      </form>
    </div>
    """
  end
end
