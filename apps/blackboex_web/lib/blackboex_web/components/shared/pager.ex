defmodule BlackboexWeb.Components.Shared.Pager do
  @moduledoc "Previous and next, under a long list. It is not there when everything fits in one page."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button

  attr :page, :integer, required: true
  attr :pages, :integer, required: true
  attr :path, :any, required: true, doc: "receives the number of a page"

  @spec pager(map()) :: Phoenix.LiveView.Rendered.t()
  def pager(assigns) do
    ~H"""
    <div
      :if={@pages > 1}
      class="flex items-center justify-between border-t bg-card px-4 py-2 text-xs text-muted-foreground"
    >
      <span class="tabular-nums">Page {@page} of {@pages}</span>
      <div class="flex gap-1">
        <.button
          variant="outline"
          size="compact"
          patch={@page > 1 && @path.(@page - 1)}
          disabled={@page == 1}
        >
          Previous
        </.button>
        <.button
          variant="outline"
          size="compact"
          patch={@page < @pages && @path.(@page + 1)}
          disabled={@page >= @pages}
        >
          Next
        </.button>
      </div>
    </div>
    """
  end

  @doc "The page of a URL parameter. The first one when it is missing or wrong."
  @spec read_page(term()) :: pos_integer()
  def read_page(text) do
    case is_binary(text) and Integer.parse(text) do
      {page, ""} when page in 1..1_000_000 -> page
      _none_or_wrong -> 1
    end
  end
end
