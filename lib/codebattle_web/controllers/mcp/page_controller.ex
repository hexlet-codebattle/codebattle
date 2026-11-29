defmodule CodebattleWeb.Mcp.PageController do
  use CodebattleWeb, :controller

  alias Codebattle.Mcp.Oauth
  alias Codebattle.Mcp.Tools
  alias CodebattleWeb.Frontend

  def show(conn, _params) do
    conn
    |> put_meta_tags(%{
      title: "Codebattle MCP · Play from your AI assistant",
      description: "Find coding challenges, start games and organize tournaments from your AI assistant.",
      url: Oauth.resource()
    })
    |> Frontend.put_layout()
    |> render_inertia("Mcp", %{
      "server_url" => Oauth.resource(),
      "tool_count" => length(Tools.all()),
      "available_scopes" => available_scopes(conn.assigns.current_user)
    })
  end

  defp available_scopes(%{is_guest: false} = user),
    do: Enum.filter(Oauth.api_scopes(), &Codebattle.UserApiToken.can_use_scope?(user, &1))

  defp available_scopes(_user), do: []
end
