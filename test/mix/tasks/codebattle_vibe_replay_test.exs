defmodule Mix.Tasks.Codebattle.Vibe.ReplayTest do
  use Codebattle.DataCase, async: false

  alias Codebattle.Vibe.Context
  alias Mix.Tasks.Codebattle.Vibe.Replay

  @tag :tmp_dir
  test "imports a simulated snake recording with its placements", %{tmp_dir: dir} do
    path = Path.join(dir, "snakes-42.vibe")
    # Header only (format 2, game 2 = snakes, seed 42, zero turns) is enough to store and detect.
    File.write!(path, <<"VIBE", 2, 2, 42::little-64, 0>>)

    placements = [
      %{"seat" => 3, "score" => 14, "place" => 1, "alive" => true},
      %{"seat" => 1, "score" => 9, "place" => 2, "alive" => true},
      %{"seat" => 2, "score" => 6, "place" => 3, "alive" => false},
      %{"seat" => 4, "score" => 4, "place" => 4, "alive" => false}
    ]

    File.write!(path <> ".json", Jason.encode!(%{"turns_played" => 60, "placements" => placements}))

    match = Replay.import!(path)
    assert match.status == "completed"
    assert match.mode == "ranked"
    assert match.spec["game"]["name"] == "snakes"
    assert match.recording == File.read!(path)
    assert Context.game_name(Context.get(match.tournament_id)) == "snakes"

    [winner | _] = Context.standings(match.tournament_id)
    assert winner.user_name == "hunter.py"
    assert winner.points == 1024

    assert %{round_view: %{number: 1, groups: [%{replay_id: id}]}} =
             Context.page(Context.get(match.tournament_id), nil)

    assert id == match.id

    # A second import reuses the demo tournament and players.
    again = Replay.import!(path)
    assert again.tournament_id == match.tournament_id
    assert again.user_ids == match.user_ids
    assert [%{user_name: "hunter.py", points: 1024, rounds: 2} | _] = Context.standings(match.tournament_id)
  end
end
