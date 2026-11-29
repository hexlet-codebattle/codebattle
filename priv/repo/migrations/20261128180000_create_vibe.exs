defmodule Codebattle.Repo.Migrations.CreateVibe do
  @moduledoc false
  use Ecto.Migration

  def up do
    # A task is one game the runner implements (slug = its game name) with the bot spec and limits.
    create table(:vibe_tasks) do
      add :slug, :string, null: false
      add :title, :string, null: false
      add :engine_version, :string, null: false
      # Reference bots that fill empty seats, in seat order.
      add :builtins, {:array, :string}, null: false, default: []
      # Markdown per locale: the tournament description and rules by default, and the bot spec.
      add :description, :map
      add :rules, :map
      add :spec, :map
      # Runner limit overrides per mode: %{"sandbox" => %{...}, "ranked" => %{...}}
      add :settings, :map, null: false, default: %{}
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:vibe_tasks, [:slug])

    create table(:vibe_tournaments) do
      add :task_id, references(:vibe_tasks), null: false
      add :title, :string, null: false
      add :opens_at, :utc_datetime_usec, null: false
      add :closes_at, :utc_datetime_usec, null: false
      add :next_wave_at, :utc_datetime_usec
      add :interval_minutes, :integer, null: false, default: 15
      add :sandbox_limit, :integer, null: false, default: 100
      add :wave, :integer, null: false, default: 0
      add :waves_limit, :integer, null: false, default: 24
      # Markdown per locale; nil falls back to the task's text.
      add :description, :map
      add :rules, :map
      # pending -> active -> finished, or canceled from pending/active.
      add :state, :string, null: false, default: "pending"
      add :last_round_at, :utc_datetime_usec
      # Hash of the entered versions at the last round: the hourly job runs a round only when it changes.
      add :round_fingerprint, :string
    end

    create table(:vibe_submissions) do
      add :tournament_id, references(:vibe_tournaments), null: false
      add :user_id, references(:users), null: false
      add :version, :integer, null: false
      add :language, :string, null: false, default: "python"
      add :source_code, :text, null: false
      add :request_key, :string, null: false
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create unique_index(:vibe_submissions, [:tournament_id, :user_id, :version])
    create unique_index(:vibe_submissions, [:tournament_id, :user_id, :request_key])

    create table(:vibe_entries) do
      add :tournament_id, references(:vibe_tournaments), null: false
      add :user_id, references(:users), null: false
      add :submission_id, references(:vibe_submissions), null: false
    end

    create unique_index(:vibe_entries, [:tournament_id, :user_id])

    create table(:vibe_matches) do
      add :tournament_id, references(:vibe_tournaments), null: false
      add :owner_id, references(:users)
      add :submission_ids, {:array, :bigint}, null: false
      add :user_ids, {:array, :bigint}, null: false
      add :mode, :string, null: false
      add :status, :string, null: false, default: "queued"
      add :spec, :map, null: false
      add :result, :map
      add :recording, :binary
      add :accepted_hash, :string
      add :started_at, :utc_datetime_usec
      add :schedule_key, :string
      add :automatic, :boolean, null: false, default: false
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:vibe_matches, [:tournament_id, :schedule_key])
    create index(:vibe_matches, [:tournament_id, :mode, :started_at])
    create index(:vibe_matches, [:owner_id, :automatic])
  end

  def down do
    drop table(:vibe_matches)
    drop table(:vibe_entries)
    drop table(:vibe_submissions)
    drop table(:vibe_tournaments)
    drop table(:vibe_tasks)
  end
end
