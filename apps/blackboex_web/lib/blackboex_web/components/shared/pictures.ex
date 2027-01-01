defmodule BlackboexWeb.Components.Shared.Pictures do
  @moduledoc """
  Small pictures of what is inside a flow, an API, a playground and a page. The cards of the lists
  show them, and so do the ways to start.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Shared.ThingCard, only: [preview_sheet: 1]

  alias BlackboexWeb.FlowLive.EditHelpers

  # Of each step in the drawing of a flow
  @box %{width: 46, height: 26, gap_x: 20, gap_y: 12}
  @drawing %{width: 300, height: 104}

  attr :definition, :map, required: true, doc: "with its nodes and edges"

  @doc "The steps of a flow and how they connect, each one with the color of its type."
  @spec flow_picture(map()) :: Phoenix.LiveView.Rendered.t()
  def flow_picture(%{definition: %{"nodes" => [_first | _others]}} = assigns) do
    draw(assigns)
  end

  def flow_picture(assigns) do
    ~H"""
    <p class="self-center rounded-lg border border-dashed px-4 py-2 text-xs text-muted-foreground">
      No steps yet
    </p>
    """
  end

  defp draw(assigns) do
    boxes = boxes(assigns.definition["nodes"])
    width = @box.width + Enum.max(Enum.map(boxes, & &1.x))
    height = @box.height + Enum.max(Enum.map(boxes, & &1.y))
    by_id = Map.new(boxes, &{&1.id, &1})

    lines =
      for edge <- assigns.definition["edges"] || [],
          from = by_id[edge["source"]],
          to = by_id[edge["target"]],
          do: line(from, to)

    assigns =
      assign(assigns,
        boxes: boxes,
        lines: lines,
        view: view(max(width, @drawing.width), max(height, @drawing.height), width, height)
      )

    ~H"""
    <svg
      viewBox={@view}
      class="h-full w-full py-2"
      role="presentation"
      data-role="flow-picture"
      data-steps={length(@boxes)}
    >
      <path
        :for={line <- @lines}
        d={line}
        fill="none"
        class="stroke-muted-foreground/60"
        stroke-width="1.5"
      />
      <g :for={box <- @boxes} transform={"translate(#{box.x} #{box.y})"}>
        <rect width="46" height="26" rx="6" class="fill-card stroke-border" />
        <rect x="6" y="7" width="12" height="12" rx="3.5" fill={box.color} />
        <rect x="23" y="9" width="17" height="3" rx="1.5" class="fill-muted-foreground/60" />
        <rect x="23" y="15" width="10" height="3" rx="1.5" class="fill-muted-foreground/30" />
      </g>
    </svg>
    """
  end

  # The real places are far from each other. In the picture, only their order matters
  defp boxes(nodes) do
    columns = order(nodes, "x", 150)
    rows = order(nodes, "y", 60)
    types = EditHelpers.node_type_map()

    for node <- nodes do
      %{
        id: node["id"],
        x: columns[place(node, "x", 150)] * (@box.width + @box.gap_x),
        y: rows[place(node, "y", 60)] * (@box.height + @box.gap_y),
        color: get_in(types, [node["type"], :color]) || "#6b7280"
      }
    end
  end

  defp order(nodes, axis, step) do
    nodes
    |> Enum.map(&place(&1, axis, step))
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.with_index()
    |> Map.new()
  end

  defp place(node, axis, step), do: round((get_in(node, ["position", axis]) || 0) / step)

  defp line(from, to) do
    {x1, y1} = {from.x + @box.width, from.y + div(@box.height, 2)}
    {x2, y2} = {to.x, to.y + div(@box.height, 2)}
    bend = max(div(abs(x2 - x1), 2), 10)
    "M#{x1} #{y1} C#{x1 + bend} #{y1} #{x2 - bend} #{y2} #{x2} #{y2}"
  end

  # Small flows stay in the middle, and not as big as the card
  defp view(view_width, view_height, width, height) do
    x = div(width - view_width, 2)
    y = div(height - view_height, 2)
    "#{x - 1} #{y - 1} #{view_width + 2} #{view_height + 2}"
  end

  attr :method, :string, required: true
  attr :path, :string, default: nil
  attr :response, :any, required: true, doc: "an example of what it gives, or nothing"

  @doc "How an API is called, and the start of what it gives."
  @spec api_picture(map()) :: Phoenix.LiveView.Rendered.t()
  def api_picture(assigns) do
    assigns = assign(assigns, :lines, json_lines(assigns.response))

    ~H"""
    <.preview_sheet class="max-w-72 font-mono text-2xs leading-4">
      <p class="flex items-center gap-1.5 border-b pb-1.5">
        <span class="shrink-0 rounded-sm bg-accent-blue/15 px-1 font-semibold text-accent-blue">
          {@method}
        </span>
        <span class="truncate">{@path || "/your-address"}</span>
      </p>
      <p
        :for={line <- @lines}
        class="truncate whitespace-pre pt-px text-muted-foreground"
        phx-no-format
      >{line}</p>
    </.preview_sheet>
    """
  end

  defp json_lines(response) when response in [nil, %{}], do: ["No example of an answer yet"]

  defp json_lines(response),
    do: response |> Jason.encode!(pretty: true) |> String.split("\n") |> Enum.take(4)

  attr :code, :string, required: true

  @doc "The first lines of some code."
  @spec code_picture(map()) :: Phoenix.LiveView.Rendered.t()
  def code_picture(assigns) do
    lines = (assigns.code || "") |> String.split("\n") |> Enum.reject(&(String.trim(&1) == ""))
    assigns = assign(assigns, :lines, Enum.take(lines, 5))

    ~H"""
    <.preview_sheet class="max-w-72 font-mono text-2xs leading-4">
      <p :if={@lines == []} class="pb-4 text-muted-foreground">Nothing here yet</p>
      <p
        :for={line <- @lines}
        class={["truncate whitespace-pre", comment?(line) && "text-muted-foreground"]}
        phx-no-format
      >{line}</p>
    </.preview_sheet>
    """
  end

  defp comment?(line), do: String.starts_with?(String.trim_leading(line), "#")

  attr :content, :string, required: true
  attr :class, :any, default: nil

  @doc "A page seen from far: its titles, its lists and its text, without the words."
  @spec paper_picture(map()) :: Phoenix.LiveView.Rendered.t()
  def paper_picture(assigns) do
    assigns = assign(assigns, :lines, assigns.content |> lines() |> Enum.take(7))

    ~H"""
    <span
      class={
        classes([
          "flex h-12 w-10 shrink-0 flex-col gap-[3px] overflow-hidden rounded-sm border bg-background p-1.5",
          @class
        ])
      }
      aria-hidden="true"
    >
      <span
        :for={line <- @lines}
        class={["h-[3px] shrink-0 rounded-full", bar(line)]}
      />
    </span>
    """
  end

  defp bar(%{kind: :title}), do: "w-3/5 bg-accent-sky"
  defp bar(%{kind: :item}), do: "ml-1 w-3/5 bg-muted-foreground/40"
  defp bar(%{text: text}) when byte_size(text) < 30, do: "w-2/5 bg-muted-foreground/40"
  defp bar(_text), do: "w-full bg-muted-foreground/40"

  attr :content, :string, required: true

  @doc "The first lines of a page, to read."
  @spec page_picture(map()) :: Phoenix.LiveView.Rendered.t()
  def page_picture(assigns) do
    assigns = assign(assigns, :lines, assigns.content |> lines() |> Enum.take(5))

    ~H"""
    <.preview_sheet class="max-w-72 text-2xs leading-4">
      <p :if={@lines == []} class="pb-4 text-muted-foreground">Nothing here yet</p>
      <p
        :for={line <- @lines}
        class={[
          "truncate",
          line.kind == :title && "font-semibold",
          line.kind == :item && "pl-2 text-muted-foreground before:mr-1 before:content-['•']",
          line.kind == :text && "text-muted-foreground"
        ]}
      >
        {line.text}
      </p>
    </.preview_sheet>
    """
  end

  @doc "The first words of a page, without its titles."
  @spec excerpt(String.t() | nil) :: String.t() | nil
  def excerpt(content) do
    Enum.find_value(lines(content), fn line -> if line.kind != :title, do: line.text end)
  end

  # The lines of a page that have words, without the marks of Markdown
  defp lines(content) do
    (content || "")
    |> String.slice(0, 2_000)
    |> String.split("\n")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 =~ ~r/^(```.*|[-|: ]*|!\[.*|<.*)$/))
    |> Enum.map(&read/1)
    |> Enum.reject(&(&1.text == ""))
  end

  defp read("#" <> title), do: %{kind: :title, text: words(String.trim_leading(title, "#"))}

  defp read(line) do
    case Regex.run(~r/^(?:[-*+]|\d+\.)(?: \[[ x]\])? (.*)$/, line) do
      [_line, text] -> %{kind: :item, text: words(text)}
      nil -> %{kind: :text, text: words(line)}
    end
  end

  defp words(text) do
    text
    |> String.replace(~r/\[([^\]]*)\]\([^)]*\)/, "\\1")
    |> String.replace(~r/[*`]+/, "")
    |> String.replace(~r/[>|]+/, " ")
    |> plain_characters()
    |> String.replace(~r/\s+/, " ")
    |> String.trim()
  end

  # The editor writes them like this in Markdown
  defp plain_characters(text) do
    for {code, character} <- [
          {"&lt;", "<"},
          {"&gt;", ">"},
          {"&quot;", "\""},
          {"&#39;", "'"},
          {"&nbsp;", " "},
          {"&amp;", "&"}
        ],
        reduce: text,
        do: (text -> String.replace(text, code, character))
  end
end
