defmodule Codebattle.Vibe.Scheduler do
  @moduledoc false
  use Oban.Worker, queue: :vibe

  alias Codebattle.Vibe.Context

  @impl Oban.Worker
  def perform(_job) do
    # Hourly: play a round for changed entries and allow closing tournaments to settle.
    if Codebattle.Vibe.Client.configured?(), do: Context.run_scheduled()

    :ok
  end
end
