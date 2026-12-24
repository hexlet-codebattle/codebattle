# AI Advisor (Bug Advisor)

The **AI Advisor** is an in-game AI mentorship feature for Codebattle designed around a **BYOK (Bring Your Own Key)** architecture. Instead of providing automated code completion or full solutions, the AI Advisor acts as a programming mentor ("Bug Advisor"): when a player's test run fails, they can request a diagnostic hint. The AI inspects the problem description, user code, and failing test output, localizes the bug to a specific line in the editor, and offers high-level guidance without revealing solution code.

---

## 1. Key Principles & Core Philosophy

### Mentorship Model (Strict Hinting)
- **No Solution Code**: The AI Engine is strictly forbidden from providing code snippets longer than one line or returning complete solutions.
- **Root Cause Analysis**: The assistant pinpoints the physical cause of failure (e.g., off-by-one errors, type mismatches, missing edge case handling).
- **Structured Output**: Responses are returned as structured JSON containing line localization, failure description, and a guiding hint vector.

### Bring Your Own Key (BYOK) Architecture
- Players supply their own API keys for supported LLM providers.
- **Security & Privacy**: API keys are encrypted at rest using AES-GCM (256-bit) via `Codebattle.Crypto`. Keys are decrypted only in memory for the duration of a request and are never logged or exposed in error messages.

### Fair Play & Competitive Balance
- **Quota Limit**: Maximum **10 hints per player** per game.
- **Cooldown**: Mandatory **8-second cooldown** between consecutive hint requests.
- **Opponent Awareness**: Real-time channel broadcasts inform the opponent when a player requests, receives, or dismisses an AI hint.
- **Tournament Control**: Organizers can enable or disable AI assistance (`use_ai` flag) on games and tournaments.
- **Replay Recording**: All AI interactions are stored in the game's Playbook for post-match review and replay analysis.

---

## 2. Supported LLM Providers

The AI Proxy supports a wide range of LLM providers:

| Provider | Type / Protocol | Default Model | API Endpoint Override |
| :--- | :--- | :--- | :--- |
| **OpenAI** | `openai` | `gpt-4o-mini` | `https://api.openai.com/v1/chat/completions` |
| **Anthropic Claude** | `anthropic` | `claude-3-5-sonnet` | `https://api.anthropic.com/v1/messages` |
| **Google Gemini** | `gemini` | `gemini-2.0-flash` | Native Gemini v1beta API |
| **OpenRouter** | `openai` | `openai/gpt-4o-mini` | `https://openrouter.ai/api/v1/chat/completions` |
| **DeepSeek** | `openai` | `deepseek-chat` | `https://api.deepseek.com/v1/chat/completions` |
| **Custom** | `custom` | Custom model | Custom OpenAI-compatible URL |

---

## 3. System Architecture

```
                                  +-----------------------+
                                  |   Monaco Editor /     |
                                  | React UI (Game Room)  |
                                  +-----------+-----------+
                                              |
                                      Websocket (Phoenix Channel)
                                              |
                                              v
+-----------------------------------------------------------------------------------+
| Elixir / Phoenix Backend                                                          |
|                                                                                   |
|  +--------------------+    +----------------------+    +-----------------------+  |
|  | GameChannel        |--->| Codebattle.AI.Advisor|--->| Codebattle.AI.Proxy   |  |
|  | (Quota / Cooldown) |    | (Prompt / Mentoring) |    | (BYOK HTTP Client)    |  |
|  +--------------------+    +----------------------+    +-----------+-----------+  |
|            |                                                       |              |
|            | Broadcasts (Opponent UI)                              | Encrypted    |
|            v                                                       v API Key      |
|  +--------------------+                                +-----------------------+  |
|  | Playbook Recording |                                | User DB / Crypto      |  |
|  +--------------------+                                +-----------------------+  |
+-----------------------------------------------------------------------------------+
                                                                     |
                                                                     v
                                                          +---------------------+
                                                          | External LLM API    |
                                                          | (OpenAI/Anthropic/  |
                                                          |  Gemini/DeepSeek)   |
                                                          +---------------------+
```

---

## 4. Backend Components

### Data Schemas & Migrations
- `priv/repo/migrations/20261224130000_create_ai_connections.exs`:
  - `ai_connections` table stores per-user provider settings, active model, optional base URL, and `encrypted_api_key`.
- `priv/repo/migrations/20261224120000_add_use_ai_to_games_and_tournaments.exs`:
  - Adds `use_ai` (boolean, default: `true`) to `games` and `tournaments` tables.

