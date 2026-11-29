defmodule CodebattleWeb.Plugs.McpAuth do
  @moduledoc """
  Authenticates every MCP HTTP request. Accepted credentials: an OAuth access token,
  a personal API token as `Authorization: Bearer cbp_...`, or a personal link
  (`/mcp/k/cbp_...`, see `CodebattleWeb.Plugs.McpLink`). Cookies are not accepted.
  """
  import Plug.Conn

  alias Codebattle.Mcp.Oauth
  alias Codebattle.Mcp.Tools
  alias Codebattle.UserApiToken

  def init(opts), do: opts

  def call(conn, _opts) do
    conn = put_resp_header(conn, "cache-control", "no-store")

    with false <- FunWithFlags.enabled?(:public_api_disabled),
         {:ok, raw} <- credential(conn),
         {:ok, auth} <- authenticate(raw) do
      conn
      |> assign(:current_user, auth.user)
      |> assign(:oauth_connection, auth[:connection])
      |> assign(:api_token, auth[:api_token])
      |> assign(:oauth_scopes, auth.scopes)
    else
      true -> reject(conn, 503, "temporarily_unavailable")
      # A broken personal link must not send "No authentication" clients into OAuth discovery.
      _ when is_map_key(conn.private, :mcp_link_token) -> respond(conn, 401, "invalid_token")
      _ -> reject(conn, 401, "invalid_token")
    end
  end

  defp credential(conn) do
    case {get_req_header(conn, "authorization"), conn.private[:mcp_link_token]} do
      {["Bearer " <> raw], _} -> {:ok, raw}
      {[], "cbp_" <> _ = raw} -> {:ok, raw}
      _ -> :error
    end
  end

  # Personal API tokens are the simple path for native clients (Codex, Claude Code,
  # Cursor): a static `Authorization: Bearer cbp_...` header, no OAuth dance.
  defp authenticate("cbp_" <> _ = raw) do
    case UserApiToken.get_active_by_token(raw) do
      nil -> {:error, :invalid_token}
      token -> {:ok, %{user: token.user, api_token: token, scopes: token.scopes}}
    end
  end

  defp authenticate(raw), do: Oauth.authenticate(raw)

  @doc "Stable id of the credential, used to bind MCP sessions to it."
  def principal(%{assigns: %{api_token: %{id: id}}}), do: "pat:" <> id
  def principal(%{assigns: %{oauth_connection: %{id: id}}}), do: "oauth:" <> id

  def require_scope(conn, scope) do
    if scope in conn.assigns.oauth_scopes do
      conn
    else
      conn
      |> put_resp_header("www-authenticate", challenge("insufficient_scope", scope))
      |> reject(403, "insufficient_scope")
    end
  end

  def authorize_tool(%{body_params: %{"method" => "tools/call", "params" => %{"name" => name}}} = conn) do
    case Tools.find(name) do
      nil -> conn
      tool -> authorize_operation(conn, tool)
    end
  end

  def authorize_tool(conn), do: conn

  defp authorize_operation(conn, tool) do
    conn = require_scope(conn, tool.scope)

    cond do
      conn.halted ->
        conn

      tool[:admin_only?] && not Codebattle.User.admin?(conn.assigns.current_user) ->
        reject(conn, 403, "admin_required")

      tool.method != "GET" and FunWithFlags.enabled?(:public_api_writes_disabled) ->
        reject(conn, 503, "temporarily_unavailable")

      true ->
        conn
    end
  end

  defp reject(conn, 401, error) do
    conn
    |> put_resp_header("www-authenticate", challenge(error, Enum.join(Oauth.api_scopes(), " ")))
    |> respond(401, error)
  end

  defp reject(conn, status, error), do: respond(conn, status, error)

  defp respond(conn, status, error) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(%{error: error}))
    |> halt()
  end

  defp challenge(error, scope) do
    ~s(Bearer error="#{error}", resource_metadata="#{Oauth.issuer()}/.well-known/oauth-protected-resource/mcp", scope="#{scope}")
  end
end
