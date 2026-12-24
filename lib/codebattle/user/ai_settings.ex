defmodule Codebattle.User.AISettings do
  @moduledoc """
  Facade module for BYOK LLM connection settings (`Codebattle.User.AIConnection`).

  Maintains compatibility for existing calls while backed by discrete `AIConnection` records.
  """

  alias Codebattle.User.AIConnection

  defdelegate providers(), to: AIConnection
  defdelegate default_model(provider), to: AIConnection
  defdelegate api_key(connection), to: AIConnection
  defdelegate connected?(connection), to: AIConnection
  defdelegate public_view(connection), to: AIConnection

  def get_by_user_id(user_id) do
    AIConnection.get_active(user_id)
  end

  def get_or_create(user) do
    get_by_user_id(user.id)
  end

  def upsert(user, attrs) do
    AIConnection.create_active(user, attrs)
  end

  def clear_api_key(user) do
    AIConnection.archive_active(user)
    {:ok, nil}
  end

  def set_enabled(user, true) do
    case get_by_user_id(user.id) do
      nil -> {:ok, nil}
      connection -> {:ok, connection}
    end
  end

  def set_enabled(user, false) do
    clear_api_key(user)
    {:ok, nil}
  end
end
