defmodule Codebattle.AI.TestHTTP do
  @moduledoc false
  # Test double for `Codebattle.AI.Proxy.HTTP`: the response is configured per test.

  @key {__MODULE__, :response}
  @last_key {__MODULE__, :last_request}

  def set_response(response) do
    :persistent_term.put(@key, response)
    :persistent_term.erase(@last_key)
    :ok
  end

  def last_request, do: :persistent_term.get(@last_key, nil)

  def post(url, headers, body, opts) do
    :persistent_term.put(@last_key, %{url: url, headers: headers, body: body, opts: opts})

    case :persistent_term.get(@key, {:error, :not_configured}) do
      fun when is_function(fun, 4) -> fun.(url, headers, body, opts)
      response -> response
    end
  end
end