### Modules (`lib/codebattle/ai/`)
1. **`Codebattle.AI.Advisor`**:
   - Constructs strict prompt payloads including task description, user code, language, failure output, and user question.
   - Enforces mentor output validation: parses JSON diagnostics and rejects responses containing multi-line solution code.
2. **`Codebattle.AI.Proxy`**:
   - Handles HTTP communication using `Req`.
   - Normalizes requests and responses across OpenAI, Anthropic, Gemini, OpenRouter, DeepSeek, and custom APIs.
   - Implements lightweight credentials verification (`dispatch_health_check` with `max_tokens: 1`).
3. **`Codebattle.AI.Config`**:
   - Reads provider and model configurations from `customizations` database storage.
   - Uses an ETS cache for fast runtime configuration access and invalidation.
4. **`Codebattle.User.AIConnection` & `Codebattle.User.AISettings`**:
   - Business logic for managing API keys, connection testing, upserting, and clearing active configurations.

---

## 5. Web Channel API (Real-Time Communication)

`CodebattleWeb.GameChannel` exposes websocket endpoints for AI assistance during active games:

### Channel Push Requests

#### `ai:request_hint`
- **Payload**: `%{ "prompt" => string, "line" => integer | nil }`
- **Checks**:
  1. Validates non-empty prompt and max prompt length limit (255 chars).
  2. Ensures `use_ai` is enabled for the current game.
  3. Checks player's remaining hint quota (max 10) and active cooldown.
  4. Verifies presence of a valid AI connection and API key.
- **Replies**:
  - `{:ok, %{ prompt_id: uuid, status: "processing", hint_quota_left: integer, cooldown_seconds: integer }}`
  - `{:error, %{ reason: string, message: string }}`

#### `ai:test_connection`
- **Payload**: `%{ "provider" => string, "model" => string, "api_key" => string, "api_url" => string | nil }`
- **Replies**: `{:ok, %{ status: "active" }}` or `{:error, %{ reason: atom, message: string }}`

### Room Broadcast Events

- `game:opponent_ai_processing`: Notifies opponent that a hint request is in progress.
- `game:opponent_ai_hint`: Broadcasts the generated diagnostic hint (location, issue, direction, target line, remaining quota, cooldown).
- `game:opponent_ai_dismiss_hint`: Broadcasts when a player closes their active hint popover.

---

## 6. Frontend & Monaco Editor Integration

The React frontend components reside in `frontend/src/features/game/components/ai/`:

### UI Components
- **`AIAdvisorBar.tsx`**: Bottom bar in the game room containing hint prompt input, remaining hint quota badge, active cooldown timer, and quick connection modal launcher.
- **`AIAdvisorContent.tsx`**: Renders the prompt form, active status indicators, and hint controls.
- **`AIProcessingPopover.tsx`**: Status indicator showing pending AI diagnostic requests.
- **`AISettingsModal.tsx`**: In-game modal dialog allowing players to configure provider, select model, enter API key, and test connectivity without leaving the match.
- **`AIAssistantSection.tsx`**: Profile settings tab (`/settings`) for managing AI credentials outside of matches.

### Monaco Editor Integration (`CodeEditor.tsx`)
- **Target Line Highlighting**: Highlights `target_line` with a dedicated CSS background class and gutter warning glyph.
- **Inline Popover Widget**: Renders an interactive inline popover attached directly under the target line in Monaco Editor displaying:
  - 🎯 **Location**: Line number and function context.
  - ⚠️ **Issue**: Summary of the defect.
  - 💡 **Direction**: Mentor hint vector.

---

## 7. Administration

A LiveView admin panel is available at `/admin/ai_config`:
- **Visual Provider Editor**: Form interface to add, edit, or remove providers, set default models, and configure endpoint overrides.
- **Raw JSON Config**: Editor for direct modification of the configuration payload stored in `customizations`.
- **Cache Control**: Clear ETS memory cache or restore standard default templates (OpenAI, Anthropic, Gemini, OpenRouter, DeepSeek).

---

## 8. Testing & Quality Assurance

- **ExUnit Test Coverage**: Comprehensive suite covering crypto encryption, AI connections, prompt validation, channel events, rate limiting, and LiveView administration.
- **HTTP Mocking**: `Codebattle.AI.TestHTTP` provides mock HTTP response injection for deterministic testing without external API calls.
- **Verification**: Evaluated via `make test` with ExCoveralls (>94% overall codebase coverage).
