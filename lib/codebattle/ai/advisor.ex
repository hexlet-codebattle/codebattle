defmodule Codebattle.AI.Advisor do
  @moduledoc """
  Mentor prompt engine for the AI Assistant.

  Supports different assistant modes, starting with `:bug_advisor` for classic battles.
  Builds the strict mentor prompt and validates the LLM response so it stays a
  hint and never a full solution.
  """

  alias Codebattle.AI.Proxy

  @default_mode :bug_advisor
  @supported_modes [:bug_advisor]

  @system_prompts %{
    bug_advisor: """
    You are an expert programming mentor in Codebattle operating in "Bug Advisor" mode.
    Your goal is to inspect the user's code and failed test output and point out the root cause of the bug.

    STRICT RULES:
    1. NEVER provide full solution code or code snippets longer than 1 line.
    2. Explain the physical cause of failure (e.g., edge case handling, off-by-one, type mismatch, integer overflow).
    3. Localize the failure to a specific line number and method/function name.
    4. Return output strictly formatted as JSON:
       {
         "target_line": 14,
         "location": "Line 14, Enum.reduce",
         "issue": "Concise physical description of the flaw",
         "direction": "Hint vector or guiding question (NO CODE)"
       }
    """
  }

  def default_mode, do: @default_mode
  def supported_modes, do: @supported_modes

  def system_prompt(mode \\ @default_mode) do
    mode_key = normalize_mode(mode)
    Map.get(@system_prompts, mode_key, @system_prompts[@default_mode])
  end

  def build_prompt(task_desc, code, lang, test_output, user_prompt, mode \\ @default_mode) do
    mode_key = normalize_mode(mode)

    """
    Mode: #{mode_key}
    Task Specification: #{task_desc}
    Language: #{lang}
    User Code:
    ```
    #{code}
    ```
    Last Test Failure Output:
    #{test_output}
    User Question: #{user_prompt}
    """
  end

  @doc """
  Builds the prompt, calls the provider through `Codebattle.AI.Proxy` and parses
  the response into a normalized diagnostic map.

  Returns `{:ok, %{target_line: integer, location: String.t(), issue: String.t(), direction: String.t()}}`
  or `{:error, reason, message}`.
  """
  def request_hint(provider, api_key, model, params, opts \\ []) do
    mode = normalize_mode(Map.get(params, :mode) || Map.get(params, "mode") || @default_mode)
    prompt = build_prompt(params.task, params.code, params.lang, params.test_output, params.user_prompt, mode)
    system_prompt = system_prompt(mode)

    case Proxy.request_hint(provider, api_key, model, system_prompt, prompt, opts) do
      {:ok, text} -> parse_response(text, mode)
      error -> error
    end
  end

  @doc """
  Parses the LLM text into a diagnostic map and enforces the mentor rules.
  """
  def parse_response(text, _mode \\ @default_mode)

  def parse_response(text, _mode) when is_binary(text) do
    with {:ok, json} <- extract_json(text),
         {:ok, diagnostic} <- normalize_diagnostic(json),
         :ok <- validate_mentor_rules(diagnostic) do
      {:ok, diagnostic}
    else
      {:error, reason} -> {:error, reason, error_message(reason)}
    end
  end

  def parse_response(_text, _mode), do: {:error, :invalid_response, "Empty AI response"}

  def normalize_mode(mode) when is_atom(mode), do: mode

  def normalize_mode(mode) when is_binary(mode) do
    case String.trim(mode) do
      "bug_advisor" -> :bug_advisor
      _ -> @default_mode
    end
  end

  def normalize_mode(_), do: @default_mode

  @doc """
  Rejects responses that contain code snippets longer than one line.
  """
  def validate_mentor_rules(%{direction: direction, issue: issue}) do
    if code_snippet_too_long?(direction) or code_snippet_too_long?(issue) do
      {:error, :mentor_rule_violation}
    else
      :ok
    end
  end

  defp code_snippet_too_long?(text) when is_binary(text) do
    String.contains?(text, "```") or multi_line_code?(text)
  end

  defp code_snippet_too_long?(_text), do: false

  # A response may be a few lines of prose, but a block of several lines that look like
  # a code snippet is a solution in disguise.
  defp multi_line_code?(text) do
    text
    |> String.split("\n")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.count(&code_line?/1) > 1
  end

  defp code_line?(line) do
    Regex.match?(
      ~r/^\s*(def |defp |fn |function |func |return |if |else |for |while |const |let |var |[{}]|[a-zA-Z_][a-zA-Z0-9_]*\s*=)/,
      line
    ) or
      Regex.match?(~r/[;{}]\s*$/, line)
  end

  defp extract_json(text) do
    candidate = text |> String.trim() |> strip_code_fence()

    case Jason.decode(candidate) do
      {:ok, json} when is_map(json) -> {:ok, json}
      _ -> extract_json_substring(candidate)
    end
  end

  defp extract_json_substring(candidate) do
    case Regex.run(~r/\{.*\}/s, candidate) do
      [json_text] -> decode_json_object(json_text)
      _ -> {:error, :invalid_json}
    end
  end

  defp decode_json_object(text) do
    case Jason.decode(text) do
      {:ok, json} when is_map(json) -> {:ok, json}
      _ -> {:error, :invalid_json}
    end
  end

  defp strip_code_fence(text) do
    text
    |> String.replace(~r/^```(?:json)?\s*/i, "")
    |> String.replace(~r/\s*```$/, "")
    |> String.trim()
  end

  defp normalize_diagnostic(json) do
    target_line = normalize_line(json["target_line"])
    location = normalize_string(json["location"])
    issue = normalize_string(json["issue"])
    direction = normalize_string(json["direction"])

    if is_integer(target_line) and location != "" and issue != "" and direction != "" do
      {:ok,
       %{
         target_line: target_line,
         location: location,
         issue: issue,
         direction: direction
       }}
    else
      {:error, :invalid_diagnostic}
    end
  end

  defp normalize_line(value) when is_integer(value) and value > 0, do: value
  defp normalize_line(value) when is_float(value) and value >= 1, do: trunc(value)

  defp normalize_line(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {line, _rest} when line > 0 -> line
      _ -> nil
    end
  end

  defp normalize_line(_value), do: nil

  defp normalize_string(value) when is_binary(value), do: String.trim(value)
  defp normalize_string(value) when is_list(value), do: value |> Enum.map_join(" ", &to_string/1) |> String.trim()
  defp normalize_string(nil), do: ""
  defp normalize_string(value), do: value |> to_string() |> String.trim()

  defp error_message(:invalid_json), do: "AI returned an invalid response"
  defp error_message(:invalid_diagnostic), do: "AI response is missing diagnostic fields"
  defp error_message(:mentor_rule_violation), do: "AI response contained solution code and was rejected"
end
