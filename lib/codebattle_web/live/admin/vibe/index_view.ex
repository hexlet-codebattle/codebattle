defmodule CodebattleWeb.Live.Admin.Vibe.IndexView do
  @moduledoc "VibeBattle admin: totals, tournaments with lifecycle actions, tasks and recent runner failures."
  use CodebattleWeb, :live_view

  alias Codebattle.Vibe.Admin
  alias Codebattle.Vibe.Context

  @actions %{
    "start" => {&Context.start_tournament/1, "Tournament opened"},
    "finish" => {&Context.finish_tournament/1, "Tournament closed, the final is queued"},
    "cancel" => {&Context.cancel_tournament/1, "Tournament canceled"},
    "restart" => {&Context.restart_tournament/1, "Tournament restarted: participants and matches deleted"},
    "run_round" => {&Context.run_round/1, "Round queued"},
    "delete" => {&Context.delete_tournament/1, "Tournament deleted"}
  }

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: :timer.send_interval(10_000, :refresh)
    {:ok, socket |> assign(page_title: "VibeBattle · Admin") |> load()}
  end

  @impl true
  def handle_info(:refresh, socket), do: {:noreply, load(socket)}

  @impl true
  def handle_event("tournament", %{"action" => action, "id" => id}, socket) do
    with {fun, message} <- Map.get(@actions, action),
         {id, ""} <- Integer.parse(id),
         {:ok, _result} <- fun.(id) do
      {:noreply, socket |> put_flash(:info, message) |> load()}
    else
      {:error, reason} -> {:noreply, socket |> put_flash(:error, error_message(reason)) |> load()}
      _ -> {:noreply, put_flash(socket, :error, "Unknown action")}
    end
  end

  def handle_event("delete_task", %{"id" => id}, socket) do
    with {id, ""} <- Integer.parse(id),
         %{} = task <- Admin.get_task(id),
         {:ok, _task} <- Admin.delete_task(task) do
      {:noreply, socket |> put_flash(:info, "Task deleted") |> load()}
    else
      {:error, :in_use} -> {:noreply, put_flash(socket, :error, "The task is played by a tournament")}
      _ -> {:noreply, put_flash(socket, :error, "Task not found")}
    end
  end

  def handle_event("refresh", _params, socket), do: {:noreply, load(socket)}

  defp load(socket), do: assign(socket, overview: Admin.overview())

  defp error_message(:invalid_transition), do: "Not possible in the current state"
  defp error_message(:not_live), do: "The tournament is not active"
  defp error_message(:round_running), do: "A round is still being played"
  defp error_message(:no_entries), do: "No bots have entered yet"
  defp error_message(:not_found), do: "Tournament not found"
  defp error_message(reason), do: "Failed: #{inspect(reason)}"

  @impl true
  def render(assigns) do
    ~H"""
    <div class="admin-overview vibe-admin">
      <header class="admin-overview-header">
        <h1><span class="vibe-word">Vibe</span>Battle</h1>
        <div class="vibe-actions">
          <.link navigate="/admin/vibe/tasks/new" class="admin-action-secondary">New task</.link>
          <.link navigate="/admin/vibe/tournaments/new" class="admin-action-primary">
            <span aria-hidden="true">+</span> New tournament
          </.link>
        </div>
      </header>

      <.flashes flash={@flash} />

      <section class="admin-totals vibe-totals" aria-label="VibeBattle totals">
        <.stat label="Tournaments" value={@overview.totals.tournaments} />
        <.stat label="Players" value={@overview.totals.players} />
        <.stat label="Bot versions" value={@overview.totals.submissions} />
        <.stat label="Ranked games" value={@overview.totals.ranked} />
        <.stat label="Sandbox runs" value={@overview.totals.sandbox} />
        <.stat label="In queue" value={@overview.totals.queue} />
        <.stat
          label="Runner errors · 24h"
          value={@overview.totals.errors_24h}
          alert={@overview.totals.errors_24h > 0}
        />
      </section>

      <section class="admin-card">
        <div class="admin-card-header">
          <h2>Tournaments</h2>
          <button type="button" class="admin-action-secondary" phx-click="refresh">Refresh</button>
        </div>
        <div class="vibe-table-wrap">
          <table class="vibe-table">
            <thead>
              <tr>
                <th>#</th>
                <th>Title</th>
                <th>State</th>
                <th>Schedule (UTC)</th>
                <th class="num">Players</th>
                <th class="num">Versions</th>
                <th class="num">Rounds</th>
                <th class="num">Ranked</th>
                <th class="num">Sandbox</th>
                <th class="num">Queue</th>
                <th class="num">Errors</th>
                <th>Actions</th>
              </tr>
            </thead>
            <tbody>
              <tr :if={@overview.tournaments == []}>
                <td colspan="12" class="vibe-empty">No tournaments yet. Create the first one.</td>
              </tr>
              <tr :for={t <- @overview.tournaments}>
                <td class="mono">{t.id}</td>
                <td>
                  <a href={"/vibe/tournaments/#{t.id}"} target="_blank" class="vibe-title">{t.title}</a>
                  <small>{t.task} · every {t.interval_minutes} min</small>
                </td>
                <td><span class={"vibe-state vibe-state-#{t.status}"}>{t.status}</span></td>
                <td class="mono">
                  {format_time(t.opens_at)} → {format_time(t.closes_at)}
                  <small :if={t.last_round_at}>last round {format_time(t.last_round_at)}</small>
                </td>
                <td class="num">{t.players}</td>
                <td class="num">{t.submissions}</td>
                <td class="num">{t.rounds}</td>
                <td class="num">{t.ranked}</td>
                <td class="num">{t.sandbox}</td>
                <td class="num">{t.queue}</td>
                <td class={["num", t.errors > 0 && "vibe-alert"]}>{t.errors}</td>
                <td class="vibe-buttons">
                  <.link navigate={"/admin/vibe/tournaments/#{t.id}/edit"} class="vibe-btn">Edit</.link>
                  <.action
                    :if={t.status == "pending"}
                    id={t.id}
                    action="start"
                    label="Open now"
                    confirm="Open the tournament now?"
                  />
                  <.action
                    :if={t.status == "active"}
                    id={t.id}
                    action="run_round"
                    label="Run round"
                    confirm="Queue a round now?"
                  />
                  <.action
                    :if={t.status == "active"}
                    id={t.id}
                    action="finish"
                    label="Finish"
                    confirm="Close submissions and play the final?"
                  />
                  <.action
                    :if={t.status in ["pending", "active"]}
                    id={t.id}
                    action="cancel"
                    label="Cancel"
                    confirm="Cancel the tournament? Queued matches are dropped."
                    danger
                  />
                  <.action
                    id={t.id}
                    action="restart"
                    label="Restart"
                    confirm={"Restart \"#{t.title}\"? Every participant, bot version and match is deleted."}
                    danger
                  />
                  <.action
                    id={t.id}
                    action="delete"
                    label="Delete"
                    confirm={"Delete \"#{t.title}\" with all its data? This cannot be undone."}
                    danger
                  />
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </section>

      <div :if={@overview.tasks == []} class="vibe-flash">
        No tasks yet. Start with <.link navigate="/admin/vibe/tasks/new">a task</.link>
        (its slug is the runner's game name; "Load from runner" fills the rest), then a tournament.
      </div>

      <div class="vibe-grid">
        <section class="admin-card">
          <div class="admin-card-header">
            <h2>Tasks</h2>
            <.link navigate="/admin/vibe/tasks/new" class="admin-action-secondary">New task</.link>
          </div>
          <div class="vibe-table-wrap">
            <table class="vibe-table">
              <thead>
                <tr>
                  <th>#</th>
                  <th>Task</th>
                  <th>Engine · bots</th>
                  <th class="num">Tournaments</th>
                  <th>Spec</th>
                  <th>Actions</th>
                </tr>
              </thead>
              <tbody>
                <tr :for={row <- @overview.tasks}>
                  <td class="mono">{row.id}</td>
                  <td>
                    {Codebattle.Vibe.Task.title(row.task)} <small class="mono">{row.task.slug}</small>
                  </td>
                  <td class="mono">
                    {row.task.engine_version}
                    <small>{Enum.join(row.task.builtins, ", ")}</small>
                  </td>
                  <td class="num">{row.tournaments}</td>
                  <td>
                    {if row.custom_spec, do: "custom", else: "generic"}
                    <small :if={row.overrides}>custom limits</small>
                  </td>
                  <td class="vibe-buttons">
                    <.link navigate={"/admin/vibe/tasks/#{row.id}/edit"} class="vibe-btn">Edit</.link>
                    <button
                      :if={row.tournaments == 0}
                      type="button"
                      class="vibe-btn vibe-btn-danger"
                      phx-click="delete_task"
                      phx-value-id={row.id}
                      data-confirm={"Delete task \"#{row.task.slug}\"?"}
                    >
                      Delete
                    </button>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </section>

        <section class="admin-card">
          <div class="admin-card-header">
            <h2>Recent runner errors</h2>
          </div>
          <div class="vibe-table-wrap">
            <table class="vibe-table">
              <tbody>
                <tr :if={@overview.failures == []}>
                  <td class="vibe-empty">No runner errors.</td>
                </tr>
                <tr :for={f <- @overview.failures}>
                  <td class="mono">
                    <a href={"/vibe/matches/#{f.id}"} target="_blank">#{f.id}</a>
                    <small>{f.mode} · T{f.tournament_id}</small>
                  </td>
                  <td>
                    {get_in(f.result || %{}, ["error", "code"]) || "infra_error"}
                    <small>{get_in(f.result || %{}, ["error", "message"])}</small>
                  </td>
                  <td class="mono">{format_time(f.at)}</td>
                </tr>
              </tbody>
            </table>
          </div>
        </section>
      </div>
    </div>
    """
  end

  attr :label, :string, required: true
  attr :value, :integer, required: true
  attr :alert, :boolean, default: false

  defp stat(assigns) do
    ~H"""
    <div class={["admin-card admin-total", @alert && "vibe-alert"]}>
      <span class="admin-total-label">{@label}</span>
      <span class="admin-total-value">{@value}</span>
    </div>
    """
  end

  attr :id, :integer, required: true
  attr :action, :string, required: true
  attr :label, :string, required: true
  attr :confirm, :string, required: true
  attr :danger, :boolean, default: false

  defp action(assigns) do
    ~H"""
    <button
      type="button"
      class={["vibe-btn", @danger && "vibe-btn-danger"]}
      phx-click="tournament"
      phx-value-action={@action}
      phx-value-id={@id}
      data-confirm={@confirm}
    >
      {@label}
    </button>
    """
  end

  attr :flash, :map, required: true

  def flashes(assigns) do
    ~H"""
    <div :if={msg = Phoenix.Flash.get(@flash, :info)} class="vibe-flash" role="status">{msg}</div>
    <div
      :if={msg = Phoenix.Flash.get(@flash, :error)}
      class="vibe-flash vibe-flash-error"
      role="alert"
    >
      {msg}
    </div>
    """
  end

  def format_time(nil), do: "—"
  def format_time(datetime), do: Calendar.strftime(datetime, "%Y-%m-%d %H:%M")
end
