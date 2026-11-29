defmodule Codebattle.Vibe.Entry do
  @moduledoc false
  use Ecto.Schema

  alias Codebattle.User
  alias Codebattle.Vibe.Submission
  alias Codebattle.Vibe.Tournament

  schema "vibe_entries" do
    belongs_to :tournament, Tournament
    belongs_to :user, User
    belongs_to :submission, Submission
  end
end
