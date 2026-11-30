defmodule Codebattle.Repo.Migrations.CreateVibeRounds do
  @moduledoc false
  use Ecto.Migration

  def change do
    create table(:vibe_rounds) do
      add :tournament_id, references(:vibe_tournaments, on_delete: :delete_all), null: false
      add :number, :integer, null: false
      add :stage, :integer, null: false
      add :status, :string, null: false
      add :groups, {:array, :map}, null: false
      add :placements, {:array, :map}, null: false
    end

    create unique_index(:vibe_rounds, [:tournament_id, :number])
  end
end
