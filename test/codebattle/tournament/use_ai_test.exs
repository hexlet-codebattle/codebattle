defmodule Codebattle.Tournament.UseAiTest do
  use Codebattle.DataCase, async: true

  alias Codebattle.Tournament

  test "defaults use_ai to true for open tournaments" do
    changeset =
      Tournament.changeset(%Tournament{}, %{
        name: "Open Tournament",
        starts_at: DateTime.utc_now(),
        description: "Description",
        grade: "open"
      })

    assert changeset.valid?
    assert Ecto.Changeset.get_field(changeset, :use_ai) == true
  end

  test "allows setting use_ai to false for open tournaments" do
    changeset =
      Tournament.changeset(%Tournament{}, %{
        name: "Open Tournament",
        starts_at: DateTime.utc_now(),
        description: "Description",
        grade: "open",
        use_ai: false
      })

    assert changeset.valid?
    assert Ecto.Changeset.get_field(changeset, :use_ai) == false
  end

  test "forces use_ai to false for season tournaments (grade != 'open')" do
    for grade <- ~w(rookie challenger pro elite masters grand_slam) do
      changeset =
        Tournament.changeset(%Tournament{}, %{
          name: "Season Tournament",
          starts_at: DateTime.utc_now(),
          description: "Description",
          grade: grade,
          use_ai: true
        })

      assert changeset.valid?
      assert Ecto.Changeset.get_field(changeset, :use_ai) == false
    end
  end
end
