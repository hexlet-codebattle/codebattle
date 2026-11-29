defmodule CodebattleWeb.PublicApi.V1.VibeController do
  use CodebattleWeb, :controller

  import CodebattleWeb.PublicApi.V1.Helpers

  alias Codebattle.Vibe.Client
  alias Codebattle.Vibe.Context
  alias CodebattleWeb.PublicApi.V1.ErrorJSON

  plug(:require_scope, "read" when action in [:index, :show, :match, :standings])
  plug(:require_scope, "vibe:write" when action in [:submit, :practice, :enter])
  plug(:require_scope, "tournaments:write" when action == :create)

  def index(conn, _params), do: json(conn, %{tournaments: Enum.map(Context.list(), &Context.summary/1)})

  def show(conn, %{"id" => id}) do
    with {:ok, id} <- parse_id(id),
         %{} = tournament <- Context.get(id) do
      json(conn, Context.describe(tournament, user(conn)))
    else
      _ -> failure(conn, :not_found)
    end
  end

  def submit(conn, %{"id" => id} = params) do
    with {:ok, id} <- parse_id(id),
         {:ok, result} <- Context.submit(id, user(conn), params["source_code"], params["idempotency_key"]) do
      audit(conn, "submit_vibe_bot", "vibe_submission", result.submission_id)
      conn |> put_status(202) |> json(result)
    else
      {:error, reason} -> failure(conn, reason)
      _ -> failure(conn, :invalid)
    end
  end

  def practice(conn, %{"id" => id} = params) do
    with {:ok, id} <- parse_id(id),
         {:ok, submission_id} <- parse_id(params["submission_id"]),
         {:ok, match} <- Context.practice(id, user(conn), submission_id) do
      audit(conn, "run_vibe_practice", "vibe_match", match.id)
      conn |> put_status(202) |> json(%{match_id: match.id, status: match.status})
    else
      {:error, reason} -> failure(conn, reason)
      _ -> failure(conn, :invalid)
    end
  end

  def enter(conn, %{"id" => id} = params) do
    with {:ok, id} <- parse_id(id),
         {:ok, submission_id} <- parse_id(params["submission_id"]),
         {:ok, result} <- Context.enter(id, user(conn), submission_id) do
      audit(conn, "enter_vibe_tournament", "vibe_tournament", id)
      json(conn, result)
    else
      {:error, reason} -> failure(conn, reason)
      _ -> failure(conn, :invalid)
    end
  end

  def match(conn, %{"id" => id} = params) do
    with {:ok, id} <- parse_id(id),
         match when not is_nil(match) <- Context.visible_match(id, user(conn)),
         {:ok, frames} <- frames(match.recording, params["from_turn"], params["limit"]) do
      replay_url = if match.recording, do: CodebattleWeb.Endpoint.url() <> "/vibe/matches/#{id}"
      json(no_store(conn), Map.merge(Context.match_status(match), %{replay_url: replay_url, timeline: frames}))
    else
      {:error, reason} -> failure(conn, reason)
      _ -> failure(conn, :not_found)
    end
  end

  def standings(conn, %{"id" => id}) do
    with {:ok, id} <- parse_id(id),
         %{} <- Context.get(id) do
      json(conn, %{standings: Context.standings(id), final_standings: Context.standings(id, :final)})
    else
      _ -> failure(conn, :not_found)
    end
  end

  def create(conn, params) do
    if Codebattle.User.admin?(conn.assigns.current_user) do
      with {:ok, starts, _} <- date(params["opens_at"]),
           {:ok, ends, _} <- date(params["closes_at"]),
           {:ok, tournament} <-
             Context.create_tournament(
               params["title"],
               starts,
               ends,
               params["interval_minutes"] || 15,
               params["game"],
               params["task_id"]
             ) do
        audit(conn, "create_vibe_tournament", "vibe_tournament", tournament.id)
        conn |> put_status(201) |> json(Context.summary(tournament))
      else
        _ -> failure(conn, :invalid)
      end
    else
      ErrorJSON.send_error(conn, 403, "forbidden", "Administrator access required")
    end
  end

  defp frames(_recording, nil, nil), do: {:ok, nil}
  defp frames(nil, _from, _limit), do: {:ok, nil}

  defp frames(recording, from, limit) do
    with {from, ""} when from in 0..60 <- Integer.parse(to_string(from || 0)),
         {limit, ""} when limit in 1..32 <- Integer.parse(to_string(limit || 8)) do
      case Client.decode(recording, from, limit) do
        {:ok, timeline} -> {:ok, timeline}
        _ -> {:error, :timeline_unavailable}
      end
    else
      _ -> {:error, :invalid}
    end
  end

  defp date(value) when is_binary(value), do: DateTime.from_iso8601(value)
  defp date(_value), do: :error

  defp user(conn), do: conn.assigns.current_user.id

  defp failure(conn, :not_found), do: ErrorJSON.send_error(conn, 404, "not_found", "Not found")
  defp failure(conn, :closed), do: ErrorJSON.send_error(conn, 409, "tournament_closed", "The tournament is closed")

  defp failure(conn, :conflict),
    do: ErrorJSON.send_error(conn, 409, "idempotency_conflict", "This key belongs to a different submission")

  defp failure(conn, :validation_required),
    do: ErrorJSON.send_error(conn, 409, "validation_required", "The submission must pass sandbox validation")

  defp failure(conn, :timeline_unavailable),
    do: ErrorJSON.send_error(conn, 503, "timeline_unavailable", "Timeline temporarily unavailable")

  defp failure(conn, _reason),
    do: ErrorJSON.send_error(conn, 422, "invalid_parameters", "Check the Vibe parameters or source limits")
end
