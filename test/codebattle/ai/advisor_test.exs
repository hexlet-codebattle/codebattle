defmodule Codebattle.AI.AdvisorTest do
  use Codebattle.DataCase, async: false

  alias Codebattle.AI.Advisor
  alias Codebattle.AI.Proxy
  alias Codebattle.AI.TestHTTP

  describe "system_prompt/0 and /1" do
    test "forbids full solutions and code snippets longer than one line" do
      prompt = Advisor.system_prompt(:bug_advisor)

      assert prompt =~ "Bug Advisor"
      assert prompt =~ "NEVER provide full solution code or code snippets longer than 1 line"
      assert prompt =~ "target_line"
      assert prompt =~ "location"
      assert prompt =~ "issue"
      assert prompt =~ "direction"
      assert prompt =~ "JSON"
    end
  end

  describe "build_prompt/5 and /6" do
    test "includes the mode, task, language, code, test output and question" do
      prompt =
        Advisor.build_prompt(
          "Sum two numbers",
          "def sum(a, b), do: a",
          "elixir",
          "expected 4, got 3",
          "Why?",
          :bug_advisor
        )

      assert prompt =~ "Mode: bug_advisor"
      assert prompt =~ "Task Specification: Sum two numbers"
      assert prompt =~ "Language: elixir"
      assert prompt =~ "def sum(a, b), do: a"
      assert prompt =~ "expected 4, got 3"
      assert prompt =~ "User Question: Why?"
    end
  end

  describe "parse_response/1" do
    test "parses a valid JSON diagnostic" do
      text =
        ~s|{"target_line": 14, "location": "Line 14, Enum.reduce", "issue": "Off-by-one in accumulator", "direction": "Check the initial value of the accumulator."}|

      assert {:ok, diagnostic} = Advisor.parse_response(text)
      assert diagnostic.target_line == 14
      assert diagnostic.location == "Line 14, Enum.reduce"
      assert diagnostic.issue == "Off-by-one in accumulator"
      assert diagnostic.direction == "Check the initial value of the accumulator."
    end

    test "parses JSON wrapped in a code fence" do
      text =
        ~s(```json\n{"target_line": 3, "location": "Line 3", "issue": "Type mismatch", "direction": "Consider the return type."}\n```)

      assert {:ok, diagnostic} = Advisor.parse_response(text)
      assert diagnostic.target_line == 3
    end

    test "parses JSON surrounded by prose" do
      text =
        ~s(Here is the hint:\n{"target_line": 7, "location": "Line 7", "issue": "Loop never ends", "direction": "Check the loop bound."}\nGood luck!)

      assert {:ok, diagnostic} = Advisor.parse_response(text)
      assert diagnostic.target_line == 7
    end

    test "accepts a numeric target_line encoded as a string" do
      text =
        ~s|{"target_line": "9", "location": "Line 9", "issue": "Null dereference", "direction": "Can the value be nil?"}|

      assert {:ok, diagnostic} = Advisor.parse_response(text)
      assert diagnostic.target_line == 9
    end

    test "rejects invalid JSON" do
      assert {:error, :invalid_json, _message} = Advisor.parse_response("not json at all")
    end

    test "rejects missing diagnostic fields" do
      text = ~s|{"target_line": 1, "location": "Line 1"}|
      assert {:error, :invalid_diagnostic, _message} = Advisor.parse_response(text)
    end

    test "rejects a response containing a multi-line code snippet" do
      text =
        Jason.encode!(%{
          "target_line" => 2,
          "location" => "Line 2",
          "issue" => "Wrong return",
          "direction" => "Try this:\n```python\ndef solution(a, b):\n    return a + b\n```"
        })

      assert {:error, :mentor_rule_violation, message} = Advisor.parse_response(text)
      assert message =~ "rejected"
    end

    test "rejects a response with several lines of code without fences" do
      text =
        Jason.encode!(%{
          "target_line" => 2,
          "location" => "Line 2",
          "issue" => "Wrong return",
          "direction" => "const a = 1;\nconst b = 2;\nreturn a + b;"
        })

      assert {:error, :mentor_rule_violation, _message} = Advisor.parse_response(text)
    end

    test "allows prose that spans several lines" do
      text =
        Jason.encode!(%{
          "target_line" => 2,
          "location" => "Line 2, solution",
          "issue" => "The accumulator starts at one instead of zero.",
          "direction" => "Think about what the first iteration adds.\nAlso check the empty input case."
        })

      assert {:ok, _diagnostic} = Advisor.parse_response(text)
    end

    test "rejects non-binary input" do
      assert {:error, :invalid_response, _message} = Advisor.parse_response(nil)
    end
  end

  describe "request_hint/5" do
    setup do
      Application.put_env(:codebattle, Proxy, http_client: TestHTTP)
      on_exit(fn -> Application.delete_env(:codebattle, Proxy) end)
      :ok
    end

    test "calls the provider and returns the parsed diagnostic" do
      response_body = %{
        "choices" => [
          %{
            "message" => %{
              "content" =>
                ~s|{"target_line": 4, "location": "Line 4, solve", "issue": "Off by one", "direction": "Check the index."}|
            }
          }
        ]
      }

      TestHTTP.set_response({:ok, 200, response_body})

      params = %{
        task: "Sum",
        code: "def solve(a), do: a",
        lang: "elixir",
        test_output: "expected 2 got 1",
        user_prompt: "why?"
      }

      assert {:ok, diagnostic} = Advisor.request_hint("openai", "sk-test", "gpt-4o-mini", params)
      assert diagnostic.target_line == 4

      request = TestHTTP.last_request()
      assert request.url == "https://api.openai.com/v1/chat/completions"
      assert request.body["model"] == "gpt-4o-mini"
      assert Enum.any?(request.headers, fn {name, value} -> name == "authorization" and value == "Bearer sk-test" end)
    end

    test "propagates provider errors" do
      TestHTTP.set_response({:ok, 429, %{}})

      params = %{task: "Sum", code: "", lang: "elixir", test_output: "", user_prompt: "why?"}

      assert {:error, :rate_limited, _message} = Advisor.request_hint("openai", "sk-test", "gpt-4o-mini", params)
    end
  end
end
