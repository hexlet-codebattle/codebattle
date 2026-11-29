defmodule Codebattle.Vibe.Match do
  @moduledoc false
  use Ecto.Schema

  alias Codebattle.User
  alias Codebattle.Vibe.Tournament

  schema "vibe_matches" do
    belongs_to :tournament, Tournament
    belongs_to :owner, User
    field :submission_ids, {:array, :integer}
    field :user_ids, {:array, :integer}
    field :mode, :string
    field :status, :string, default: "queued"
    field :spec, :map
    field :result, :map
    field :recording, :binary
    field :started_at, :utc_datetime_usec
    field :schedule_key, :string
    field :automatic, :boolean, default: false
    timestamps(type: :utc_datetime_usec)
  end
end
