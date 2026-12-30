defmodule BlackboexWeb.Components.Interfaces.PagePicture do
  @moduledoc "A small drawing of a page for people, for its card in a list."
  use BlackboexWeb.Component

  alias Blackboex.Interfaces

  attr :interface, :map, required: true, doc: "with its flow"

  @spec page_picture(map()) :: Phoenix.LiveView.Rendered.t()
  def page_picture(%{interface: %{kind: "chat"}} = assigns) do
    ~H"""
    <p class="truncate text-2xs font-semibold">{@interface.title}</p>
    <p class="w-4/5 truncate rounded-md rounded-tl-none border bg-background px-1.5 py-1 text-2xs leading-none text-muted-foreground">
      {@interface.greeting}
    </p>
    <p class="ml-auto w-3/5 truncate rounded-md rounded-br-none bg-primary px-1.5 py-1 text-2xs leading-none text-primary-foreground">
      {List.first(@interface.suggestions) || "…"}
    </p>
    """
  end

  def page_picture(assigns) do
    assigns = assign(assigns, :fields, Enum.take(Interfaces.fields(assigns.interface), 2))

    ~H"""
    <p class="truncate text-2xs font-semibold">{@interface.title}</p>
    <div
      :for={field <- @fields}
      class="h-3 truncate rounded-sm border bg-background px-1 text-2xs leading-none text-muted-foreground/60"
    >
      <span class="sr-only">{field.label}</span>
    </div>
    <div class="h-3 rounded-sm bg-primary" />
    """
  end
end
