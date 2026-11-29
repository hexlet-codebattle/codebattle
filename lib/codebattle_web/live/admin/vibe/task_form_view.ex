defmodule CodebattleWeb.Live.Admin.Vibe.TaskFormView do
  @moduledoc """
  Create or edit a VibeBattle task: a game the runner implements (the slug is its game name; "Load
  from runner" fills the title, engine version and built-in bots), the default tournament texts,
  the bot spec and the runner limits.
  """
  use CodebattleWeb, :live_view

  import CodebattleWeb.Live.Admin.Vibe.FormComponents

  alias Codebattle.Vibe.Admin
  alias Codebattle.Vibe.Task
  alias Codebattle.Vibe.Texts

  @impl true
  def mount(params, _session, socket) do
    case task(socket.assigns.live_action, params) do
      {:ok, task} ->
        {:ok,
         assign(socket,
           page_title: "VibeBattle task · Admin",
           task: task,
           locked: task != nil and Admin.in_use?(task),
           form: form_values(task),
           locale: "en",
           errors: [],
           runner: nil
         )}

      :error ->
        {:ok, socket |> put_flash(:error, "Task not found") |> push_navigate(to: "/admin/vibe")}
    end
  end

  defp task(:new, _params), do: {:ok, nil}

  defp task(:edit, %{"id" => id}) do
    with {id, ""} <- Integer.parse(id),
         %Task{} = task <- Admin.get_task(id) do
      {:ok, task}
    else
      _ -> :error
    end
  end

  defp form_values(nil) do
    %{
      "slug" => "",
      "title" => "",
      "engine_version" => "",
      "builtins" => "",
      "description" => %{},
      "rules" => %{},
      "spec" => %{},
      "settings" => "{}"
    }
  end

  defp form_values(task) do
    %{
      "slug" => task.slug,
      "title" => task.title,
      "engine_version" => task.engine_version,
      "builtins" => Enum.join(task.builtins, ", "),
      "description" => task.description || %{},
      "rules" => task.rules || %{},
      "spec" => task.spec || %{},
      "settings" => Jason.encode!(task.settings || %{}, pretty: true)
    }
  end

  @impl true
  def handle_event("locale", %{"locale" => locale}, socket), do: {:noreply, assign(socket, locale: Texts.locale(locale))}

  def handle_event("validate", %{"task" => params}, socket),
    do: {:noreply, assign(socket, form: Map.merge(socket.assigns.form, params))}

  def handle_event("runner", _params, socket) do
    slug = String.trim(socket.assigns.form["slug"] || "")

    case Admin.runner_games() do
      {:ok, catalogue} -> {:noreply, socket |> assign(runner: catalogue) |> apply_runner(catalogue[slug], slug)}
      {:error, reason} -> {:noreply, assign(socket, errors: ["The runner did not answer: #{inspect(reason)}"])}
    end
  end

  def handle_event("generic_spec", _params, socket) do
    form = socket.assigns.form

    spec =
      Map.new(Texts.locales(), fn locale ->
        current = Map.get(form["spec"] || %{}, locale, "")
        {locale, if(String.trim(current) == "", do: Texts.generic_task(locale), else: current)}
      end)

    {:noreply, assign(socket, form: Map.put(form, "spec", spec))}
  end

  def handle_event("save", %{"task" => params}, socket) do
    form = Map.merge(socket.assigns.form, params)

    case decode(form["settings"]) do
      nil ->
        {:noreply, assign(socket, form: form, errors: ["Limits must be a JSON object"])}

      settings ->
        case save(socket.assigns.task, attrs(form, settings)) do
          {:ok, task} ->
            {:noreply, socket |> put_flash(:info, "Saved task “#{Task.title(task)}”") |> push_navigate(to: "/admin/vibe")}

          {:error, reason} ->
            {:noreply, assign(socket, form: form, errors: error_lines(reason))}
        end
    end
  end

  defp attrs(form, settings) do
    %{
      "slug" => String.trim(form["slug"] || ""),
      "title" => String.trim(form["title"] || ""),
      "engine_version" => String.trim(form["engine_version"] || ""),
      "builtins" => String.split(form["builtins"] || "", ",", trim: true),
      "description" => compact_texts(form["description"]),
      "rules" => compact_texts(form["rules"]),
      "spec" => compact_texts(form["spec"]),
      "settings" => settings
    }
  end

  defp save(nil, attrs), do: Admin.create_task(attrs)
  defp save(task, attrs), do: Admin.update_task(task, attrs)

  defp apply_runner(socket, nil, slug) do
    known = socket.assigns.runner |> Map.keys() |> Enum.sort() |> Enum.join(", ")
    assign(socket, errors: ["The runner has no game “#{slug}”. It knows: #{known}"])
  end

  defp apply_runner(socket, entry, _slug) do
    form = socket.assigns.form
    title = if String.trim(form["title"] || "") == "", do: entry["title"] || "", else: form["title"]

    form =
      Map.merge(form, %{
        "title" => title,
        "engine_version" => entry["engine_version"] || "",
        "builtins" => Enum.join(entry["builtins"] || [], ", ")
      })

    assign(socket, form: form, errors: [])
  end

  defp decode(json) do
    case Jason.decode(json || "") do
      {:ok, map} when is_map(map) -> map
      _ -> nil
    end
  end

  defp effective(form, mode), do: Task.limits(%Task{settings: decode(form["settings"]) || %{}}, mode)

  @impl true
  def render(assigns) do
    assigns = assign(assigns, sandbox: effective(assigns.form, "sandbox"), ranked: effective(assigns.form, "ranked"))

    ~H"""
    <div class="admin-overview vibe-admin">
      <header class="admin-overview-header">
        <h1>{if @task, do: "Edit task", else: "New task"}</h1>
        <.link navigate="/admin/vibe" class="admin-action-secondary">Back</.link>
      </header>

      <.errors errors={@errors} />

      <form id="vibe-task-form" class="admin-card vibe-form" phx-change="validate" phx-submit="save">
        <div class="vibe-form-grid">
          <div class="vibe-field">
            <label for="vibe-task-slug">Runner game (slug)</label>
            <input
              id="vibe-task-slug"
              class="vibe-input mono"
              name="task[slug]"
              value={@form["slug"]}
              placeholder="snakes"
              readonly={@locked}
              required
            />
            <small class="vibe-hint">
              {if @locked,
                do: "Fixed: a tournament plays this task.",
                else: "The runner's game name; one task per game."}
            </small>
          </div>
          <div class="vibe-field">
            <label for="vibe-task-title">Title</label>
            <input
              id="vibe-task-title"
              class="vibe-input"
              name="task[title]"
              value={@form["title"]}
              placeholder="Snake Arena"
              maxlength="100"
              required
            />
          </div>
          <div class="vibe-field">
            <label for="vibe-task-engine">Engine version</label>
            <input
              id="vibe-task-engine"
              class="vibe-input mono"
              name="task[engine_version]"
              value={@form["engine_version"]}
              placeholder="snakes-v1"
              required
            />
          </div>
          <div class="vibe-field">
            <label for="vibe-task-bots">Built-in bots</label>
            <input
              id="vibe-task-bots"
              class="vibe-input mono"
              name="task[builtins]"
              value={@form["builtins"]}
              placeholder="bot-a-v1, bot-b-v1, bot-c-v1"
            />
            <small class="vibe-hint">Comma-separated, 1–3; they fill empty seats.</small>
          </div>
        </div>

        <div class="vibe-field-row">
          <button type="button" class="admin-action-secondary" phx-click="runner">Load from runner</button>
          <small :if={@runner} class="vibe-hint">
            Runner games: {@runner |> Map.keys() |> Enum.sort() |> Enum.join(", ")}
          </small>
        </div>

        <.localized
          name="task[description]"
          label="Tournament description (markdown)"
          values={@form["description"]}
          locale={@locale}
          rows={8}
          hint="Tournaments playing this task show it unless they have their own."
        />
        <.localized
          name="task[rules]"
          label="Tournament rules (markdown)"
          values={@form["rules"]}
          locale={@locale}
          rows={14}
        />

        <div class="vibe-field-row">
          <button type="button" class="admin-action-secondary" phx-click="generic_spec">
            Fill empty languages with the generic bot spec
          </button>
        </div>

        <.localized
          name="task[spec]"
          label="Bot spec (markdown)"
          values={@form["spec"]}
          locale={@locale}
          rows={18}
          hint="Shown in the Task tab and to AI agents over MCP. {{limits}} is replaced by the limits table; empty means a generic spec."
        />

        <div class="vibe-form-grid">
          <div class="vibe-field vibe-span-2">
            <label for="vibe-task-settings">Limit overrides (JSON)</label>
            <textarea
              id="vibe-task-settings"
              class="vibe-input vibe-markdown"
              name="task[settings]"
              rows="10"
            >{@form["settings"]}</textarea>
            <small class="vibe-hint">
              E.g. {~s({"ranked": {"cpu_budget_ms": 5000}, "sandbox": {"max_source_lines": 512}})}. Keys from the table; positive integers.
            </small>
          </div>
          <div class="vibe-field vibe-span-2">
            <label>Effective limits</label>
            <table class="vibe-table vibe-limits">
              <thead>
                <tr>
                  <th>Limit</th><th class="num">Sandbox</th><th class="num">Ranked</th>
                </tr>
              </thead>
              <tbody>
                <tr :for={key <- Enum.sort(Map.keys(@ranked))}>
                  <td class="mono">{key}</td>
                  <td class="num">{@sandbox[key]}</td>
                  <td class="num">{@ranked[key]}</td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>

        <div class="vibe-field-row">
          <button type="submit" class="admin-action-primary" phx-disable-with="Saving…">
            {if @task, do: "Save changes", else: "Create task"}
          </button>
        </div>
      </form>
    </div>
    """
  end
end
