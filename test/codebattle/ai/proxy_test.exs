defmodule Codebattle.AI.ProxyTest do
  use ExUnit.Case, async: false

  alias Codebattle.AI.Proxy
  alias Codebattle.AI.TestHTTP

  setup do
    Application.put_env(:codebattle, Proxy, http_client: TestHTTP)
    on_exit(fn -> Application.delete_env(:codebattle, Proxy) end)
    :ok
  end

  describe "verify_credentials/3" do
    test "returns active for a 200 response" do
      TestHTTP.set_response({:ok, 200, %{}})

      assert {:ok, %{status: :active, provider: "openai", model: "gpt-4o-mini"}} =
               Proxy.verify_credentials("openai", "sk-test", "gpt-4o-mini")

      request = TestHTTP.last_request()
      assert request.url == "https://api.openai.com/v1/chat/completions"
      assert request.body["max_tokens"] == 1
    end

    test "maps 401 to unauthorized" do
      TestHTTP.set_response({:ok, 401, %{}})
      assert {:error, :unauthorized, "Invalid API key"} = Proxy.verify_credentials("openai", "bad", "gpt-4o-mini")
    end

    test "maps 404 to model_not_found" do
      TestHTTP.set_response({:ok, 404, %{}})

      assert {:error, :model_not_found, message} =
               Proxy.verify_credentials("openai", "sk-test", "missing-model")

      assert message =~ "missing-model"
    end

    test "maps 429 to rate_limited" do
      TestHTTP.set_response({:ok, 429, %{}})

      assert {:error, :rate_limited, "Quota or rate limit exceeded"} =
               Proxy.verify_credentials("openai", "sk-test", "gpt-4o-mini")
    end

    test "maps network errors" do
      TestHTTP.set_response({:error, :timeout})
      assert {:error, :network_error, _message} = Proxy.verify_credentials("openai", "", "gpt-4o-mini")
    end

    test "builds provider-specific health check requests" do
      TestHTTP.set_response({:ok, 200, %{}})

      assert {:ok, _} = Proxy.verify_credentials("anthropic", "sk-ant", "claude-3-5-sonnet")
      request = TestHTTP.last_request()
      assert request.url == "https://api.anthropic.com/v1/messages"
      assert request.body["max_tokens"] == 1
      assert Enum.any?(request.headers, fn {name, value} -> name == "x-api-key" and value == "sk-ant" end)

      assert {:ok, _} = Proxy.verify_credentials("gemini", "gm-key", "gemini-1.5-flash")
      request = TestHTTP.last_request()
      assert request.url == "https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash:generateContent"
      assert request.body["generationConfig"]["maxOutputTokens"] == 1
      assert Enum.any?(request.headers, fn {name, value} -> name == "x-goog-api-key" and value == "gm-key" end)

      assert {:ok, _} = Proxy.verify_credentials("openrouter", "or-key", "openai/gpt-4o-mini")
      request = TestHTTP.last_request()
      assert request.url == "https://openrouter.ai/api/v1/chat/completions"

      assert {:ok, _} = Proxy.verify_credentials("deepseek", "ds-key", "deepseek-chat")
      request = TestHTTP.last_request()
      assert request.url == "https://api.deepseek.com/v1/chat/completions"
    end

    test "rejects unsupported providers" do
      assert {:error, :unsupported_provider, _message} = Proxy.verify_credentials("unknown", "key", "model")
    end
  end

  describe "request_hint/6" do
    test "normalizes an OpenAI response" do
      TestHTTP.set_response({:ok, 200, %{"choices" => [%{"message" => %{"content" => "hello"}}]}})

      assert {:ok, "hello"} = Proxy.request_hint("openai", "sk-test", "gpt-4o-mini", "system", "user")
    end

    test "normalizes an Anthropic response" do
      TestHTTP.set_response(
        {:ok, 200, %{"content" => [%{"type" => "text", "text" => "hello "}, %{"type" => "text", "text" => "world"}]}}
      )

      assert {:ok, "hello world"} = Proxy.request_hint("anthropic", "sk-ant", "claude-3-5-sonnet", "system", "user")

      request = TestHTTP.last_request()
      assert request.body["system"] == "system"
      assert request.body["messages"] == [%{"role" => "user", "content" => "user"}]
    end

    test "normalizes a Gemini response" do
      TestHTTP.set_response({:ok, 200, %{"candidates" => [%{"content" => %{"parts" => [%{"text" => "gemini answer"}]}}]}})

      assert {:ok, "gemini answer"} = Proxy.request_hint("gemini", "gm-key", "gemini-1.5-flash", "system", "user")

      request = TestHTTP.last_request()
      assert request.body["system_instruction"] == %{"parts" => [%{"text" => "system"}]}
    end

    test "normalizes an OpenRouter response" do
      TestHTTP.set_response({:ok, 200, %{"choices" => [%{"message" => %{"content" => "router answer"}}]}})

      assert {:ok, "router answer"} = Proxy.request_hint("openrouter", "or-key", "openai/gpt-4o-mini", "system", "user")
    end

    test "returns an error for an empty response" do
      TestHTTP.set_response({:ok, 200, %{"choices" => []}})

      assert {:error, :invalid_response, _message} =
               Proxy.request_hint("openai", "sk-test", "gpt-4o-mini", "system", "user")
    end

    test "maps provider errors" do
      TestHTTP.set_response({:ok, 401, %{}})
      assert {:error, :unauthorized, _message} = Proxy.request_hint("openai", "sk-test", "gpt-4o-mini", "system", "user")

      TestHTTP.set_response({:ok, 429, %{}})
      assert {:error, :rate_limited, _message} = Proxy.request_hint("openai", "sk-test", "gpt-4o-mini", "system", "user")

      TestHTTP.set_response({:error, :timeout})
      assert {:error, :network_error, _message} = Proxy.request_hint("openai", "", "gpt-4o-mini", "system", "user")

      TestHTTP.set_response({:ok, 500, %{}})

      assert {:error, :provider_error, _message} =
               Proxy.request_hint("openai", "sk-test", "gpt-4o-mini", "system", "user")
    end

    test "rejects unsupported providers" do
      assert {:error, :unsupported_provider, _message} = Proxy.request_hint("nope", "key", "model", "system", "user")
    end
  end
end
