defmodule Codebattle.AI.Proxy do
  @moduledoc """
  BYOK LLM proxy: talks to OpenAI, Anthropic, Google Gemini and OpenRouter with the
  user's own API key and normalizes the different request/response contracts.

  API keys are only ever held in memory for the duration of a request; they are
  never logged and never returned in error messages.
  """

  alias Codebattle.AI.Config

  @timeout 10_000
  def providers, do: Config.provider_ids() ++ ["custom"]

  @doc """
  Sends a lightweight test ping (max_tokens: 1) to verify API key validity and model access.
  Returns {:ok, %{status: :active, provider: provider, model: model}} or {:error, reason, message}.
  """
  def verify_credentials(provider, api_key, model, opts \\ [])

  def verify_credentials(provider, api_key, model, opts) do
    case dispatch_health_check(provider, api_key, model, opts) do
      {:ok, 200, _body} ->
        {:ok, %{status: :active, provider: provider, model: model}}

      other ->
        map_error(other, model)
    end
  end

  @doc """
  Sends a prompt to the selected provider and returns the raw assistant text.
  """
  def request_hint(provider, api_key, model, system_prompt, user_prompt, opts \\ [])

  def request_hint(provider, api_key, model, system_prompt, user_prompt, opts) do
    case Config.get_provider_details(provider) do
      nil ->
        {:error, :unsupported_provider, "Unsupported provider"}

      provider_info ->
        body = request_body(provider_info, model, system_prompt, user_prompt, max_tokens(opts))
        url = request_url(provider_info, model, opts)
        headers = request_headers(provider_info, api_key)

        case post(url, headers, body, opts) do
          {:ok, 200, response_body} ->
            parse_provider_response(provider_info, response_body)

          other ->
            map_error(other, model)
        end
    end
  end

  @doc false
  def dispatch_health_check(provider, api_key, model, opts \\ [])

  def dispatch_health_check(provider, api_key, model, opts) do
    case Config.get_provider_details(provider) do
      nil ->
        {:error, :unsupported_provider}

      provider_info ->
        url = request_url(provider_info, model, opts)
        headers = request_headers(provider_info, api_key)
        body = health_check_body(provider_info, model)
        post(url, headers, body, opts)
    end
  end

  defp parse_provider_response(provider_info, response_body) do
    case extract_text(provider_info, response_body) do
      {:ok, text} when is_binary(text) and text != "" ->
        {:ok, text}

      _ ->
        {:error, :invalid_response, "Provider returned an empty response"}
    end
  end

  defp map_error({:ok, 401, _body}, _model), do: {:error, :unauthorized, "Invalid API key"}

  defp map_error({:ok, 402, _body}, _model),
    do: {:error, :payment_required, "Payment required or free quota exceeded for this provider"}

  defp map_error({:ok, 403, _body}, _model), do: {:error, :unauthorized, "Invalid API key"}

  defp map_error({:ok, 404, _body}, model) do
    {:error, :model_not_found, "Model #{model} is not available for this key"}
  end

  defp map_error({:ok, 429, _body}, _model), do: {:error, :rate_limited, "Quota or rate limit exceeded"}

  defp map_error({:ok, status, _body}, _model) do
    {:error, :provider_error, "Provider returned HTTP #{status}"}
  end

  defp map_error({:error, :unsupported_provider}, _model) do
    {:error, :unsupported_provider, "Unsupported provider"}
  end

  defp map_error({:error, reason}, _model) do
    {:error, :network_error, network_error_message(reason)}
  end

  defp post(url, headers, body, opts) do
    client = Keyword.get(opts, :http_client, http_client())

    client.post(url, headers, body, timeout: @timeout)
  rescue
    exception ->
      {:error, exception}
  catch
    kind, reason ->
      {:error, {kind, reason}}
  end

  defp http_client do
    :codebattle
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:http_client, Codebattle.AI.Proxy.HTTP)
  end

  defp max_tokens(opts), do: Keyword.get(opts, :max_tokens, 512)

  defp request_url(%{type: "custom"}, _model, opts) do
    case Keyword.get(opts, :api_url) do
      url when is_binary(url) and url != "" -> url
      _ -> "https://api.openai.com/v1/chat/completions"
    end
  end

  defp request_url(%{type: "gemini"}, model, _opts) do
    "https://generativelanguage.googleapis.com/v1beta/models/#{URI.encode(model)}:generateContent"
  end

  defp request_url(%{api_url: url}, _model, _opts) when is_binary(url) and url != "" do
    url
  end

  defp request_headers(%{type: "anthropic"}, api_key) do
    [
      {"x-api-key", api_key},
      {"anthropic-version", "2023-06-01"},
      {"content-type", "application/json"}
    ]
  end

  defp request_headers(%{type: "gemini"}, api_key) do
    [
      {"x-goog-api-key", api_key},
      {"content-type", "application/json"}
    ]
  end

  defp request_headers(_provider_info, api_key) do
    [
      {"authorization", "Bearer #{api_key}"},
      {"content-type", "application/json"}
    ]
  end

  defp request_body(%{type: "anthropic"}, model, system_prompt, user_prompt, max_tokens) do
    %{
      "model" => model,
      "max_tokens" => max_tokens,
      "system" => system_prompt,
      "messages" => [%{"role" => "user", "content" => user_prompt}]
    }
  end

  defp request_body(%{type: "gemini"}, model, system_prompt, user_prompt, max_tokens) do
    %{
      "model" => model,
      "system_instruction" => %{"parts" => [%{"text" => system_prompt}]},
      "contents" => [%{"role" => "user", "parts" => [%{"text" => user_prompt}]}],
      "generationConfig" => %{"maxOutputTokens" => max_tokens}
    }
  end

  defp request_body(_provider_info, model, system_prompt, user_prompt, max_tokens) do
    %{
      "model" => model,
      "max_tokens" => max_tokens,
      "messages" => [
        %{"role" => "system", "content" => system_prompt},
        %{"role" => "user", "content" => user_prompt}
      ]
    }
  end

  defp health_check_body(%{type: "anthropic"}, model) do
    %{
      "model" => model,
      "max_tokens" => 1,
      "messages" => [%{"role" => "user", "content" => "ping"}]
    }
  end

  defp health_check_body(%{type: "gemini"}, model) do
    %{
      "model" => model,
      "contents" => [%{"role" => "user", "parts" => [%{"text" => "ping"}]}],
      "generationConfig" => %{"maxOutputTokens" => 1}
    }
  end

  defp health_check_body(_provider_info, model) do
    %{
      "model" => model,
      "max_tokens" => 1,
      "messages" => [%{"role" => "user", "content" => "ping"}]
    }
  end

  defp extract_text(%{type: "anthropic"}, %{"content" => content}) when is_list(content) do
    text =
      content
      |> Enum.filter(&(is_map(&1) and &1["type"] == "text"))
      |> Enum.map_join("", & &1["text"])

    {:ok, text}
  end

  defp extract_text(%{type: "gemini"}, %{"candidates" => [%{"content" => %{"parts" => parts}} | _]})
       when is_list(parts) do
    text = Enum.map_join(parts, "", &Map.get(&1, "text", ""))
    {:ok, text}
  end

  defp extract_text(_provider_info, %{"choices" => [%{"message" => %{"content" => content}} | _]})
       when is_binary(content) do
    {:ok, content}
  end

  defp extract_text(_provider, _body), do: :error

  defp network_error_message(%{__exception__: true} = exception), do: Exception.message(exception)
  defp network_error_message(reason) when is_binary(reason), do: reason
  defp network_error_message(reason), do: inspect(reason)
end

defmodule Codebattle.AI.Proxy.HTTP do
  @moduledoc false

  @spec post(String.t(), [{String.t(), String.t()}], map(), keyword()) ::
          {:ok, integer(), term()} | {:error, term()}
  def post(url, headers, body, opts) do
    timeout = Keyword.get(opts, :timeout, 10_000)

    request_opts = [
      headers: headers,
      json: body,
      receive_timeout: timeout,
      connect_options: [timeout: timeout],
      retry: false
    ]

    case Req.post(url, request_opts) do
      {:ok, %Req.Response{status: status, body: response_body}} ->
        {:ok, status, response_body}

      {:error, reason} ->
        {:error, reason}
    end
  end
end
