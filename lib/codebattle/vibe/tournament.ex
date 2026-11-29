defmodule Codebattle.Vibe.Tournament do
  @moduledoc false
  use Ecto.Schema

  alias Codebattle.Vibe.Task

  schema "vibe_tournaments" do
    belongs_to :task, Task
    field :title, :string
    field :opens_at, :utc_datetime_usec
    field :closes_at, :utc_datetime_usec
    field :next_wave_at, :utc_datetime_usec
    field :interval_minutes, :integer, default: 15
    field :sandbox_limit, :integer, default: 100
    field :wave, :integer, default: 0
    field :waves_limit, :integer, default: 24
    # Markdown per locale: %{"en" => ..., "ru" => ..., "es" => ..., "zh" => ...}
    field :description, :map
    field :rules, :map
    # pending -> active -> finished, or canceled; see Codebattle.Vibe.Context for the transitions.
    field :state, :string, default: "pending"
    field :last_round_at, :utc_datetime_usec
    field :round_fingerprint, :string
  end

  @text_limit 20_000

  @doc "What administrators may change on the tournament page."
  def admin_changeset(tournament, attrs) do
    tournament
    |> Ecto.Changeset.cast(attrs, [:title, :description, :rules, :opens_at, :closes_at, :interval_minutes, :sandbox_limit])
    |> Ecto.Changeset.validate_required([:title, :opens_at, :closes_at, :interval_minutes])
    |> Ecto.Changeset.validate_length(:title, min: 1, max: 100)
    |> validate_texts(:description)
    |> validate_texts(:rules)
    |> Ecto.Changeset.validate_number(:interval_minutes, greater_than_or_equal_to: 1, less_than_or_equal_to: 1440)
    |> Ecto.Changeset.validate_number(:sandbox_limit, greater_than_or_equal_to: 1, less_than_or_equal_to: 10_000)
    |> validate_window()
  end

  @doc "Markdown per supported locale, each a string within `limit` bytes."
  def valid_texts?(texts, limit \\ @text_limit)

  def valid_texts?(texts, limit) when is_map(texts) do
    Enum.all?(texts, fn {locale, text} ->
      locale in Codebattle.Vibe.Texts.locales() and is_binary(text) and byte_size(text) <= limit
    end)
  end

  def valid_texts?(_texts, _limit), do: false

  defp validate_texts(changeset, field) do
    case Ecto.Changeset.get_change(changeset, field) do
      nil -> changeset
      texts -> if valid_texts?(texts), do: changeset, else: Ecto.Changeset.add_error(changeset, field, "is invalid")
    end
  end

  defp validate_window(changeset) do
    opens_at = Ecto.Changeset.get_field(changeset, :opens_at)
    closes_at = Ecto.Changeset.get_field(changeset, :closes_at)

    if opens_at && closes_at && not DateTime.before?(opens_at, closes_at) do
      Ecto.Changeset.add_error(changeset, :closes_at, "must be after the opening time")
    else
      changeset
    end
  end
end
