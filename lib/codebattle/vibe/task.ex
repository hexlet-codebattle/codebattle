defmodule Codebattle.Vibe.Task do
  @moduledoc false
  use Ecto.Schema

  schema "vibe_tasks" do
    # The runner's game name (`GET /internal/v1/games`); fixed once a tournament plays the task.
    field :slug, :string
    field :title, :string
    field :engine_version, :string
    # Reference bots that fill empty seats (sandbox runs, small groups), in seat order.
    field :builtins, {:array, :string}, default: []
    # Markdown per locale. Description and rules are the defaults of tournaments playing the task;
    # the spec tells bot authors (and agents over MCP) how to write a bot, {{limits}} is the table.
    field :description, :map
    field :rules, :map
    field :spec, :map
    field :settings, :map, default: %{}
    timestamps(type: :utc_datetime_usec)
  end

  @modes ~w(sandbox ranked)
  @fields [:slug, :title, :engine_version, :builtins, :description, :rules, :spec, :settings]

  @doc "What administrators set: the runner game, its texts and per-mode limit overrides."
  def changeset(task, attrs) do
    task
    |> Ecto.Changeset.cast(attrs, @fields)
    |> Ecto.Changeset.update_change(:builtins, fn bots -> bots |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == "")) end)
    |> Ecto.Changeset.validate_required([:slug, :title, :engine_version])
    |> Ecto.Changeset.validate_format(:slug, ~r/\A[a-z][a-z0-9_]{1,39}\z/,
      message: "use lowercase letters, digits and underscores, as the runner names the game"
    )
    |> Ecto.Changeset.validate_length(:title, max: 100)
    |> Ecto.Changeset.validate_length(:engine_version, max: 64)
    |> Ecto.Changeset.validate_length(:builtins, min: 1, max: 3, message: "need 1 to 3 built-in bots")
    |> validate_texts(:description, 20_000)
    |> validate_texts(:rules, 20_000)
    |> validate_texts(:spec, 50_000)
    |> validate_settings()
    |> Ecto.Changeset.unique_constraint(:slug, message: "already has a task")
  end

  def default_limits, do: limits(%__MODULE__{settings: %{}}, "sandbox")

  defp validate_texts(changeset, field, limit) do
    case Ecto.Changeset.get_change(changeset, field) do
      nil ->
        changeset

      texts ->
        if Codebattle.Vibe.Tournament.valid_texts?(texts, limit),
          do: changeset,
          else: Ecto.Changeset.add_error(changeset, field, "is invalid")
    end
  end

  # %{"sandbox" => %{"cpu_budget_ms" => 3000}, "ranked" => %{...}}: known keys, positive integers.
  defp validate_settings(changeset) do
    if valid_settings?(Ecto.Changeset.get_field(changeset, :settings)),
      do: changeset,
      else:
        Ecto.Changeset.add_error(changeset, :settings, "must map sandbox/ranked to known limits with positive integers")
  end

  defp valid_settings?(settings) when is_map(settings) do
    Enum.all?(settings, fn {mode, overrides} -> mode in @modes and valid_overrides?(overrides) end)
  end

  defp valid_settings?(_settings), do: false

  defp valid_overrides?(overrides) when is_map(overrides) do
    known = Map.keys(default_limits())
    Enum.all?(overrides, fn {key, value} -> key in known and is_integer(value) and value > 0 end)
  end

  defp valid_overrides?(_overrides), do: false

  def title(%__MODULE__{title: title, slug: slug}), do: if(title in [nil, ""], do: slug, else: title)

  # The sandbox check is a full 60-turn game too, so both modes share one budget.
  def limits(task, mode) do
    defaults = %{
      "max_source_lines" => 1_024,
      "max_source_bytes" => 65_536,
      "guest_memory_bytes" => 268_435_456,
      "cpu_vcpus" => 1,
      "cpu_budget_ms" => 3_000,
      "startup_wall_ms" => 2_000,
      "turn_wall_ms" => 150,
      "match_wall_ms" => 20_000,
      "scratch_bytes" => 8_388_608,
      "observation_bytes" => 16_384,
      "action_bytes" => 1_024,
      "diagnostics_bytes" => 16_384
    }

    Map.merge(defaults, Map.get(task.settings || %{}, mode, %{}))
  end
end
