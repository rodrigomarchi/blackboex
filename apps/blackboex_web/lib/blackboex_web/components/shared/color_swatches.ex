defmodule BlackboexWeb.Components.Shared.ColorSwatches do
  @moduledoc """
  The colors that a page for people can have. `<.color_swatches>` chooses one: it sends `event`
  with `field` and `value`. `scope_class/1` paints all that is inside: buttons, links and focus
  use the color in place of the one of the platform.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon

  # Dark text, because these colors are bright
  @colors %{
    "blue" => "[--primary:var(--accent-blue)] [--ring:var(--accent-blue)]",
    "violet" => "[--primary:var(--accent-violet)] [--ring:var(--accent-violet)]",
    "emerald" => "[--primary:var(--accent-emerald)] [--ring:var(--accent-emerald)]",
    "teal" => "[--primary:var(--accent-teal)] [--ring:var(--accent-teal)]",
    "amber" => "[--primary:var(--accent-amber)] [--ring:var(--accent-amber)]",
    "orange" => "[--primary:var(--accent-orange)] [--ring:var(--accent-orange)]",
    "rose" => "[--primary:var(--accent-rose)] [--ring:var(--accent-rose)]"
  }

  @spec scope_class(String.t()) :: String.t()
  def scope_class(color),
    do: "[--primary-foreground:var(--background)] " <> (@colors[color] || @colors["blue"])

  # The same as in app.css, for a page that does not have it
  @css %{
    "dark" => %{
      "blue" => "217 91% 65%",
      "violet" => "258 90% 72%",
      "emerald" => "160 84% 45%",
      "teal" => "172 66% 55%",
      "amber" => "38 92% 55%",
      "orange" => "25 95% 58%",
      "rose" => "347 77% 55%"
    },
    "light" => %{
      "blue" => "217 85% 45%",
      "violet" => "258 65% 52%",
      "emerald" => "160 84% 26%",
      "teal" => "174 80% 25%",
      "amber" => "32 95% 33%",
      "orange" => "21 90% 38%",
      "rose" => "347 77% 42%"
    }
  }

  @doc "The color in CSS, for another site, with the look of the page."
  @spec css_color(String.t(), String.t()) :: String.t()
  def css_color(color, look), do: "hsl(#{@css[look][color]})"

  attr :colors, :list, required: true
  attr :selected, :string, required: true
  attr :event, :string, required: true
  attr :field, :string, default: "color"
  attr :label, :string, default: "Color"

  @spec color_swatches(map()) :: Phoenix.LiveView.Rendered.t()
  def color_swatches(assigns) do
    ~H"""
    <div class="flex flex-wrap gap-2" role="radiogroup" aria-label={@label}>
      <button
        :for={color <- @colors}
        type="button"
        role="radio"
        aria-checked={to_string(color == @selected)}
        aria-label={String.capitalize(color)}
        title={String.capitalize(color)}
        phx-click={@event}
        phx-value-field={@field}
        value={color}
        class={[
          scope_class(color),
          "flex size-8 items-center justify-center rounded-full bg-primary text-primary-foreground transition-transform hover:scale-110 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 focus-visible:ring-offset-background"
        ]}
      >
        <.icon :if={color == @selected} name="hero-check-mini" class="size-4" />
      </button>
    </div>
    """
  end
end
