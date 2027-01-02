defmodule BlackboexWeb.ErrorHTML do
  @moduledoc """
  What a person sees when a page is not there, or when it fails. It never says whether the thing
  exists and is private, or does not exist. `:what` in the assigns changes the words: `:file`.
  """
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.EmptyState

  @spec render(String.t(), map()) :: Phoenix.LiveView.Rendered.t()
  def render(template, assigns) do
    status = template |> String.split(".") |> hd() |> String.to_integer()
    {icon, title, description} = words(status, assigns[:what])

    assigns =
      assign(%{__changed__: nil}, icon: icon, title: title, description: description)

    ~H"""
    <main class="flex min-h-screen items-center justify-center p-6" data-role="error-page">
      <.empty_state
        icon={@icon}
        title={@title}
        description={@description}
        class="w-full max-w-md"
      >
        <:actions>
          <.button variant="primary" href={~p"/"}>
            <.icon name="hero-home" class="mr-2 size-4" /> Go to the start
          </.button>
        </:actions>
      </.empty_state>
    </main>
    """
  end

  defp words(404, :file) do
    {"hero-paper-clip", "This file is not here",
     "Somebody deleted it, its address ended, or you cannot open it."}
  end

  defp words(404, _what) do
    {"hero-map", "This page is not here",
     "The address is wrong, somebody deleted it, or you cannot open it."}
  end

  defp words(status, _what) when status >= 500 do
    {"hero-wrench-screwdriver", "Something went wrong here",
     "It was not you. Try again in a moment."}
  end

  defp words(_status, _what) do
    {"hero-exclamation-triangle", "This did not work",
     "Go back, load the page again, and try once more."}
  end
end
