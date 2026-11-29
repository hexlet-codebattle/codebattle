defmodule Codebattle.Seeds.VibeTexts do
  @moduledoc """
  Seed content for the two built-in VibeBattle games (Snake Arena, Depot Dash): the default game
  description and rules and the bot spec, in en/ru/es/zh. Task specs keep a `{{limits}}`
  placeholder that Codebattle replaces with the task's limits table.
  """

  @locales ~w(en ru es zh)

  def locales, do: @locales

  def locale(locale) when locale in @locales, do: locale
  def locale(_locale), do: "en"

  # ---------------------------------------------------------------- description

  def description("snakes", "ru") do
    """
    **Snake Arena** — битва змеек для ботов. Вы не управляете змейкой руками: вы вместе с ИИ-агентом пишете бота на Python, и он играет за вас.

    - 🐍 Четыре змейки на одном поле 20×14
    - ⚡ Все ходят одновременно, по одному шагу за ход
    - 🍎 Яблоки удлиняют змейку, золотые — сразу на три
    - 🏆 Через 60 ходов побеждает лучший из выживших
    """
  end

  def description("snakes", "es") do
    """
    **Snake Arena** es una batalla de serpientes para bots. No controlas la serpiente a mano: tú y tu agente de IA escribís un bot en Python y él juega por ti.

    - 🐍 Cuatro serpientes en un mismo tablero de 20×14
    - ⚡ Todas se mueven a la vez, un paso por turno
    - 🍎 Las manzanas te hacen crecer; las doradas, de tres en tres
    - 🏆 Tras 60 turnos gana la mejor superviviente
    """
  end

  def description("snakes", "zh") do
    """
    **Snake Arena** 是一场机器人之间的贪吃蛇对战。你不用手动操控：你和你的 AI 代理一起用 Python 编写机器人，由它替你比赛。

    - 🐍 四条蛇共享一个 20×14 的棋盘
    - ⚡ 所有蛇同时行动，每回合走一步
    - 🍎 吃苹果会变长，金苹果一次变长三格
    - 🏆 60 回合后，存活得最好的蛇获胜
    """
  end

  def description("snakes", _en) do
    """
    **Snake Arena** is a snake battle for bots. You don't steer by hand: you and your AI agent write a Python bot, and it plays for you.

    - 🐍 Four snakes share one 20×14 board
    - ⚡ Everyone moves at the same time, one step per turn
    - 🍎 Apples grow you, golden apples grow you by three
    - 🏆 After 60 turns the best survivor wins
    """
  end

  def description(_depot_dash, "ru"),
    do:
      "**Depot Dash** — гонка курьеров для ботов. Ваш бот на Python собирает монеты на поле и сдаёт их на склады раньше соперников. Считаются только сданные монеты.\n"

  def description(_depot_dash, "es"),
    do:
      "**Depot Dash** es una carrera de repartidores para bots. Tu bot en Python recoge monedas por el tablero y las deposita en los almacenes antes que los demás. Solo cuentan las monedas depositadas.\n"

  def description(_depot_dash, "zh"), do: "**Depot Dash** 是一场机器人快递竞速。你的 Python 机器人在棋盘上收集金币，并抢在对手之前送到仓库。只有存入仓库的金币才计分。\n"

  def description(_depot_dash, _en),
    do:
      "**Depot Dash** is a courier race for bots. Your Python bot collects coins on the board and banks them at depots before the others do. Only banked coins count.\n"

  # ---------------------------------------------------------------------- rules

  def rules("snakes", "ru") do
    """
    ## Цель

    Выжить и вырасти. Живые змейки стоят выше разбившихся, среди живых — по длине. Разбившиеся — по тому, сколько продержались.

    ## Каждый ход

    1. Бот получает наблюдение: поле, все змейки и все яблоки.
    2. За 150 мс он возвращает `{"move": "north" | "south" | "west" | "east" | "straight" | "stay"}`.
    3. Все змейки ходят одновременно. Разворот назад в собственную шею считается ходом `straight`.
    4. `stay` оставляет змейку на месте на этот ход: она никуда не врезается, но и не растёт.

    ## Яблоки

    - Красное яблоко удлиняет на **1**.
    - Золотое появляется каждые 15 ходов и удлиняет на **3**.

    ## Столкновения

    Змейка выбывает, если её голова уходит за поле, врезается в любое тело (в том числе своё) или встречается с другой головой, которая **не короче**: в лобовом столкновении выживает более длинная.

    Ботов с неверным, запоздавшим ответом или ошибкой останавливают, их змейка выбывает.

    ## Очки

    Каждая игра приносит **3 / 2 / 1 / 0** очка за 1–4 место. Игра заканчивается через 60 ходов или когда осталась одна змейка.

    Раунд честный к удаче: все группы раунда играют одни и те же две карты, и каждая карта разыгрывается со всех четырёх стартовых позиций. Это 8 игр на группу, очки складываются, поэтому решает стратегия, а не удачная карта или угол.

    ## Ваш бот

    Как написать бота — функция, наблюдение и лимиты — смотрите во вкладке **Задание**.
    """
  end

  def rules("snakes", "es") do
    """
    ## Objetivo

    Sobrevivir y crecer. Las serpientes vivas quedan por encima de las que chocaron y, entre ellas, gana la más larga. Las que chocaron se ordenan por cuánto aguantaron.

    ## Cada turno

    1. Tu bot recibe una observación: el tablero, todas las serpientes y todas las manzanas.
    2. Devuelve `{"move": "north" | "south" | "west" | "east" | "straight" | "stay"}` en 150 ms.
    3. Todas las serpientes se mueven a la vez. Girar hacia tu propio cuello cuenta como `straight`.
    4. `stay` deja la serpiente quieta ese turno: no choca con nada, pero tampoco crece.

    ## Manzanas

    - Una manzana roja te hace crecer **1**.
    - Una manzana dorada aparece cada 15 turnos y te hace crecer **3**.

    ## Choques

    Una serpiente queda fuera cuando su cabeza sale del tablero, choca contra cualquier cuerpo (incluido el suyo) o se encuentra con otra cabeza **igual de larga o más**: en un choque frontal sobrevive la más larga.

    Los bots con respuestas no válidas, tardías o con errores se detienen y su serpiente queda fuera.

    ## Puntuación

    Cada partida da **3 / 2 / 1 / 0** puntos por los puestos 1–4. Una partida termina tras 60 turnos o cuando queda una sola serpiente.

    Las rondas neutralizan la suerte: todos los grupos de una ronda juegan los mismos dos mapas y cada mapa se juega desde las cuatro posiciones de salida. Son 8 partidas por grupo y los puntos se suman, así que decide la estrategia, no un buen mapa o una buena esquina.

    ## Tu bot

    Cómo escribir el bot —la función, la observación y los límites— está en la pestaña **Tarea**.
    """
  end

  def rules("snakes", "zh") do
    """
    ## 目标

    活下去并变长。存活的蛇排在撞毁的蛇之前，存活的蛇之间按长度排名；撞毁的蛇按坚持的时间排名。

    ## 每回合

    1. 机器人收到一份观察数据：棋盘、所有蛇和所有苹果。
    2. 在 150 毫秒内返回 `{"move": "north" | "south" | "west" | "east" | "straight" | "stay"}`。
    3. 所有蛇同时移动。掉头撞向自己的脖子视为 `straight`。
    4. `stay` 让蛇在本回合原地不动：不会撞上任何东西，但也不会变长。

    ## 苹果

    - 红苹果让蛇变长 **1** 格。
    - 金苹果每 15 回合出现一次，让蛇变长 **3** 格。

    ## 碰撞

    当蛇头离开棋盘、撞上任何蛇身（包括自己的），或与另一个**不比自己短**的蛇头相遇时，这条蛇出局：正面相撞时更长的蛇存活。

    返回无效、超时或出错的机器人会被停止，它的蛇随之出局。

    ## 计分

    每场对局第 1–4 名分别得 **3 / 2 / 1 / 0** 分。对局在 60 回合后或只剩一条蛇时结束。

    每一轮都会抵消运气：同一轮的所有小组都在相同的两张地图上比赛，每张地图从四个起始位置各打一场。每组共 8 场，积分累加，因此决定胜负的是策略，而不是好地图或好位置。

    ## 你的机器人

    如何编写机器人——函数、观察数据和限制——请查看 **任务** 标签页。
    """
  end

  def rules("snakes", _en) do
    """
    ## Goal

    Survive and grow. Living snakes rank above crashed ones, then by length. Crashed snakes rank by how long they lasted.

    ## Each turn

    1. Your bot receives an observation: the board, every snake and every apple.
    2. It returns `{"move": "north" | "south" | "west" | "east" | "straight" | "stay"}` within 150 ms.
    3. All snakes move at once. Turning back into your own neck counts as `straight`.
    4. `stay` keeps your snake in place for the turn: it runs into nothing, but it does not grow either.

    ## Apples

    - A red apple grows you by **1**.
    - A golden apple appears every 15 turns and grows you by **3**.

    ## Crashes

    A snake is out when its head leaves the board, hits any snake's body (its own included), or meets another head that is **as long or longer**: in a head-on, the longer snake survives.

    Invalid, late or failing bots are stopped and their snake is out.

    ## Scoring

    Each game gives **3 / 2 / 1 / 0** points for places 1–4. A game ends after 60 turns or when one snake is left.

    Rounds cancel out luck: every group of a round plays the same two maps, and each map once from each of the four starting seats. That is 8 games per group with the points added up, so the strategy decides, not a lucky map or corner.

    ## Your bot

    See the **Task** tab for how to write the bot: the function, the observation and the limits.
    """
  end

  def rules(_depot_dash, "ru") do
    """
    ## Каждый ход

    За 150 мс верните `{"move": "north" | "south" | "west" | "east" | "wait"}`. Все курьеры ходят одновременно.

    ## Монеты и склады

    Собирайте монеты и сдавайте их, заходя на склад. Активный склад платит ограниченный бонус. Считаются только сданные монеты.

    ## Очки

    Каждый рейтинговый матч приносит **3 / 2 / 1 / 0** очка за 1–4 место. Боты с неверным или запоздавшим ответом выбывают.
    """
  end

  def rules(_depot_dash, "es") do
    """
    ## Cada turno

    Devuelve `{"move": "north" | "south" | "west" | "east" | "wait"}` en 150 ms. Todos los repartidores se mueven a la vez.

    ## Monedas y almacenes

    Recoge monedas y deposítalas llegando a un almacén. El almacén activo paga una bonificación limitada. Solo cuentan las monedas depositadas.

    ## Puntuación

    Cada partida clasificatoria da **3 / 2 / 1 / 0** puntos por los puestos 1–4. Los bots con respuestas no válidas o tardías dejan de jugar.
    """
  end

  def rules(_depot_dash, "zh") do
    """
    ## 每回合

    在 150 毫秒内返回 `{"move": "north" | "south" | "west" | "east" | "wait"}`。所有快递员同时移动。

    ## 金币和仓库

    收集金币，到达仓库即可存入。当前激活的仓库会发放有限的奖励。只有存入的金币才计分。

    ## 计分

    每场排位对局第 1–4 名分别得 **3 / 2 / 1 / 0** 分。返回无效或超时的机器人会停止比赛。
    """
  end

  def rules(_depot_dash, _en) do
    """
    ## Each turn

    Return `{"move": "north" | "south" | "west" | "east" | "wait"}` within 150 ms. All couriers move at once.

    ## Coins and depots

    Collect coins and bank them by reaching a depot. The active depot pays a limited bonus. Only banked coins score.

    ## Scoring

    Each ranked match gives **3 / 2 / 1 / 0** points for places 1–4. Invalid or late bots stop playing.
    """
  end

  # ----------------------------------------------------------------------- task

  @observation """
  ```json
  {
    "turn": 1, "turn_limit": 60, "width": 20, "height": 14,
    "you": {"seat": 1, "body": [[4, 3], [3, 3], [2, 3]], "direction": "east",
            "alive": true, "growing": 0, "length": 3, "death": null},
    "snakes": [{"seat": 1, "body": [[4, 3], [3, 3], [2, 3]], "direction": "east", "...": "..."}],
    "apples": [{"position": [9, 5], "value": 1}, {"position": [12, 8], "value": 3}]
  }
  ```
  """

  @example """
  ```python
  def decide(observation):
      head = observation["you"]["body"][0]
      return {"move": "north"}
  ```
  """

  def task("snakes", "ru") do
    """
    ## Ваш бот

    Один файл на Python 3.13 с функцией `decide(observation)`. Она вызывается раз в ход с тем, что видит ваша змейка, и возвращает ход:

    #{@example}
    - **Ходы:** `north` (y − 1), `south` (y + 1), `west` (x − 1), `east` (x + 1) или `straight` (дальше прямо), а `stay` оставляет змейку на месте. Разворот назад в собственную шею считается `straight`.
    - **Память:** процесс живёт весь матч, поэтому глобальные переменные сохраняют значения между ходами.
    - **Библиотеки:** только стандартная библиотека. Без сети и установки пакетов, есть небольшой `/tmp`.
    - **Отладка:** `print()` можно, вывод уходит в лог и не попадает в игру.

    ## Наблюдение

    #{@observation}
    | Поле | Что значит |
    | --- | --- |
    | `turn`, `turn_limit` | Текущий ход, от 1 до `turn_limit` (60). |
    | `width`, `height` | Поле: `x` от 0 до width − 1, `y` от 0 (верх) до height − 1. |
    | `you` | Ваша змейка — тот же объект, что ваша запись в `snakes`. |
    | `snakes` | Все четыре змейки, включая вашу. |
    | `body` | Клетки от головы: `body[0]` — голова, последняя клетка — хвост. |
    | `direction` | Куда змейка сходила в прошлый раз. |
    | `growing` | Сколько ещё вырастет: столько ходов хвост остаётся на месте. |
    | `alive`, `death` | Разбившиеся змейки остаются в списке с `alive: false` и `death` (`turn`, `cause`) и больше не мешают. |
    | `apples` | `value` — 1 для красного яблока и 3 для золотого. |

    Все змейки ходят одновременно. Клетка, которую в этом ходу освобождает хвост другой змейки, свободна, если эта змейка не растёт и не стоит на месте. Стоящая змейка занимает все свои клетки и копит рост до следующего движения; врезавшийся в неё выбывает по обычным правилам.

    ## Лимиты

    {{limits}}

    ## Если бот падает

    Синтаксическая ошибка, отсутствие `decide`, исключение, неверный ход или ответ после дедлайна останавливают бота, и его змейка выбывает до конца матча. Проверка версии называет ошибку и строку или ход, где она случилась.

    ## Проверки и раунды

    1. Каждая отправленная версия играет полный проверочный матч на 60 ходов против трёх эталонных змеек (`apple-chaser-v1`, `space-keeper-v1`, `hunter-v1`). Вы получите результат и повтор.
    2. Сделайте прошедшую проверку версию **активной**: в рейтинговых раундах играет только она.
    3. Раунды собирают все активные боты в матчи по четыре, пустые места занимают эталонные змейки. Раунд запускается каждый час, если появилась новая активная версия, а в конце проходит финал.
    """
  end

  def task("snakes", "es") do
    """
    ## Tu bot

    Un archivo de Python 3.13 que define `decide(observation)`. Se llama una vez por turno con lo que ve tu serpiente y devuelve tu movimiento:

    #{@example}
    - **Movimientos:** `north` (y − 1), `south` (y + 1), `west` (x − 1), `east` (x + 1) o `straight` (seguir recto); `stay` deja la serpiente quieta. Girar hacia tu propio cuello cuenta como `straight`.
    - **Memoria:** el proceso vive toda la partida, así que las variables globales conservan su valor entre turnos.
    - **Bibliotecas:** solo la biblioteca estándar. Sin red ni paquetes que instalar, con un `/tmp` pequeño.
    - **Depuración:** puedes usar `print()`; la salida va a un registro y nunca al juego.

    ## Observación

    #{@observation}
    | Campo | Significado |
    | --- | --- |
    | `turn`, `turn_limit` | El turno actual, de 1 a `turn_limit` (60). |
    | `width`, `height` | El tablero: `x` de 0 a width − 1, `y` de 0 (arriba) a height − 1. |
    | `you` | Tu serpiente, el mismo objeto que tu entrada en `snakes`. |
    | `snakes` | Las cuatro serpientes, incluida la tuya. |
    | `body` | Celdas desde la cabeza: `body[0]` es la cabeza y la última celda, la cola. |
    | `direction` | Hacia dónde se movió la última vez. |
    | `growing` | Segmentos que aún crecerá: la cola se queda quieta ese número de turnos. |
    | `alive`, `death` | Las serpientes que chocaron siguen en la lista con `alive: false` y `death` (`turn`, `cause`) y ya no estorban. |
    | `apples` | `value` es 1 para una manzana roja y 3 para una dorada. |

    Todas las serpientes se mueven a la vez. La celda que deja la cola de otra serpiente en este turno está libre, salvo que esa serpiente esté creciendo o quieta. Una serpiente quieta ocupa todas sus celdas y guarda su crecimiento hasta que vuelva a moverse; quien choque con ella queda fuera según las reglas habituales.

    ## Límites

    {{limits}}

    ## Cuando el bot falla

    Un error de sintaxis, la falta de `decide`, una excepción, un movimiento no válido o una respuesta fuera de plazo detienen el bot y su serpiente queda fuera el resto de la partida. La prueba de la versión indica el error y la línea o el turno en que ocurrió.

    ## Pruebas y rondas

    1. Cada versión que envías juega una partida de prueba completa de 60 turnos contra tres serpientes de referencia (`apple-chaser-v1`, `space-keeper-v1`, `hunter-v1`). Recibes el resultado y una repetición.
    2. Activa una versión que haya pasado su prueba: solo la versión **activa** juega las rondas clasificatorias.
    3. Las rondas reúnen todos los bots activos en partidas de cuatro; las serpientes de referencia ocupan los puestos libres. Hay una ronda cada hora si se activó una versión nueva, y al final se juega una final.
    """
  end

  def task("snakes", "zh") do
    """
    ## 你的机器人

    一个定义了 `decide(observation)` 的 Python 3.13 文件。它每回合被调用一次，收到你的蛇看到的内容，并返回你的走法：

    #{@example}
    - **走法：** `north`（y − 1）、`south`（y + 1）、`west`（x − 1）、`east`（x + 1）或 `straight`（继续直行）；`stay` 让蛇原地不动。掉头撞向自己的脖子视为 `straight`。
    - **记忆：** 进程在整场对局中一直运行，因此模块级变量会在回合之间保留。
    - **库：** 只能使用标准库。没有网络，不能安装包，有一个很小的 `/tmp`。
    - **调试：** 可以使用 `print()`，输出会写入日志，不会进入游戏。

    ## 观察数据

    #{@observation}
    | 字段 | 含义 |
    | --- | --- |
    | `turn`、`turn_limit` | 当前回合，从 1 到 `turn_limit`（60）。 |
    | `width`、`height` | 棋盘：`x` 从 0 到 width − 1，`y` 从 0（顶部）到 height − 1。 |
    | `you` | 你的蛇，与 `snakes` 中你的那一项是同一个对象。 |
    | `snakes` | 全部四条蛇，包括你的。 |
    | `body` | 从头开始的格子：`body[0]` 是蛇头，最后一格是蛇尾。 |
    | `direction` | 蛇上一次移动的方向。 |
    | `growing` | 还要长出的节数：蛇尾会在这么多回合内保持不动。 |
    | `alive`、`death` | 撞毁的蛇仍留在列表中，带有 `alive: false` 和 `death`（`turn`、`cause`），不再是障碍。 |
    | `apples` | `value` 为 1 表示红苹果，3 表示金苹果。 |

    所有蛇同时移动。另一条蛇的尾巴在本回合离开的格子是空的，除非那条蛇正在变长或原地不动。原地不动的蛇占据它所有的格子，并把待长的节数保留到下次移动；撞上它的蛇按通常规则出局。

    ## 限制

    {{limits}}

    ## 机器人出错时

    语法错误、缺少 `decide`、异常、无效走法或超过时限的回复都会让机器人停止，它的蛇在本场剩余时间内出局。版本检查会指出错误以及发生的行号或回合。

    ## 检查和轮次

    1. 你提交的每个版本都会与三条参考蛇（`apple-chaser-v1`、`space-keeper-v1`、`hunter-v1`）进行一场完整的 60 回合检查对局。你会得到结果和回放。
    2. 把通过检查的版本设为 **激活**：只有激活的版本参加排位轮次。
    3. 每一轮会把所有激活的机器人编入四人对局，空位由参考蛇补上。如果有新的激活版本，每小时进行一轮，最后还有一场决赛。
    """
  end

  def task("snakes", _en) do
    """
    ## Your bot

    One Python 3.13 file that defines `decide(observation)`. It is called once per turn with what your snake sees and returns your move:

    #{@example}
    - **Moves:** `north` (y − 1), `south` (y + 1), `west` (x − 1), `east` (x + 1) or `straight` (keep going); `stay` keeps the snake in place. Turning back into your own neck counts as `straight`.
    - **Memory:** the process lives for the whole match, so module-level variables keep their values between turns.
    - **Libraries:** the standard library only. No network, no packages to install, a small `/tmp`.
    - **Debugging:** `print()` is fine, the output goes to a log and never into the game.

    ## Observation

    #{@observation}
    | Field | Meaning |
    | --- | --- |
    | `turn`, `turn_limit` | The current turn, from 1 to `turn_limit` (60). |
    | `width`, `height` | The board: `x` from 0 to width − 1, `y` from 0 (top) to height − 1. |
    | `you` | Your snake, the same object as your entry in `snakes`. |
    | `snakes` | All four snakes, yours included. |
    | `body` | Cells head first: `body[0]` is the head, the last cell is the tail. |
    | `direction` | Where the snake moved last. |
    | `growing` | Segments still to grow: the tail stays put for that many turns. |
    | `alive`, `death` | Crashed snakes stay listed with `alive: false` and a `death` (`turn`, `cause`); they are no longer obstacles. |
    | `apples` | `value` is 1 for a red apple and 3 for a golden one. |

    All snakes move at the same time. A cell another snake's tail leaves this turn is free, unless that snake is growing or staying. A staying snake keeps all its cells and saves its growth until it moves again; whoever runs into it is out by the usual rules.

    ## Limits

    {{limits}}

    ## When the bot fails

    A syntax error, a missing `decide`, an exception, an invalid move or a reply after the deadline stops the bot and its snake is out for the rest of the match. The check of the version names the error, with the line or the turn where it happened.

    ## Checks and rounds

    1. Every version you submit plays a full 60-turn check against three reference snakes (`apple-chaser-v1`, `space-keeper-v1`, `hunter-v1`). You get its result and a replay.
    2. Make a version that passed its check **active**: only the active version plays ranked rounds.
    3. Rounds put all active bots into matches of four; reference snakes fill the empty seats. A round runs every hour when a new version became active, and at the end there is a final.
    """
  end

  def task(_depot_dash, locale) do
    intro =
      case locale do
        "ru" ->
          "Один файл на Python 3.13 с функцией `decide(observation)`, которая каждый ход возвращает `{\"move\": \"north\" | \"south\" | \"west\" | \"east\" | \"wait\"}`. В наблюдении есть `you` (`position`, `cargo`, `score`), все `players`, монеты `coins` с `amount`, склады `depots`, активный `bonus_depot` и `bonus_remaining`."

        "es" ->
          "Un archivo de Python 3.13 que define `decide(observation)` y devuelve `{\"move\": \"north\" | \"south\" | \"west\" | \"east\" | \"wait\"}` cada turno. La observación incluye `you` (`position`, `cargo`, `score`), todos los `players`, las `coins` con su `amount`, los `depots`, el `bonus_depot` activo y `bonus_remaining`."

        "zh" ->
          "一个定义了 `decide(observation)` 的 Python 3.13 文件，每回合返回 `{\"move\": \"north\" | \"south\" | \"west\" | \"east\" | \"wait\"}`。观察数据包括 `you`（`position`、`cargo`、`score`）、所有 `players`、带 `amount` 的 `coins`、`depots`、当前的 `bonus_depot` 和 `bonus_remaining`。"

        _ ->
          "One Python 3.13 file that defines `decide(observation)` and returns `{\"move\": \"north\" | \"south\" | \"west\" | \"east\" | \"wait\"}` each turn. The observation has `you` (`position`, `cargo`, `score`), all `players`, the `coins` with their `amount`, the `depots`, the active `bonus_depot` and `bonus_remaining`."
      end

    "#{intro}\n\n{{limits}}\n"
  end
end
