defmodule CodebattleWeb.Api.V1.VibeTournamentController do
  @moduledoc """
  Vibe tournament actions from the tournament pages (session + CSRF): admins create, edit and start
  rounds; players pick which of their versions plays.
  """
  use CodebattleWeb, :controller

  alias Codebattle.Vibe.Context
  alias CodebattleWeb.PublicApi.V1.Helpers

  plug(CodebattleWeb.Plugs.ApiRequireAuth)
  plug(:require_admin when action in [:create, :update, :run_round, :lifecycle])

  def create(conn, params) do
    case Context.admin_create(params) do
      {:ok, tournament} -> conn |> put_status(:created) |> json(%{tournament: Context.summary(tournament)})
      {:error, %Ecto.Changeset{} = changeset} -> invalid(conn, changeset)
      {:error, _reason} -> conn |> put_status(:unprocessable_entity) |> json(%{errors: %{base: ["invalid tournament"]}})
    end
  end

  def update(conn, %{"id" => id} = params) do
    with {:ok, id} <- Helpers.parse_id(id),
         %{} = tournament <- Context.get(id),
         attrs = Map.take(params, ~w(title description rules opens_at closes_at interval_minutes)),
         {:ok, tournament} <- Context.update_tournament(tournament, attrs),
         {:ok, _task} <- maybe_update_task(tournament, params["task"]) do
      json(conn, %{tournament: Context.summary(tournament)})
    else
      {:error, %Ecto.Changeset{} = changeset} -> invalid(conn, changeset)
      _ -> conn |> put_status(:not_found) |> json(%{errors: %{base: ["tournament not found"]}})
    end
  end

  def run_round(conn, %{"id" => id}) do
    with {:ok, id} <- Helpers.parse_id(id),
         {:ok, round} <- Context.run_round(id) do
      conn |> put_status(:created) |> json(round)
    else
      {:error, reason} when reason in [:not_live, :round_running, :no_entries] ->
        conn |> put_status(:conflict) |> json(%{errors: %{base: [round_error(reason)]}})

      _ ->
        conn |> put_status(:not_found) |> json(%{errors: %{base: ["tournament not found"]}})
    end
  end

  @actions %{
    "start" => &Context.start_tournament/1,
    "finish" => &Context.finish_tournament/1,
    "cancel" => &Context.cancel_tournament/1,
    "restart" => &Context.restart_tournament/1
  }

  @doc "Admin lifecycle actions: start, finish, cancel, restart."
  def lifecycle(conn, %{"id" => id, "action" => action}) do
    with {:ok, id} <- Helpers.parse_id(id),
         {:ok, fun} <- Map.fetch(@actions, action),
         {:ok, _result} <- fun.(id) do
      tournament = Context.get(id)
      json(conn, %{state: Context.status(tournament), tournament: Context.summary(tournament)})
    else
      {:error, :invalid_transition} ->
        conn |> put_status(:conflict) |> json(%{errors: %{base: ["not possible in the current state"]}})

      _ ->
        conn |> put_status(:not_found) |> json(%{errors: %{base: ["tournament not found"]}})
    end
  end

  @doc "The signed-in player makes one of their checked versions the one that plays."
  def enter(conn, %{"id" => id, "submission_id" => submission_id}) do
    user = conn.assigns.current_user

    with {:ok, id} <- Helpers.parse_id(id),
         {:ok, submission_id} <- Helpers.parse_id(submission_id),
         {:ok, entry} <- Context.enter(id, user.id, submission_id) do
      json(conn, %{submission_id: entry.submission_id})
    else
      {:error, :validation_required} ->
        conn |> put_status(:conflict) |> json(%{errors: %{base: ["this version has not passed its check"]}})

      {:error, :closed} ->
        conn |> put_status(:conflict) |> json(%{errors: %{base: ["the tournament is not open"]}})

      _ ->
        conn |> put_status(:not_found) |> json(%{errors: %{base: ["version not found"]}})
    end
  end

  @doc "The signed-in player re-runs a version's check (or a practice match when the check is fine)."
  def practice(conn, %{"id" => id, "submission_id" => submission_id}) do
    with {:ok, id} <- Helpers.parse_id(id),
         {:ok, submission_id} <- Helpers.parse_id(submission_id),
         {:ok, match} <- Context.practice(id, conn.assigns.current_user.id, submission_id) do
      conn |> put_status(:accepted) |> json(%{match_id: match.id, status: match.status})
    else
      {:error, :closed} -> conn |> put_status(:conflict) |> json(%{errors: %{base: ["the tournament is not open"]}})
      _ -> conn |> put_status(:not_found) |> json(%{errors: %{base: ["version not found"]}})
    end
  end

  defp round_error(:not_live), do: "the tournament is not running"
  defp round_error(:round_running), do: "a round is still being played"
  defp round_error(:no_entries), do: "nobody has entered a bot yet"

  defp maybe_update_task(_tournament, nil), do: {:ok, nil}
  defp maybe_update_task(tournament, text), do: Context.update_task_description(tournament, text)

  defp invalid(conn, changeset) do
    errors = Ecto.Changeset.traverse_errors(changeset, fn {message, _opts} -> message end)
    conn |> put_status(:unprocessable_entity) |> json(%{errors: errors})
  end

  defp require_admin(conn, _opts) do
    if Codebattle.User.admin?(conn.assigns.current_user) do
      conn
    else
      conn |> put_status(:forbidden) |> json(%{errors: %{base: ["administrator access required"]}}) |> halt()
    end
  end
end
