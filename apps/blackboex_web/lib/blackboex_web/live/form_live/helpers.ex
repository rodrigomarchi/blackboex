defmodule BlackboexWeb.FormLive.Helpers do
  @moduledoc "What the pages of the forms share: finding the form of the URL, its address and dialogs."

  @behaviour BlackboexWeb.Hooks.ConfirmDialog

  import Phoenix.LiveView, only: [push_navigate: 2, put_flash: 3]

  alias Blackboex.Interfaces
  alias Blackboex.Interfaces.Interface
  alias BlackboexWeb.Components.Helpers

  @doc "Calls `fun` with the form of the project, or goes back to the list."
  @spec with_form(
          Phoenix.LiveView.Socket.t(),
          String.t(),
          (Interface.t() -> Phoenix.LiveView.Socket.t())
        ) :: Phoenix.LiveView.Socket.t()
  def with_form(socket, id, fun) do
    scope = socket.assigns.current_scope

    case Interfaces.get(scope.project.id, "form", id) do
      nil ->
        socket
        |> put_flash(:error, "Form not found.")
        |> push_navigate(to: Helpers.project_path(scope, "/forms"))

      form ->
        fun.(form)
    end
  end

  @doc "The public address."
  @spec form_url(Interface.t()) :: String.t()
  def form_url(form), do: "#{BlackboexWeb.Endpoint.url()}/f/#{form.token}"

  @doc "The two pages of a form, for `link_tabs`."
  @spec tabs(String.t(), Interface.t(), non_neg_integer()) :: [map()]
  def tabs(base, form, answers) do
    [
      %{key: :design, label: "Design", icon: "hero-paint-brush", path: "#{base}/#{form.id}"},
      %{
        key: :answers,
        label: "Answers",
        icon: "hero-inbox",
        path: "#{base}/#{form.id}/answers",
        count: answers
      }
    ]
  end

  @impl true
  def build_confirm("delete_form", params) do
    %{
      title: "Delete #{params["name"]}?",
      description:
        "Its link stops working. The flow stays, and so do the answers in its history.",
      variant: :danger,
      confirm_label: "Delete form",
      event: "delete_form",
      meta: Map.take(params, ["id"])
    }
  end

  def build_confirm(_action, _params), do: nil
end
