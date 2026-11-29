defmodule Codebattle.Vibe.Client do
  @moduledoc """
  HTTP client for the stateless VibeBattle runner. `run/2` sends a match and gets the result and
  the `.vibe` recording back in the same response; Codebattle stores everything.
  """

  # Longest match wall time (20 s) plus sandbox start-up and cleanup.
  @run_timeout 60_000

  def child_spec do
    tls =
      for {key, variable} <- [
            cacertfile: "VIBE_RUNNER_CA_FILE",
            certfile: "VIBE_RUNNER_CERT_FILE",
            keyfile: "VIBE_RUNNER_KEY_FILE"
          ],
          value = System.get_env(variable),
          do: {key, String.to_charlist(value)}

    {Finch, name: CodebattleVibeHTTP, pools: %{default: [size: 8, conn_opts: [transport_opts: tls]]}}
  end

  def configured?, do: is_binary(url()) and is_binary(token())

  @doc "Games the runner implements: engine, rules version, built-in bots, actions and turn limits."
  def games, do: json_request(:get, "/internal/v1/games")

  @doc "Plays the match and returns the runner's outcome, with the recording as base64 in `recording.data`."
  def run(id, spec), do: json_request(:post, "/internal/v1/matches/#{id}", spec, @run_timeout)

  def decode(recording, from, limit) do
    path = "/internal/v1/timeline/decode?from_turn=#{from}&limit=#{limit}"
    with {:ok, body} <- request(:post, path, recording, "application/octet-stream"), do: Jason.decode(body)
  end

  defp json_request(method, path, data \\ nil, timeout \\ 5_000) do
    with {:ok, body} <- request(method, path, data && Jason.encode!(data), "application/json", timeout),
         {:ok, %{} = decoded} <- Jason.decode(body) do
      {:ok, decoded}
    else
      {:ok, _} -> {:error, :invalid_response}
      error -> error
    end
  end

  defp request(method, path, body, content_type, timeout \\ 5_000) do
    with address when is_binary(address) <- url(),
         secret when is_binary(secret) <- token(),
         true <- trusted_address?(URI.parse(address)) do
      headers = [{"authorization", "Bearer " <> secret}, {"content-type", content_type}]
      connection = Finch.build(method, String.trim_trailing(address, "/") <> path, headers, body)

      case Finch.request(connection, CodebattleVibeHTTP, receive_timeout: timeout, pool_timeout: 2_000) do
        {:ok, %Finch.Response{status: status, body: body}} when status in 200..299 and byte_size(body) <= 1_048_576 ->
          {:ok, body}

        {:ok, %Finch.Response{status: status}} ->
          {:error, status}

        {:error, _} ->
          {:error, :transport}
      end
    else
      _ -> {:error, :unconfigured}
    end
  end

  @doc false
  # Plain http only to loopback, a Kubernetes Service in the cluster (`vibebattle`,
  # `vibebattle.default.svc.cluster.local`) or, in dev, the container host; anything else needs https.
  def trusted_address?(%URI{scheme: "https", host: host}), do: is_binary(host) and host != ""

  def trusted_address?(%URI{scheme: "http", host: host}) when is_binary(host) do
    host in ["localhost", "127.0.0.1", "::1"] or cluster_service?(host) or
      (Application.get_env(:codebattle, :env) == :dev and host in ["host.containers.internal", "host.docker.internal"])
  end

  def trusted_address?(_uri), do: false

  defp cluster_service?(host) do
    Regex.match?(~r/\A[a-z0-9]([a-z0-9-]*[a-z0-9])?\z/, host) or
      Regex.match?(~r/\A[a-z0-9-]+\.[a-z0-9-]+\.svc(\.cluster\.local)?\z/, host)
  end

  defp url, do: Application.get_env(:codebattle, :vibe_runner_url) || System.get_env("VIBE_RUNNER_URL")
  defp token, do: Application.get_env(:codebattle, :vibe_runner_token) || System.get_env("VIBE_RUNNER_TOKEN")
end
