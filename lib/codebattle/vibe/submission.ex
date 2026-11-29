defmodule Codebattle.Vibe.Submission do
  @moduledoc false
  use Ecto.Schema

  alias Codebattle.User
  alias Codebattle.Vibe.Tournament

  schema "vibe_submissions" do
    belongs_to :tournament, Tournament
    belongs_to :user, User
    field :version, :integer
    field :language, :string, default: "python"
    field :source_code, :string
    field :request_key, :string
    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
