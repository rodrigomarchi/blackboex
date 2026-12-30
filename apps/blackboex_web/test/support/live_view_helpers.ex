defmodule BlackboexWeb.LiveViewHelpers do
  @moduledoc """
  Shared helpers for LiveView tests.

  Imported automatically via `ConnCase` — available in all web tests.
  """

  import Phoenix.ConnTest, only: [get: 2]
  import Phoenix.LiveViewTest
  import ExUnit.Assertions

  alias Blackboex.Projects.Project
  alias Blackboex.Repo

  @endpoint BlackboexWeb.Endpoint

  @doc "Assert that a CSS selector (optionally with text) exists in the view."
  @spec assert_has(Phoenix.LiveViewTest.View.t(), String.t(), String.t() | nil) :: true
  def assert_has(view, selector, text \\ nil) do
    assert has_element?(view, selector, text)
  end

  @doc "Assert that a CSS selector (optionally with text) does NOT exist in the view."
  @spec refute_has(Phoenix.LiveViewTest.View.t(), String.t(), String.t() | nil) :: false
  def refute_has(view, selector, text \\ nil) do
    refute has_element?(view, selector, text)
  end

  @doc "Waits for what the screen runs in the background to show an element."
  @spec wait_until(Phoenix.LiveViewTest.View.t(), String.t()) :: true
  def wait_until(view, selector) do
    Enum.find_value(1..100, fn _try ->
      if has_element?(view, selector), do: true, else: Process.sleep(20) && nil
    end) || flunk("#{selector} did not appear in:\n#{render(view)}")
  end

  @doc "The address of a screen in the project where the user of `conn` goes after the login."
  @spec home(Plug.Conn.t(), String.t()) :: String.t()
  def home(conn, screen \\ ""),
    do:
      (conn
       |> Phoenix.ConnTest.dispatch(BlackboexWeb.Endpoint, :get, "/")
       |> Phoenix.ConnTest.redirected_to()) <> screen

  @doc "The address of a project, or of a screen of it. Accepts the project or anything inside it."
  @spec project_url(map(), String.t()) :: String.t()
  def project_url(subject, screen \\ "")

  def project_url(%Project{} = project, screen) do
    project = Repo.preload(project, :organization)
    "/orgs/#{project.organization.slug}/projects/#{project.slug}#{screen}"
  end

  def project_url(%{project_id: project_id}, screen),
    do: Project |> Repo.get!(project_id) |> project_url(screen)

  @doc "The address of a tab of the editor of an API."
  @spec api_editor(map(), String.t()) :: String.t()
  def api_editor(api, tab), do: project_url(api, "/apis/#{api.slug}/edit/#{tab}")

  @doc "The address of the editor of a flow."
  @spec flow_editor(map()) :: String.t()
  def flow_editor(flow), do: project_url(flow, "/flows/#{flow.id}/edit")

  @doc "Opens a flow in its editor and selects a step, whose data the canvas sends."
  @spec open_step(Plug.Conn.t(), map(), String.t(), map()) :: Phoenix.LiveViewTest.View.t()
  def open_step(conn, flow, type, data) do
    {:ok, view, _html} = live(conn, flow_editor(flow))
    render_hook(view, "node_selected", %{"id" => "n2", "type" => type, "data" => data})
    view
  end

  @doc "The path that other systems call to use an API, and what comes after it."
  @spec api_call(map(), String.t()) :: String.t()
  def api_call(api, rest \\ "") do
    %{organization: organization, project: project} =
      Repo.preload(api, [:organization, :project])

    "/api/#{organization.slug}/#{project.slug}/#{api.slug}#{rest}"
  end
end
