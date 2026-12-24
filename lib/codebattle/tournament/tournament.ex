defmodule Codebattle.Tournament do
  @moduledoc false

  use Ecto.Schema

  import Ecto.Changeset

  alias Codebattle.Event
  alias Codebattle.Runner.AtomizedMap
  alias Codebattle.Tournament.Swiss

  @type t :: %__MODULE__{}

  @derive {Jason.Encoder,
           only: [
             :access_token,
             :access_type,
             :auto_redirect_to_game,
             :break_duration_seconds,
             :break_state,
             :cheater_ids,
             :creator_id,
             :current_round_id,
             :current_round_timeout_seconds,
             :current_round_position,
             :description,
             :description_translations,
             :event_id,
             :exclude_banned_players,
             :grade,
             :id,
             :is_live,
             :last_round_ended_at,
             :last_round_started_at,
             :match_timeout_seconds,
             :matches,
             :meta,
             :moderator_ids,
             :name,
             :name_translations,
             :next_round_at,
             :round_durations,
             :players,
             :players_count,
             :players_limit,
             :ranking_type,
             :round_timeout_seconds,
             :rounds_limit,
             :score_strategy,
             :started_at,
             :starts_at,
             :state,
             :stats,
             :task_pack_name,
             :task_provider,
             :task_strategy,
             :timeout_mode,
             :tournament_timeout_seconds,
             :type,
             :use_chat,
             :use_ai,
             :use_async_ranking,
             :use_event_ranking,
             :use_infinite_break,
             :use_timer
           ]}

  @access_types ~w(public token)
  @break_states ~w(on off)
  @grades ~w(open rookie challenger pro elite masters grand_slam)
  @levels ~w(elementary easy medium hard)
  @public_types ~w(swiss)
  @ranking_types ~w(by_user)
  @score_strategies ~w(75_percentile static_base_score win_loss)
  @states ~w(upcoming waiting_participants canceled active timeout finished)
  @task_providers ~w(level level_progression task_pack all)
  @task_strategies ~w(random sequential per_round_pair)
  @timeout_modes ~w(per_task per_round_fixed per_round_with_rematch per_tournament)
  @types ~w(swiss ladder)

  @default_match_timeout Application.compile_env(:codebattle, :tournament_match_timeout)

  schema "tournaments" do
    belongs_to(:creator, Codebattle.User, on_replace: :update)
    belongs_to(:event, Event, on_replace: :update)

    field(:access_token, :string)
    field(:access_type, :string, default: "public")
    field(:auto_redirect_to_game, :boolean, default: false)
    field(:break_duration_seconds, :integer, default: 42)
    field(:break_state, :string, default: "off")
    field(:cheater_ids, {:array, :integer}, default: [])
    field(:current_round_id, :integer)
    field(:current_round_position, :integer, default: 0)
    field(:current_round_timeout_seconds, :integer, virtual: true)
    field(:description, :string)
    field(:description_translations, :map, default: %{})
    field(:finished_at, :utc_datetime)
    field(:exclude_banned_players, :boolean, default: false)
    field(:grade, :string, default: "open")
    field(:labels, {:array, :string})
    field(:last_round_ended_at, :naive_datetime)
    field(:last_round_started_at, :naive_datetime)
    field(:level, :string, default: "easy")
    # Ladder: when the next round opens (or the final wave is force-finished). Set together
    # with the server's matchmaking timer, so clients can render an exact countdown.
    field(:next_round_at, :utc_datetime_usec, virtual: true)
    # Ladder: the planned length of every round in seconds (see Ladder.round_durations/2),
    # so clients can show the whole schedule and the finish time in advance.
    field(:round_durations, {:array, :integer}, virtual: true)
    field(:match_timeout_seconds, :integer, default: @default_match_timeout)
    field(:matches, AtomizedMap, default: %{})
    field(:meta, AtomizedMap, default: %{})
    field(:moderator_ids, {:array, :integer}, default: [])
    field(:name, :string)
    field(:name_translations, :map, default: %{})
    field(:players, AtomizedMap, default: %{})
    field(:players_limit, :integer)
    field(:ranking_type, :string, default: "by_user")
    field(:round_timeout_seconds, :integer)
    field(:rounds_limit, :integer, default: 1)
    field(:score_strategy, :string, default: "75_percentile")
    field(:show_results, :boolean, default: true)
    field(:started_at, :utc_datetime)
    field(:starts_at, :utc_datetime)
    field(:state, :string, default: "waiting_participants")
    field(:stats, AtomizedMap, default: %{})
    field(:task_pack_name, :string)
    field(:task_provider, :string, default: "level")
    field(:task_strategy, :string, default: "random")
    field(:timeout_mode, :string, default: "per_task")
    field(:tournament_timeout_seconds, :integer)
    field(:type, :string, default: "swiss")
    field(:use_chat, :boolean, default: true)
    field(:use_ai, :boolean, default: true)
    field(:use_async_ranking, :boolean, default: false)
    field(:use_event_ranking, :boolean, default: false)
    field(:use_infinite_break, :boolean, default: false)
    field(:use_timer, :boolean, default: true)
    field(:winner_ids, {:array, :integer})

    # ETS storage
    field(:matches_table, :string, virtual: true)
    field(:players_table, :string, virtual: true)
    field(:ranking_table, :string, virtual: true)
    field(:tasks_table, :string, virtual: true)

    field(:is_live, :boolean, virtual: true, default: false)
    field(:module, :any, virtual: true, default: Swiss)
    field(:round_op_id, :integer, virtual: true)
    field(:round_op_status, :string, virtual: true, default: "idle")
    field(:round_state, :string, virtual: true, default: "active")
    # Runtime pair history, see Tournament.Pairing.
    field(:played_pair_ids, :any, virtual: true, default: MapSet.new())
    field(:players_count, :integer, virtual: true, default: 0)
    field(:event_ranking, :map, virtual: true, default: %{})
    field(:task_ids, {:array, :integer}, virtual: true, default: [])
    # Ladder: every round up to this one is settled and its results are in the database.
    field(:results_synced_round_position, :integer, virtual: true, default: -1)

    timestamps()
  end

  def changeset(struct, params \\ %{}) do
    struct
    |> cast(params, [
      :access_token,
      :access_type,
      :auto_redirect_to_game,
      :break_duration_seconds,
      :break_state,
      :cheater_ids,
      :creator_id,
      :current_round_id,
      :current_round_position,
      :description,
      :description_translations,
      :event_id,
      :exclude_banned_players,
      :grade,
      :last_round_ended_at,
      :last_round_started_at,
      :level,
      :match_timeout_seconds,
      :matches,
      :meta,
      :moderator_ids,
      :name,
      :name_translations,
      :players,
      :players_count,
      :players_limit,
      :ranking_type,
      :round_timeout_seconds,
      :rounds_limit,
      :score_strategy,
      :show_results,
      :started_at,
      :starts_at,
      :state,
      :task_ids,
      :task_pack_name,
      :task_provider,
      :task_strategy,
      :timeout_mode,
      :tournament_timeout_seconds,
      :type,
      :use_chat,
      :use_ai,
      :use_async_ranking,
      :use_event_ranking,
      :use_infinite_break,
      :use_timer
    ])
    |> apply_ladder_config()
    |> validate_inclusion(:access_type, @access_types)
    |> validate_inclusion(:break_state, @break_states)
    |> validate_inclusion(:grade, @grades)
    |> validate_inclusion(:level, @levels)
    |> validate_inclusion(:ranking_type, @ranking_types)
    |> validate_inclusion(:score_strategy, @score_strategies)
    |> validate_inclusion(:state, @states)
    |> validate_inclusion(:task_provider, @task_providers)
    |> validate_inclusion(:task_strategy, @task_strategies)
    |> validate_inclusion(:timeout_mode, @timeout_modes)
    |> validate_inclusion(:type, @types)
    |> validate_number(:match_timeout_seconds, greater_than_or_equal_to: 1)
    |> validate_number(:round_timeout_seconds, greater_than_or_equal_to: 1)
    |> validate_number(:tournament_timeout_seconds, greater_than_or_equal_to: 1)
    |> validate_required([:name, :starts_at, :description])
    |> validate_round_timeout_for_mode()
    |> validate_length(:description, min: 3, max: 7531)
    |> validate_translations(:name_translations, 1, 80)
    |> validate_translations(:description_translations, 3, 7531)
    |> validate_event_id(params["event_id"] || params[:event_id])
    |> add_creator(params["creator"] || params[:creator])
    |> enforce_season_ai_policy()
  end

  defp enforce_season_ai_policy(changeset) do
    case get_field(changeset, :grade) do
      "open" -> changeset
      _season_grade -> put_change(changeset, :use_ai, false)
    end
  end

  defp validate_translations(changeset, field, min, max) do
    case fetch_change(changeset, field) do
      {:ok, translations} when is_map(translations) ->
        Enum.reduce(translations, put_change(changeset, field, %{}), fn translation, acc ->
          put_translation(acc, field, translation, min, max)
        end)

      {:ok, nil} ->
        put_change(changeset, field, %{})

      _ ->
        changeset
    end
  end

  defp put_translation(changeset, field, {locale, text}, min, max) do
    locale = if is_atom(locale), do: Atom.to_string(locale), else: locale

    cond do
      locale not in ~w(en ru es zh) or not (is_binary(text) or is_nil(text)) ->
        add_error(changeset, field, "must contain text for en, ru, es or zh")

      is_nil(text) or String.trim(text) == "" ->
        changeset

      String.length(String.trim(text)) not in min..max ->
        add_error(changeset, field, "translation length must be between %{min} and %{max}", min: min, max: max)

      true ->
        put_change(changeset, field, Map.put(get_field(changeset, field), locale, String.trim(text)))
    end
  end

  # Ladder is a continuous pool-matchmaking format. Games time out on the task clock
  # (`per_task`) or fixed round timeouts, ranking uses `static_base_score` by user, and
  # matchmaking ticks are derived from the selected timeout mode.
  defp apply_ladder_config(%Ecto.Changeset{} = changeset) do
    if get_field(changeset, :type) == "ladder" do
      changeset
      |> put_change(:score_strategy, "static_base_score")
      |> put_change(:ranking_type, "by_user")
      |> validate_required([:round_timeout_seconds])
      |> validate_number(:rounds_limit, greater_than_or_equal_to: 1)
    else
      changeset
    end
  end

  defp validate_round_timeout_for_mode(%Ecto.Changeset{} = changeset) do
    case {get_field(changeset, :type), get_field(changeset, :timeout_mode)} do
      {"ladder", _mode} ->
        changeset

      {_type, mode} when mode in ["per_round_fixed", "per_round_with_rematch"] ->
        validate_required(changeset, [:round_timeout_seconds])

      {_type, "per_tournament"} ->
        validate_required(changeset, [:tournament_timeout_seconds])

      _ ->
        changeset
    end
  end

  defp validate_event_id(changeset, nil), do: changeset
  defp validate_event_id(changeset, ""), do: changeset

  defp validate_event_id(changeset, event_id) do
    case Event.get(event_id) do
      nil -> add_error(changeset, :event_id, "Event not found")
      _ -> change(changeset, %{event_id: event_id})
    end
  end

  defp add_creator(changeset, nil), do: changeset

  defp add_creator(changeset, creator) do
    change(changeset, %{creator: creator})
  end

  def access_types, do: @access_types
  def grades, do: @grades
  def public_types, do: @public_types
  def ranking_types, do: @ranking_types
  def score_strategies, do: @score_strategies
  def task_providers, do: @task_providers
  def task_strategies, do: @task_strategies
  def timeout_modes, do: @timeout_modes
  def types, do: @types
end
