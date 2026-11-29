defmodule CodebattleWeb.VibeChannel do
  @moduledoc false
  use CodebattleWeb, :channel

  alias Codebattle.Vibe.Context

  @impl true
  def join("vibe:tournament:" <> id, _params, socket) do
    with {:ok, id} <- CodebattleWeb.PublicApi.V1.Helpers.parse_id(id),
         %{} <- Context.get(id) do
      Phoenix.PubSub.subscribe(Codebattle.PubSub, "vibe:tournament:#{id}")
      {:ok, %{matches: Context.recent_matches(id)}, socket}
    else
      _ -> {:error, %{reason: "not_found"}}
    end
  end

  @impl true
  def handle_info({:vibe_match_finished, %{mode: "ranked", status: "completed", id: id} = match}, socket) do
    push(socket, "match_finished", %{id: id, schedule_key: match.schedule_key})
    {:noreply, socket}
  end

  def handle_info({:vibe_match_finished, _match}, socket), do: {:noreply, socket}
end
