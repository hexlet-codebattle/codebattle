defmodule CodebattleWeb.Plugs.McpLink do
  @moduledoc """
  Personal MCP link: `/mcp/k/<personal API token>`. Clients that cannot send headers or do
  OAuth (ChatGPT's "No authentication" connectors) just paste this URL. Runs before
  `Plug.Telemetry` so the secret never reaches request logs; the token moves to
  `conn.private` and the request continues as a plain `/mcp` request.
  """
  import Plug.Conn

  def init(opts), do: opts

  def call(%{path_info: ["mcp", "k", token]} = conn, _opts) do
    put_private(%{conn | path_info: ["mcp"], request_path: "/mcp/k/[FILTERED]"}, :mcp_link_token, token)
  end

  def call(conn, _opts), do: conn
end
