defmodule Codebattle.Repo.Migrations.AddKindToUserApiTokens do
  @moduledoc false
  use Ecto.Migration

  def change do
    alter table(:user_api_tokens) do
      # "api" — fixed expiry; "mcp_link" — personal MCP link, expiry slides forward on use
      add(:kind, :string, null: false, default: "api")
    end
  end
end
