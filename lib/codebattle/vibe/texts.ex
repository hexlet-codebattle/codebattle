defmodule Codebattle.Vibe.Texts do
  @moduledoc """
  Game-agnostic VibeBattle texts. Game descriptions, rules and bot specs live in the database (on
  the game, the tournament and the task, markdown per locale); this module only knows the locales,
  the limits table and a generic spec for a task that has none. A spec may contain `{{limits}}`,
  replaced by the task's limits table.
  """

  @locales ~w(en ru es zh)

  def locales, do: @locales

  def locale(locale) when locale in @locales, do: locale
  def locale(_locale), do: "en"

  @doc "A task spec with its `{{limits}}` placeholder filled in."
  def render_task(text, limits, locale), do: String.replace(text, "{{limits}}", limits_table(limits, locale))

  @doc "The spec of a task without one: the bot contract and the limits."
  def generic_task("ru"),
    do:
      "Один файл на Python 3.13 с функцией `decide(observation)`, которая каждый ход получает состояние игры и возвращает ход.\n\n## Ограничения\n\n{{limits}}\n"

  def generic_task("es"),
    do:
      "Un archivo de Python 3.13 que define `decide(observation)`: recibe el estado del juego en cada turno y devuelve la jugada.\n\n## Límites\n\n{{limits}}\n"

  def generic_task("zh"), do: "一个定义了 `decide(observation)` 的 Python 3.13 文件：每回合接收游戏状态并返回行动。\n\n## 限制\n\n{{limits}}\n"

  def generic_task(_en),
    do:
      "One Python 3.13 file that defines `decide(observation)`: it gets the game state every turn and returns its move.\n\n## Limits\n\n{{limits}}\n"

  @limit_labels %{
    "en" => ["Source", "Loading the file", "Each move", "CPU time for the whole match", "Memory", "One reply"],
    "ru" => ["Исходник", "Загрузка файла", "Каждый ход", "Время CPU на весь матч", "Память", "Один ответ"],
    "es" => [
      "Código fuente",
      "Carga del archivo",
      "Cada movimiento",
      "Tiempo de CPU de toda la partida",
      "Memoria",
      "Una respuesta"
    ],
    "zh" => ["源代码", "加载文件", "每一步", "整场对局的 CPU 时间", "内存", "单次回复"]
  }

  @units %{
    "en" => %{lines: "lines", s: "s", ms: "ms"},
    "ru" => %{lines: "строк", s: "с", ms: "мс"},
    "es" => %{lines: "líneas", s: "s", ms: "ms"},
    "zh" => %{lines: "行", s: "秒", ms: "毫秒"}
  }

  @doc "The limits as a markdown table, in the locale's language."
  def limits_table(limits, locale) do
    [source, load, move, cpu, memory, reply] = @limit_labels[locale(locale)]
    u = @units[locale(locale)]

    rows = [
      {source, "#{limits["max_source_lines"]} #{u.lines}, #{div(limits["max_source_bytes"], 1024)} KiB"},
      {load, "#{div(limits["startup_wall_ms"], 1000)} #{u.s}"},
      {move, "#{limits["turn_wall_ms"]} #{u.ms}"},
      {cpu, "#{div(limits["cpu_budget_ms"], 1000)} #{u.s}"},
      {memory, "#{div(limits["guest_memory_bytes"], 1_048_576)} MiB"},
      {reply, "#{div(limits["action_bytes"], 1024)} KiB"}
    ]

    Enum.map_join([{"", ""}, {"---", "---"} | rows], "\n", fn {label, value} -> "| #{label} | #{value} |" end)
  end
end
