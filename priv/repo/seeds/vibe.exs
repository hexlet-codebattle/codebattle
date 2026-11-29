# VibeBattle tasks (one per runner game), for local development and tests. Production creates them
# in /admin/vibe. Idempotent: tasks are upserted by slug.
#
#   mix run priv/repo/seeds/vibe.exs
Code.require_file("vibe_texts.exs", __DIR__)

defmodule Codebattle.Seeds.Vibe do
  @moduledoc false
  alias Codebattle.Repo
  alias Codebattle.Seeds.VibeTexts
  alias Codebattle.Vibe.Task

  @tasks [
    %{
      slug: "snakes",
      title: "Snake Arena",
      engine_version: "snakes-v1",
      builtins: ~w(apple-chaser-v1 space-keeper-v1 hunter-v1)
    },
    %{
      slug: "depot_dash",
      title: "Depot Dash",
      engine_version: "depot-dash-v1",
      builtins: ~w(collector-v1 banker-v1 bonus-hunter-v1)
    }
  ]

  @locales ~w(en ru es zh)

  def run do
    Enum.each(@tasks, fn attrs ->
      texts = fn fun -> Map.new(@locales, &{&1, fun.(attrs.slug, &1)}) end

      texts = %{
        description: texts.(&VibeTexts.description/2),
        rules: texts.(&VibeTexts.rules/2),
        spec: texts.(&VibeTexts.task/2)
      }

      Repo.insert!(struct(Task, Map.merge(attrs, texts)),
        on_conflict: {:replace, [:title, :engine_version, :builtins, :description, :rules, :spec, :updated_at]},
        conflict_target: :slug
      )
    end)
  end
end

Codebattle.Seeds.Vibe.run()
