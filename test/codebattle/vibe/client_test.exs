defmodule Codebattle.Vibe.ClientTest do
  use ExUnit.Case, async: true

  alias Codebattle.Vibe.Client

  defp trusted?(url), do: Client.trusted_address?(URI.parse(url))

  test "allows https anywhere and plain http to loopback or an in-cluster Service" do
    assert trusted?("https://runner.example.com")
    assert trusted?("http://127.0.0.1:4007")
    assert trusted?("http://localhost:4007")
    assert trusted?("http://vibebattle")
    assert trusted?("http://vibebattle.default.svc.cluster.local")
    assert trusted?("http://vibebattle.default.svc")
  end

  test "rejects plain http to public hosts and odd schemes" do
    refute trusted?("http://runner.example.com")
    refute trusted?("http://10.0.0.5.nip.io")
    refute trusted?("ftp://vibebattle")
    refute trusted?("vibebattle")
  end
end
