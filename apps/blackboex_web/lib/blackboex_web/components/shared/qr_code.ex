defmodule BlackboexWeb.Components.Shared.QrCode do
  @moduledoc "A picture that a phone reads."
  use BlackboexWeb.Component

  alias BlackboexWeb.QrCode

  # The empty space around that a reader needs
  @around 4

  attr :text, :string, required: true, doc: "what the phone reads, at most 230 bytes"
  attr :label, :string, required: true, doc: "read by screen readers"
  attr :class, :any, default: nil

  @spec qr_code(map()) :: Phoenix.LiveView.Rendered.t()
  def qr_code(assigns) do
    %{size: size, dark: dark} = QrCode.encode(assigns.text)
    path = for {row, column} <- dark, do: "M#{column + @around} #{row + @around}h1v1h-1z"
    assigns = assign(assigns, side: size + 2 * @around, path: Enum.join(path))

    ~H"""
    <svg
      viewBox={"0 0 #{@side} #{@side}"}
      role="img"
      aria-label={@label}
      shape-rendering="crispEdges"
      class={classes(["size-48 rounded-lg bg-white text-black", @class])}
    >
      <path d={@path} fill="currentColor" />
    </svg>
    """
  end
end
