defmodule Codebattle.Repo.Migrations.FillTaskDescriptionTranslations do
  @moduledoc false
  use Ecto.Migration

  def up do
    :codebattle
    |> Application.app_dir("priv/repo/data/task_description_translations.json")
    |> File.read!()
    |> Jason.decode!()
    |> Enum.each(fn {name, %{"es" => es, "zh" => zh}} ->
      repo().query!(
        """
        UPDATE tasks
        SET description_es = CASE WHEN coalesce(btrim(description_es), '') = '' THEN $2 ELSE description_es END,
            description_zh = CASE WHEN coalesce(btrim(description_zh), '') = '' THEN $3 ELSE description_zh END
        WHERE name = $1
        """,
        [name, es, zh]
      )
    end)
  end

  def down, do: :ok
end
