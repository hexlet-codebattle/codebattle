defmodule Codebattle.User.AIConnection do
  @moduledoc """
  Per-user LLM connection records for the AI Bug-Advisor.

  Each connection attempt creates a discrete record. When a user creates a new
  active connection, existing active connections are archived and their encrypted
  API keys are erased. Disconnecting archives the active connection and clears its key,
  leaving a record of the connection history without sensitive credentials.
  """

  use Ecto.Schema

  import Ecto.Changeset
  import Ecto.Query

  alias Codebattle.AI
  alias Codebattle.Crypto
  alias Codebattle.Repo
  alias Codebattle.User

  @type t :: %__MODULE__{}

  schema "ai_connections" do
    belongs_to(:user, User)

    field(:provider, :string)
    field(:model, :string)
    field(:api_url, :string)
    field(:encrypted_api_key, :binary)
    field(:state, :string, default: "active")
    field(:archived_at, :utc_datetime)

    timestamps()
  end

  def providers, do: AI.Config.provider_ids() ++ ["custom"]
  def default_model(provider), do: AI.Config.default_model(provider)

  def changeset(connection, attrs) do
    connection
    |> cast(attrs, [:user_id, :provider, :model, :api_url, :state, :archived_at])
    |> validate_required([:user_id, :provider, :model])
    |> validate_inclusion(:provider, providers())
    |> validate_inclusion(:state, ~w(active archived))
    |> encrypt_api_key(attrs)
  end

  defp encrypt_api_key(changeset, %{"api_key" => api_key}) when is_binary(api_key) do
    case String.trim(api_key) do
      "" ->
        changeset

      trimmed ->
        put_change(changeset, :encrypted_api_key, Crypto.encrypt(trimmed))
    end
  end

  defp encrypt_api_key(changeset, %{api_key: api_key}) when is_binary(api_key) do
    encrypt_api_key(changeset, %{"api_key" => api_key})
  end

  defp encrypt_api_key(changeset, _attrs), do: changeset

  @doc "Fetches the current active connection for a user."
  @spec get_active(integer() | User.t()) :: t() | nil
  def get_active(%User{id: user_id}), do: get_active(user_id)

  def get_active(user_id) when is_integer(user_id) do
    Repo.get_by(__MODULE__, user_id: user_id, state: "active")
  end

  @doc """
  Creates a new active connection record for the user.
  Automatically archives any existing active connections and clears their API keys.
  """
  @spec create_active(User.t() | integer(), map()) :: {:ok, t()} | {:error, Ecto.Changeset.t()}
  def create_active(%User{id: user_id}, attrs), do: create_active(user_id, attrs)

  def create_active(user_id, attrs) when is_integer(user_id) do
    attrs = normalize_attrs(attrs)
    provider = attrs["provider"] || "openai"
    model = attrs["model"] || default_model(provider)

    attrs =
      attrs
      |> Map.put("user_id", user_id)
      |> Map.put("provider", provider)
      |> Map.put("model", model)
      |> Map.put("state", "active")

    Repo.transaction(fn ->
      archive_active(user_id)

      %__MODULE__{}
      |> changeset(attrs)
      |> Repo.insert()
      |> case do
        {:ok, connection} -> connection
        {:error, changeset} -> Repo.rollback(changeset)
      end
    end)
  end

  @doc """
  Archives the active connection for a user, wiping encrypted API key.
  Leaves the historical record in place.
  """
  @spec archive_active(integer() | User.t()) :: {:ok, integer()}
  def archive_active(%User{id: user_id}), do: archive_active(user_id)

  def archive_active(user_id) when is_integer(user_id) do
    now = DateTime.truncate(DateTime.utc_now(), :second)

    query =
      from(c in __MODULE__,
        where: c.user_id == ^user_id and c.state == "active"
      )

    {count, _} =
      Repo.update_all(query,
        set: [
          state: "archived",
          encrypted_api_key: nil,
          archived_at: now,
          updated_at: now
        ]
      )

    {:ok, count}
  end

  @doc "Decrypts the stored API key from a connection. Never log or send to clients."
  @spec api_key(t() | nil) :: {:ok, String.t()} | :error
  def api_key(%__MODULE__{state: "active", encrypted_api_key: encrypted}) when is_binary(encrypted) do
    Crypto.decrypt(encrypted)
  end

  def api_key(_connection), do: :error

  def connected?(%__MODULE__{state: "active", encrypted_api_key: encrypted}) when is_binary(encrypted), do: true
  def connected?(_connection), do: false

  @doc "Public view safe for websocket messages: no keys included."
  def public_view(nil) do
    %{
      enabled: false,
      connected: false,
      provider: nil,
      model: nil,
      api_url: nil
    }
  end

  def public_view(%__MODULE__{} = connection) do
    %{
      enabled: connection.state == "active",
      connected: connected?(connection),
      provider: connection.provider,
      model: connection.model,
      api_url: connection.api_url
    }
  end

  defp normalize_attrs(attrs) when is_map(attrs) do
    Map.new(attrs, fn
      {key, value} when is_atom(key) -> {Atom.to_string(key), value}
      {key, value} -> {key, value}
    end)
  end

  @doc """
  Re-encrypts all active AI connections with the current primary encryption key.
  Returns `{:ok, count}` with the number of re-encrypted keys.
  """
  @spec reencrypt_active_keys() :: {:ok, integer()}
  def reencrypt_active_keys do
    query = from(c in __MODULE__, where: c.state == "active" and not is_nil(c.encrypted_api_key))
    connections = Repo.all(query)

    count =
      Enum.reduce(connections, 0, fn conn, acc ->
        case Crypto.reencrypt(conn.encrypted_api_key) do
          {:ok, new_encrypted} when new_encrypted != conn.encrypted_api_key ->
            conn
            |> Ecto.Changeset.change(encrypted_api_key: new_encrypted)
            |> Repo.update!()

            acc + 1

          _ ->
            acc
        end
      end)

    {:ok, count}
  end
end
