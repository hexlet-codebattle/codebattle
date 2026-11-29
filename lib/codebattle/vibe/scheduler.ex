defmodule Codebattle.Vibe.Scheduler do
  @moduledoc false
  use Oban.Worker, queue: :vibe

  alias Codebattle.Vibe.Context

  @impl Oban.Worker
  def perform(_job) do
    # Hourly: a round where the entered versions changed since the last one, then due finals.
    if Codebattle.Vibe.Client.configured?(), do: Context.run_scheduled()

    :ok
  end
end
