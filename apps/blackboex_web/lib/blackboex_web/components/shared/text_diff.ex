defmodule BlackboexWeb.Components.Shared.TextDiff do
  @moduledoc """
  The lines that changed in a text: the ones that left in red, the new ones in green. Long parts
  that did not change are folded.
  """
  use BlackboexWeb.Component

  # Lines without changes that stay around a change
  @context 2

  attr :lines, :list, required: true, doc: "`{:eq | :ins | :del, lines}` tuples, in order"
  attr :wrap, :boolean, default: false, doc: "breaks long lines, for text and not code"
  attr :class, :any, default: nil
  attr :rest, :global

  @spec text_diff(map()) :: Phoenix.LiveView.Rendered.t()
  def text_diff(assigns) do
    last = length(assigns.lines) - 1

    rows =
      assigns.lines
      |> Enum.with_index()
      |> Enum.flat_map(fn {{kind, lines}, index} ->
        rows(kind, lines, index == 0, index == last)
      end)

    assigns = assign(assigns, :rows, rows)

    ~H"""
    <div
      class={
        classes(["overflow-x-auto rounded-md border bg-muted/20 py-1 font-mono text-xs", @class])
      }
      {@rest}
    >
      <div class={if @wrap, do: "w-full", else: "w-max min-w-full"}>
        <div :for={{kind, text} <- @rows} class={["flex", row_class(kind)]} data-change={kind}>
          <span class="w-6 shrink-0 select-none text-center opacity-70" aria-hidden="true">
            {sign(kind)}
          </span>
          <span :if={kind == :fold} class="py-0.5 pr-3 font-sans text-2xs">{text}</span>
          <span
            :if={kind != :fold}
            class={[
              "pr-3",
              if(@wrap, do: "min-w-0 whitespace-pre-wrap break-words", else: "whitespace-pre")
            ]}
          >{text}</span>
        </div>
      </div>
    </div>
    """
  end

  defp rows(:eq, lines, first?, last?) do
    top = if first?, do: 0, else: @context
    bottom = if last?, do: 0, else: @context
    folded = length(lines) - top - bottom

    if folded > 1 do
      Enum.map(Enum.take(lines, top), &{:eq, &1}) ++
        [{:fold, "#{folded} lines without changes"}] ++
        Enum.map(Enum.take(lines, -bottom), &{:eq, &1})
    else
      Enum.map(lines, &{:eq, &1})
    end
  end

  defp rows(kind, lines, _first?, _last?), do: Enum.map(lines, &{kind, &1})

  defp row_class(:ins), do: "bg-success/10 text-success-foreground"
  defp row_class(:del), do: "bg-destructive/15 text-foreground"
  defp row_class(:fold), do: "my-0.5 bg-muted/40 text-muted-foreground"
  defp row_class(:eq), do: "text-muted-foreground"

  defp sign(:ins), do: "+"
  defp sign(:del), do: "−"
  defp sign(:fold), do: "⋯"
  defp sign(:eq), do: ""
end
