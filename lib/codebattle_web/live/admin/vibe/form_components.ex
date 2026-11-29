defmodule CodebattleWeb.Live.Admin.Vibe.FormComponents do
  @moduledoc "Pieces shared by the VibeBattle admin forms."
  use Phoenix.Component

  alias Codebattle.Vibe.Texts

  @doc "Markdown per locale: locale tabs over one textarea per locale (all submitted, one shown)."
  attr :name, :string, required: true
  attr :label, :string, required: true
  attr :values, :map, required: true
  attr :locale, :string, required: true
  attr :rows, :integer, default: 12
  attr :hint, :string, default: nil

  def localized(assigns) do
    assigns = assign(assigns, :locales, Texts.locales())

    ~H"""
    <div class="vibe-field">
      <div class="vibe-field-head">
        <label>{@label}</label>
        <div class="vibe-locales" role="tablist">
          <button
            :for={locale <- @locales}
            type="button"
            role="tab"
            aria-selected={to_string(locale == @locale)}
            class={["vibe-locale", filled?(@values, locale) && "vibe-locale-filled"]}
            phx-click="locale"
            phx-value-locale={locale}
          >
            {String.upcase(locale)}
          </button>
        </div>
      </div>
      <textarea
        :for={locale <- @locales}
        name={"#{@name}[#{locale}]"}
        rows={@rows}
        hidden={locale != @locale}
        class="vibe-input vibe-markdown"
        placeholder="Markdown. Leave empty to use the default text for this game."
      >{Map.get(@values || %{}, locale, "")}</textarea>
      <small :if={@hint} class="vibe-hint">{@hint}</small>
    </div>
    """
  end

  defp filled?(values, locale), do: (values || %{}) |> Map.get(locale, "") |> String.trim() != ""

  attr :errors, :list, required: true

  def errors(assigns) do
    ~H"""
    <div :if={@errors != []} class="vibe-flash vibe-flash-error" role="alert">
      <div :for={error <- @errors}>{error}</div>
    </div>
    """
  end

  @doc "Changeset errors as readable lines."
  def error_lines(%Ecto.Changeset{} = changeset) do
    changeset
    |> Ecto.Changeset.traverse_errors(fn {message, opts} ->
      Enum.reduce(opts, message, fn {key, value}, acc -> String.replace(acc, "%{#{key}}", to_string(value)) end)
    end)
    |> Enum.flat_map(fn {field, messages} -> Enum.map(messages, &"#{field} #{&1}") end)
  end

  def error_lines(reason), do: ["Could not save: #{inspect(reason)}"]

  @doc "Empty strings dropped, so an empty locale falls back to the default text."
  def compact_texts(texts) when is_map(texts) do
    texts
    |> Enum.reject(fn {_locale, text} -> String.trim(text || "") == "" end)
    |> Map.new()
  end

  def compact_texts(_texts), do: %{}
end
