defmodule Blackboex.Knowledge.Reader.Pdf.Content do
  @moduledoc """
  The text of a page.

  A page is a drawing: each instruction puts some letters in a place. Nothing says where a word or a
  line ends, so the distance between the letters does.
  """

  alias Blackboex.Knowledge.Reader.Pdf.Font
  alias Blackboex.Knowledge.Reader.Pdf.Objects
  alias Blackboex.Knowledge.Reader.Pdf.Syntax

  # A drawing can have others inside
  @max_depth 10
  @longest_title 120
  @same {1, 0, 0, 1, 0, 0}

  @typep matrix :: {number(), number(), number(), number(), number(), number()}
  @typep point :: {number(), number()}
  @typep run :: %{from: point(), to: point(), size: float(), text: String.t()}

  @spec text(Objects.t(), map()) :: String.t()
  def text(file, page) do
    drawing =
      file
      |> Objects.get(page["Contents"])
      |> List.wrap()
      |> Enum.map_join("\n", &Objects.content(file, &1))

    state = %{
      file: file,
      resources: resources(file, page["Resources"]),
      depth: 0,
      place: @same,
      saved: [],
      line: @same,
      at: @same,
      font: Font.load(file, nil),
      size: 1,
      leading: 0,
      letter_space: 0,
      word_space: 0,
      stretch: 1,
      fonts: %{},
      runs: []
    }

    state |> draw(drawing, []) |> Map.fetch!(:runs) |> Enum.reverse() |> join()
  end

  defp resources(file, value) do
    case Objects.get(file, value) do
      %{} = resources -> resources
      _none -> %{}
    end
  end

  # ── Instructions ─────────────────────────────────────────────

  defp draw(state, data, values) do
    case Syntax.read(data) do
      :end -> state
      {{:word, "BI"}, rest} -> draw(state, skip_image(rest), [])
      {{:word, word}, rest} -> state |> follow(word, Enum.reverse(values)) |> draw(rest, [])
      {value, rest} -> draw(state, rest, [value | values])
    end
  end

  defp skip_image(data) do
    case Regex.split(~r/\sEI(?=\s|\z)/, data, parts: 2) do
      [_image, rest] -> rest
      [_no_end] -> ""
    end
  end

  defp follow(state, "q", _none), do: %{state | saved: [saved(state) | state.saved]}

  defp follow(%{saved: [last | saved]} = state, "Q", _none),
    do: state |> Map.merge(last) |> Map.put(:saved, saved)

  defp follow(state, "cm", [_, _, _, _, _, _] = values),
    do: %{state | place: multiply(matrix(values), state.place)}

  defp follow(state, "BT", _none), do: %{state | line: @same, at: @same}
  defp follow(state, "Tm", [_, _, _, _, _, _] = values), do: go(state, matrix(values))
  defp follow(state, "Td", [x, y]), do: move(state, x, y)
  defp follow(state, "TD", [x, y]) when is_number(y), do: move(%{state | leading: -y}, x, y)
  defp follow(state, "T*", _none), do: next_line(state)
  defp follow(state, "TL", [leading]) when is_number(leading), do: %{state | leading: leading}
  defp follow(state, "Tc", [space]) when is_number(space), do: %{state | letter_space: space}
  defp follow(state, "Tw", [space]) when is_number(space), do: %{state | word_space: space}

  defp follow(state, "Tz", [percent]) when is_number(percent),
    do: %{state | stretch: percent / 100}

  defp follow(state, "Tf", [{:name, name}, size]) when is_number(size),
    do: state |> font(name) |> Map.put(:size, size)

  defp follow(state, "Tj", [text]), do: show(state, text)
  defp follow(state, "TJ", [list]) when is_list(list), do: Enum.reduce(list, state, &show(&2, &1))
  defp follow(state, "'", [text]), do: state |> next_line() |> show(text)

  defp follow(state, "\"", [word, letter, text]) when is_number(word) and is_number(letter),
    do: %{state | word_space: word, letter_space: letter} |> next_line() |> show(text)

  defp follow(state, "Do", [{:name, name}]), do: inside(state, name)
  defp follow(state, _other, _values), do: state

  defp saved(state),
    do: Map.take(state, ~w(place font size leading letter_space word_space stretch)a)

  defp font(state, name) do
    fonts = Objects.get(state.file, state.resources["Font"]) || %{}
    value = fonts[name]
    loaded = Map.put_new_lazy(state.fonts, value, fn -> Font.load(state.file, value) end)
    %{state | fonts: loaded, font: loaded[value]}
  end

  defp inside(%{depth: depth} = state, _name) when depth >= @max_depth, do: state

  defp inside(state, name) do
    objects = Objects.get(state.file, state.resources["XObject"]) || %{}

    case Objects.get(state.file, objects[name]) do
      {:stream, %{"Subtype" => {:name, "Form"}} = info, _data} = form ->
        place =
          case Objects.get(state.file, info["Matrix"]) do
            [_, _, _, _, _, _] = values -> multiply(matrix(values), state.place)
            _none -> state.place
          end

        resources = Map.merge(state.resources, resources(state.file, info["Resources"]))

        inner =
          draw(
            %{state | place: place, resources: resources, depth: state.depth + 1, saved: []},
            Objects.content(state.file, form),
            []
          )

        %{state | runs: inner.runs, fonts: inner.fonts}

      _image ->
        state
    end
  end

  # ── Places ───────────────────────────────────────────────────

  @spec matrix([term()]) :: matrix()
  defp matrix(values),
    do: values |> Enum.map(&if(is_number(&1), do: &1, else: 0)) |> List.to_tuple()

  defp multiply({a, b, c, d, e, f}, {g, h, i, j, k, l}) do
    {a * g + b * i, a * h + b * j, c * g + d * i, c * h + d * j, e * g + f * i + k,
     e * h + f * j + l}
  end

  defp go(state, matrix), do: %{state | line: matrix, at: matrix}

  defp move(state, x, y) when is_number(x) and is_number(y),
    do: go(state, multiply({1, 0, 0, 1, x, y}, state.line))

  defp move(state, _x, _y), do: state

  defp next_line(state), do: move(state, 0, -state.leading)

  # ── Letters ──────────────────────────────────────────────────

  # A number between two texts pulls the next one closer, or pushes it away
  defp show(state, number) when is_number(number),
    do: advance(state, -number / 1000 * state.size * state.stretch)

  defp show(state, {:text, data}) do
    glyphs = Font.glyphs(state.font, data)

    width =
      for {_text, width, space?} <- glyphs, reduce: 0 do
        total ->
          space = if space?, do: state.word_space, else: 0
          total + (width * state.size + state.letter_space + space) * state.stretch
      end

    after_it = advance(state, width)
    {_a, _b, c, d, _e, _f} = here = multiply(state.at, state.place)

    run = %{
      from: point(here),
      to: after_it.at |> multiply(state.place) |> point(),
      size: abs(state.size) * :math.sqrt(c * c + d * d),
      text: Enum.map_join(glyphs, &elem(&1, 0))
    }

    if run.text == "", do: after_it, else: %{after_it | runs: [run | state.runs]}
  end

  defp show(state, _wrong), do: state

  defp advance(state, width),
    do: %{state | at: multiply({1, 0, 0, 1, width, 0}, state.at)}

  defp point({_a, _b, _c, _d, x, y}), do: {x, y}

  # ── Lines ────────────────────────────────────────────────────

  @spec join([run()]) :: String.t()
  defp join([]), do: ""

  defp join(runs) do
    body = body_size(runs)

    runs
    |> lines()
    |> Enum.map(&title(&1, body))
    |> join_titles()
    |> IO.iodata_to_binary()
    |> String.replace(~r/[ \t\x{A0}]+/u, " ")
    |> String.replace(~r/ ?\n ?/, "\n")
    |> String.replace(~r/\n{3,}/, "\n\n")
    # A word that did not fit in its line
    |> String.replace(~r/(\p{L})[-\x{2010}]\n(\p{Ll})/u, "\\1\\2")
    |> usual_letters()
    |> String.replace(~r/^.*[\x{0590}-\x{08FF}].*$/mu, &from_the_right/1)
  end

  # Some fonts have special letters for each place of a word, which nobody types in a search
  defp usual_letters(text) do
    String.replace(
      text,
      ~r/[\x{2E80}-\x{2FDF}\x{FB00}-\x{FDFF}\x{FE70}-\x{FEFC}]/u,
      &String.normalize(&1, :nfkc)
    )
  end

  # Hebrew and Arabic are drawn from the last letter to the first
  defp from_the_right(line) do
    right = count(line, ~r/[\x{0590}-\x{08FF}]/u)

    if right > count(line, ~r/\p{Latin}/u),
      do:
        ~r/[\p{Latin}\p{N}][\p{Latin}\p{N}.,:\/@_-]*/u
        |> Regex.replace(line, &String.reverse/1)
        |> String.reverse(),
      else: line
  end

  defp count(line, letters), do: letters |> Regex.scan(line) |> length()

  # `{what is before it, its text, the size of its letters}`
  defp lines([first | rest]) do
    {done, line, _last} =
      Enum.reduce(rest, {[], {"", first.text, first.size}, first}, fn run, {done, line, last} ->
        {before, text, size} = line

        case between(last, run) do
          "\n" <> _more = ending -> {[line | done], {ending, run.text, run.size}, run}
          space -> {done, {before, text <> space <> run.text, max(size, run.size)}, run}
        end
      end)

    Enum.reverse([line | done])
  end

  # The size that most letters have
  defp body_size(runs) do
    runs
    |> Enum.group_by(&round(&1.size * 2), &String.length(&1.text))
    |> Enum.max_by(fn {_size, lengths} -> Enum.sum(lengths) end)
    |> elem(0)
    |> Kernel./(2)
  end

  # Nothing says what a title is, but people see it: a short line with larger letters
  defp title({before, text, size}, body) do
    cond do
      size < body * 1.2 or String.length(text) > @longest_title or not (text =~ ~r/\p{L}{2}/u) ->
        {:text, before, text}

      size < body * 1.6 ->
        {:title, "## ", text}

      true ->
        {:title, "# ", text}
    end
  end

  defp join_titles([{:title, marks, text}, {:title, marks, more} | rest]),
    do: join_titles([{:title, marks, text <> " " <> more} | rest])

  defp join_titles([{:title, marks, text} | rest]),
    do: ["\n\n", marks, text, "\n\n" | join_titles(rest)]

  defp join_titles([{:text, before, text} | rest]), do: [before, text | join_titles(rest)]
  defp join_titles([]), do: []

  # `along` the line of the last letters, and `across` it
  defp between(last, run) do
    {{x1, y1}, {x2, y2}, {x, y}} = {last.from, last.to, run.from}
    length = :math.sqrt((x2 - x1) ** 2 + (y2 - y1) ** 2)
    {dx, dy} = if length > 0, do: {(x2 - x1) / length, (y2 - y1) / length}, else: {1, 0}
    along = (x - x2) * dx + (y - y2) * dy
    across = abs((x - x2) * dy - (y - y2) * dx)
    size = max(last.size, run.size)

    cond do
      across > size * 1.9 -> "\n\n"
      across > size * 0.5 or along < -size -> "\n"
      along > size * 0.17 -> " "
      true -> ""
    end
  end
end
