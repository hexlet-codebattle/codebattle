defmodule CodebattleWeb.AdminAIConfigIndexLiveTest do
  use CodebattleWeb.ConnCase, async: false

  alias Codebattle.AI.Config

  setup do
    Config.clear_cache()
    :ok
  end

  test "redirects non-admin user", %{conn: conn} do
    user = insert(:user)
    conn = conn |> log_in_user(user) |> get("/admin/ai_config")
    assert redirected_to(conn) == "/"
  end

  test "admin can access AI Config page and see title", %{conn: conn} do
    admin = insert(:admin)
    {:ok, view, html} = conn |> log_in_user(admin) |> live("/admin/ai_config")

    assert html =~ "AI Configuration"
    assert has_element?(view, "button", "Visual Provider Editor")
    assert has_element?(view, "button", "Raw JSON Config")
  end

  test "admin can switch tabs between visual and JSON", %{conn: conn} do
    admin = insert(:admin)
    {:ok, view, _html} = conn |> log_in_user(admin) |> live("/admin/ai_config")

    render_click(element(view, "button", "Raw JSON Config"))
    assert has_element?(view, "h2", "JSON Configuration Editor")

    render_click(element(view, "button", "Visual Provider Editor"))
    assert has_element?(view, "h2", "Configured Providers")
  end

  test "admin can add a new provider via visual form", %{conn: conn} do
    admin = insert(:admin)
    {:ok, view, _html} = conn |> log_in_user(admin) |> live("/admin/ai_config")

    render_click(element(view, "button", "Add Provider"))
    assert has_element?(view, "h3", "Add New Provider")

    render_submit(element(view, "form"), %{
      "provider" => %{
        "id" => "test_llm",
        "name" => "Test LLM",
        "type" => "openai",
        "api_url" => "https://api.test.com/v1",
        "default_model" => "test-v1",
        "models_text" => "test-v1, test-v2"
      }
    })

    assert "test_llm" in Config.provider_ids()
    details = Config.get_provider_details("test_llm")
    assert details.name == "Test LLM"
    assert details.model == "test-v1"
    assert details.models == ["test-v1", "test-v2"]
  end

  test "admin can delete a provider", %{conn: conn} do
    admin = insert(:admin)

    initial_config = %{
      "providers" => [
        %{"id" => "p1", "name" => "P1", "models" => ["m1"]},
        %{"id" => "p2", "name" => "P2", "models" => ["m2"]}
      ]
    }

    Config.update_config(initial_config)

    {:ok, view, _html} = conn |> log_in_user(admin) |> live("/admin/ai_config")

    assert Config.provider_ids() == ["p1", "p2"]

    render_click(element(view, "button[phx-click='delete_provider'][phx-value-index='0']"))

    assert Config.provider_ids() == ["p2"]
  end

  test "admin can save valid JSON and format JSON", %{conn: conn} do
    admin = insert(:admin)
    {:ok, view, _html} = conn |> log_in_user(admin) |> live("/admin/ai_config")

    render_click(element(view, "button", "Raw JSON Config"))

    json_payload = ~s({
      "providers": [
        {
          "id": "custom_json",
          "name": "Custom JSON Provider",
          "type": "openai",
          "models": ["m-1"],
          "default_model": "m-1"
        }
      ]
    })

    render_submit(element(view, "form"), %{"json_text" => json_payload})

    assert Config.provider_ids() == ["custom_json"]
  end

  test "admin can clear cache", %{conn: conn} do
    admin = insert(:admin)
    {:ok, view, _html} = conn |> log_in_user(admin) |> live("/admin/ai_config")

    assert render_click(element(view, "button", "Clear ETS Cache")) =~ "AI config cache cleared"
  end

  test "admin can load standard template", %{conn: conn} do
    admin = insert(:admin)
    {:ok, view, _html} = conn |> log_in_user(admin) |> live("/admin/ai_config")

    render_click(element(view, "header button[phx-click='load_template']"))
    assert "openai" in Config.provider_ids()
    assert "anthropic" in Config.provider_ids()
  end
end
