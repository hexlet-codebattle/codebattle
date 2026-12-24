defmodule Codebattle.Repo.Migrations.CreateAIConnections do
  @moduledoc false
  use Ecto.Migration

  def change do
    drop_if_exists table(:user_ai_settings)

    create table(:ai_connections) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :provider, :string, null: false, default: "openai"
      add :model, :string, null: false, default: "gpt-4o-mini"
      add :api_url, :string
      add :encrypted_api_key, :binary
      add :state, :string, null: false, default: "active"
      add :archived_at, :utc_datetime

      timestamps()
    end

    create index(:ai_connections, [:user_id])
    create unique_index(:ai_connections, [:user_id], where: "state = 'active'", name: :ai_connections_user_id_active_index)
  end
end
