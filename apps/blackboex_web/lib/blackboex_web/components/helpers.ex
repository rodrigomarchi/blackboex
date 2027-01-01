defmodule BlackboexWeb.Components.Helpers do
  @moduledoc """
  Utility functions shared across components: JS commands and i18n helpers.
  """
  use Gettext, backend: BlackboexWeb.Gettext

  alias Phoenix.LiveView.JS

  # The commands are `struct()` in the specs: `JS.t()` is opaque, and Dialyzer rejects it for
  # functions that return what the untyped functions of `JS` do

  @doc "Shows an element with a fade-in transition."
  @spec show(struct(), String.t()) :: struct()
  def show(js \\ %JS{}, selector) do
    JS.show(js,
      to: selector,
      time: 300,
      transition:
        {"transition-all ease-out duration-300",
         "opacity-0 translate-y-4 sm:translate-y-0 sm:scale-95",
         "opacity-100 translate-y-0 sm:scale-100"}
    )
  end

  @doc "Hides an element with a fade-out transition."
  @spec hide(struct(), String.t()) :: struct()
  def hide(js \\ %JS{}, selector) do
    JS.hide(js,
      to: selector,
      time: 200,
      transition:
        {"transition-all ease-in duration-200", "opacity-100 translate-y-0 sm:scale-100",
         "opacity-0 translate-y-4 sm:translate-y-0 sm:scale-95"}
    )
  end

  @doc "What to say when the policy refuses something."
  @spec not_authorized() :: String.t()
  def not_authorized, do: "Not authorized. Your role does not allow it: ask an admin."

  @doc "Translates an error message using gettext."
  @spec translate_error({String.t(), keyword()}) :: String.t()
  def translate_error({msg, opts}) do
    if count = opts[:count] do
      BlackboexWeb.Gettext
      |> Gettext.dngettext("errors", msg, msg, count, opts)
      |> String.replace("(s)", if(count == 1, do: "", else: "s"))
    else
      Gettext.dgettext(BlackboexWeb.Gettext, "errors", msg, opts)
    end
  end

  @doc "All the errors of a changeset, as sentences. The slug comes from the name, which has its own error."
  @spec format_changeset_errors(Ecto.Changeset.t()) :: String.t()
  def format_changeset_errors(changeset) do
    errors = Ecto.Changeset.traverse_errors(changeset, &translate_error/1)
    errors = if Map.has_key?(errors, :name), do: Map.delete(errors, :slug), else: errors

    Enum.map_join(errors, " ", fn {field, messages} ->
      "The #{field |> to_string() |> String.replace("_", " ")} #{Enum.join(messages, ", ")}."
    end)
  end

  # Scoped path helpers for org/project-aware navigation

  @doc "Builds an org-scoped path from the current scope."
  @spec org_path(map(), String.t()) :: String.t()
  def org_path(%{organization: org}, suffix \\ ""), do: "/orgs/#{org.slug}#{suffix}"

  @doc "Builds a project-scoped path from the current scope."
  @spec project_path(map(), String.t()) :: String.t()
  def project_path(%{organization: org, project: project}, suffix) when not is_nil(project),
    do: "/orgs/#{org.slug}/projects/#{project.slug}#{suffix}"

  def project_path(%{organization: _org} = scope, _suffix), do: org_path(scope, "/projects")

  @doc "A path with only the parameters that say something: no empty ones, and no first page."
  @spec with_params(String.t(), keyword()) :: String.t()
  def with_params(path, params) do
    params =
      Enum.reject(params, fn {name, value} ->
        value in [nil, ""] or {name, value} == {:page, 1}
      end)

    if params == [], do: path, else: "#{path}?#{URI.encode_query(params)}"
  end

  @doc "Where a page opens, inside its project. The guide is only to read, and the others to edit."
  @spec page_path(Blackboex.Pages.Page.t()) :: String.t()
  def page_path(%{slug: slug, sample_uuid: nil}), do: "/pages/#{slug}/edit"
  def page_path(%{slug: slug}), do: "/pages/#{slug}"

  @doc "The address that other systems call to start a flow."
  @spec webhook_url(Blackboex.Flows.Flow.t()) :: String.t()
  def webhook_url(flow) do
    BlackboexWeb.Endpoint.url() <>
      "/webhooks/flows/#{flow.organization_id}/#{flow.project_id}/#{flow.slug}"
  end

  @doc "The path that other systems call to use an API."
  @spec api_path(map(), map(), map()) :: String.t()
  def api_path(org, project, api), do: "/api/#{org.slug}/#{project.slug}/#{api.slug}"

  @doc "The page of the guide that explains the screen of a path."
  @spec guide_path(map(), String.t() | nil) :: String.t()
  def guide_path(scope, current_path),
    do: org_path(scope, "/guide?" <> URI.encode_query(screen: screen(current_path)))

  @doc "The screen of a path, without its organization and project: `/tables/new`."
  @spec screen(String.t() | nil) :: String.t()
  def screen(nil), do: "/"

  def screen(path) do
    case String.replace(path, ~r{^/orgs/[^/]+(/projects/(?!new(/|$))[^/]+(?=/|$))?}, "") do
      "" -> "/"
      screen -> screen
    end
  end
end
