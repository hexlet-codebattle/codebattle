defmodule Codebattle.Repo.Migrations.AddUseAiToGamesAndTournaments do
  @moduledoc false
  use Ecto.Migration

  def change do
    alter table(:games) do
      add(:use_ai, :boolean, null: false, default: true)
    end

    alter table(:tournaments) do
      add(:use_ai, :boolean, null: false, default: true)
    end
  end
end
