defmodule Codebattle.Vibe.Round do
  @moduledoc false
  use Ecto.Schema

  alias Codebattle.Vibe.Tournament

  schema "vibe_rounds" do
    belongs_to :tournament, Tournament
    field :number, :integer
    field :stage, :integer, default: 1
    field :status, :string, default: "playing"
    field :groups, {:array, :map}, default: []
    field :placements, {:array, :map}, default: []
  end

  def points(place), do: max(1, 1025 - place)

  def groups(players, band) do
    count = div(length(players) + 3, 4)
    {base, extra} = {div(length(players), count), rem(length(players), count)}

    {groups, []} =
      Enum.map_reduce(0..(count - 1), players, fn index, rest ->
        {members, rest} = Enum.split(rest, if(index < extra, do: base + 1, else: base))
        {%{"band" => band, "players" => members}, rest}
      end)

    groups
  end

  def group_key(round, stage, index), do: "#{round}:s#{stage}g#{index}"

  def group_numbers("s" <> key) do
    case String.split(key, "g", parts: 2) do
      [stage, group] -> {String.to_integer(stage), String.to_integer(group) + 1}
      _ -> {nil, nil}
    end
  end

  def group_numbers(key) do
    case Integer.parse(key) do
      {group, ""} -> {1, group + 1}
      _ -> {nil, nil}
    end
  end

  # Compare the sum of finishing places, then wins. Missing results (e.g. a rejected
  # entry) count below fourth place. The member ID makes an exact tie deterministic.
  def result_key(places, member) do
    {Enum.sum(Enum.map(places, &(&1 || 5))), -Enum.count(places, &(&1 == 1)), member}
  end

  def advance(groups, series) do
    groups
    |> Enum.zip(series)
    |> Enum.group_by(fn {group, _games} -> group["band"] end)
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.reduce({[], []}, fn {band, groups}, {next, placed} ->
      rankings = Enum.map(groups, fn {group, games} -> rank(group["players"], games) end)
      resolve_band(rankings, band, next, placed)
    end)
  end

  defp resolve_band([ranking], band, next, placed) do
    result = ranking |> Enum.with_index(1) |> Enum.map(fn {member, place} -> placement(member, band ++ [place]) end)
    {next, placed ++ result}
  end

  defp resolve_band(rankings, band, next, placed) do
    rankings
    |> Enum.flat_map(&Enum.with_index(&1, 1))
    |> Enum.group_by(fn {_member, place} -> place end, fn {member, _place} -> member end)
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.reduce({next, placed}, fn
      {place, [member]}, {next, placed} -> {next, placed ++ [placement(member, band ++ [place])]}
      {place, members}, {next, placed} -> {next ++ groups(members, band ++ [place]), placed}
    end)
  end

  defp rank(players, matches) do
    results = Enum.map(matches, fn match -> {match.submission_ids, places_by_seat(match)} end)

    first = hd(matches)
    users = Map.new(Enum.zip(first.submission_ids, first.user_ids))

    Enum.sort_by(players, fn id ->
      places = Enum.map(results, fn {ids, places} -> Map.get(places, Enum.find_index(ids, &(&1 == id)) + 1) end)
      result_key(places, Map.fetch!(users, id))
    end)
  end

  defp places_by_seat(%{status: "completed", result: result}) do
    Map.new(get_in(result, ["result", "placements"]) || [], &{&1["seat"], &1["place"]})
  end

  defp places_by_seat(_match), do: %{}

  defp placement(member, path), do: %{"submission_id" => member, "path" => path}
end
