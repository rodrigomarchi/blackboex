defmodule Blackboex.Agent.Examples do
  @moduledoc """
  Examples of what an API must answer, written from the request before there is any code.

  The model writes them as JSON (`read/2`), and here they become tests (`add_to/2`), so nobody has to
  believe in tests that read the code. `decide/2` reads what another call said about the ones that the
  writer of the code does not agree with.

  In an answer, `null` is a field that is not there and `"*"` is any value.
  """

  alias Blackboex.LLM.Block

  @anything "*"
  @calls %{
    "crud" => ~w(handle_list handle_get handle_create handle_update handle_delete),
    "webhook" => ~w(handle_webhook)
  }
  @with_id ~w(handle_get handle_update handle_delete)
  @methods %{
    "handle" => "POST /",
    "handle_webhook" => "POST /",
    "handle_list" => "GET /",
    "handle_get" => "GET /:id",
    "handle_create" => "POST /",
    "handle_update" => "PUT /:id",
    "handle_delete" => "DELETE /:id"
  }
  # The ones that a person can send without an id of something that is already there
  @first_calls ~w(handle handle_webhook handle_create)
  # How many go in the docs
  @shown 3
  @test_file "/test/handler_test.ex"
  # Begins what compares the answers, and says that a file of tests is ours
  @compare ~s|  # The answer can have more fields than the example. nil is a field that is not there, and "*" any value\n|

  @type t :: %{
          name: String.t(),
          call: String.t(),
          id: String.t() | {:row, non_neg_integer()} | nil,
          input: map(),
          expected: map(),
          env: %{String.t() => String.t()},
          rows: [%{table: String.t(), values: map()}]
        }

  @type file :: %{path: String.t(), content: String.t(), file_type: String.t()}
  @type understood :: %{assumptions: [String.t()], examples: [t()]}

  @typedoc "The person only asked something, or wants what an API cannot do. Nothing changes."
  @type answered :: %{answer: String.t()}

  @doc "The functions that the handler of a template has."
  @spec calls(String.t() | nil) :: [String.t()]
  def calls(template_type), do: Map.get(@calls, template_type, ["handle"])

  # ── What the model wrote ───────────────────────────────────────

  @doc """
  The examples and the assumptions of what the model wrote, or its answer to a question. The problem is a
  sentence for the model.
  """
  @spec read(String.t(), String.t() | nil) ::
          {:ok, understood() | answered()} | {:error, String.t()}
  def read(answer, template_type) do
    with {:ok, %{"examples" => [_ | _] = list} = data} <- Block.json(answer),
         {:ok, examples} <- all(list, &example(&1, calls(template_type))),
         :ok <- different(examples) do
      {:ok, %{assumptions: texts(data["assumptions"]), examples: examples}}
    else
      {:ok, %{"answer" => <<_, _::binary>> = text} = data}
      when not is_map_key(data, "examples") ->
        {:ok, %{answer: text}}

      {:ok, _other} ->
        {:error, ~s(The answer needs "examples", a list with at least one.)}

      {:error, problem} ->
        {:error, problem}
    end
  end

  defp all(list, read) do
    Enum.reduce_while(list, {:ok, []}, fn item, {:ok, done} ->
      case read.(item) do
        {:ok, value} -> {:cont, {:ok, done ++ [value]}}
        {:error, problem} -> {:halt, {:error, problem}}
      end
    end)
  end

  defp different(examples) do
    names = Enum.map(examples, & &1.name)
    if names == Enum.uniq(names), do: :ok, else: {:error, "Two examples have the same name."}
  end

  defp texts(list) when is_list(list), do: Enum.filter(list, &(is_binary(&1) and &1 != ""))
  defp texts(_none), do: []

  defp example(%{"name" => name} = data, calls) when is_binary(name) and name != "" do
    call = data["call"] || hd(calls)
    env = data["env"] || %{}

    with {:ok, rows} <- rows(data["rows"] || []),
         :ok <- check(call in calls, "call must be one of #{Enum.join(calls, ", ")}"),
         :ok <- check(is_map(data["input"]), "input must be an object"),
         :ok <- check(is_map(data["expected"]), "expected must be an object"),
         :ok <- check(env?(env), "env must be an object with texts"),
         {:ok, id} <- id(call, data["id"], length(rows)) do
      {:ok,
       %{
         name: name,
         call: call,
         id: id,
         input: data["input"],
         expected: data["expected"],
         env: env,
         rows: rows
       }}
    else
      {:error, problem} -> {:error, "In the example #{name}, #{problem}."}
    end
  end

  defp example(_other, _calls), do: {:error, "Each example needs a name."}

  defp check(true, _problem), do: :ok
  defp check(false, problem), do: {:error, problem}

  defp env?(env), do: is_map(env) and Enum.all?(env, fn {_name, value} -> is_binary(value) end)

  defp rows(rows) when is_list(rows) do
    all(rows, fn
      %{"table" => table, "values" => values} when is_binary(table) and is_map(values) ->
        {:ok, %{table: table, values: values}}

      _other ->
        {:error, ~s(each one of rows must be {"table": "slug", "values": {}})}
    end)
  end

  defp rows(_other), do: {:error, "rows must be a list"}

  defp id(call, _id, _rows) when call not in @with_id, do: {:ok, nil}
  defp id(_call, id, _rows) when is_binary(id), do: {:ok, id}

  defp id(_call, %{"row" => index}, rows)
       when is_integer(index) and index >= 0 and index < rows,
       do: {:ok, {:row, index}}

  defp id(call, _id, _rows),
    do: {:error, ~s(#{call} needs id: a text, or {"row": 0} for the first one of rows)}

  # ── As tests ───────────────────────────────────────────────────

  @doc """
  The tests of an API with the examples of a run. They go to the file where the ones of the last run are, or
  to a new one: what a person wrote is not theirs to change. One that is already a test is not written again.
  """
  @spec add_to([file()], [t()]) :: [file()]
  def add_to(tests, examples) do
    case Enum.find(tests, &ours?/1) do
      nil ->
        tests ++ [test_file(path(tests), examples)]

      ours ->
        new = Enum.reject(examples, &String.contains?(ours.content, body(&1)))
        content = if new == [], do: ours.content, else: insert(ours, new)
        Enum.map(tests, &if(&1 == ours, do: %{ours | content: content}, else: &1))
    end
  end

  @doc "The examples with names that the tests of an API do not have yet."
  @spec own_names([t()], [file()]) :: [t()]
  def own_names(examples, tests) do
    taken =
      for file <- tests,
          ours?(file),
          [_all, name] <- Regex.scan(~r/^  test "((?:[^"\\]|\\.)*)"/m, file.content),
          do: name

    Enum.map(examples, fn example ->
      names =
        Stream.concat(
          [example.name],
          Stream.map(Stream.iterate(2, &(&1 + 1)), &"#{example.name} (#{&1})")
        )

      %{example | name: Enum.find(names, &(quoted(&1) not in taken))}
    end)
  end

  defp quoted(name), do: name |> lit() |> String.slice(1..-2//1)

  defp ours?(file), do: String.contains?(file.content, @compare)

  defp insert(file, examples) do
    tests = Enum.map_join(examples, "\n\n", &in_file/1)
    String.replace(file.content, @compare, "#{tests}\n\n#{@compare}", global: false)
  end

  # As it is in the file, and without the line of the name
  defp body(example), do: example |> in_file() |> String.split("\n", parts: 2) |> List.last()

  defp in_file(example) do
    example
    |> test()
    |> Code.format_string!(line_length: 96)
    |> IO.iodata_to_binary()
    |> String.replace(~r/^(?=.)/m, "  ")
  end

  defp path(tests) do
    used = Enum.map(tests, & &1.path)

    [@test_file, "/test/examples_test.ex"]
    |> Stream.concat(Stream.map(Stream.iterate(2, &(&1 + 1)), &"/test/examples_#{&1}_test.ex"))
    |> Enum.find(&(&1 not in used))
  end

  defp test_file(path, examples) do
    code = """
    defmodule #{path |> Path.basename(".ex") |> Macro.camelize()} do
      use ExUnit.Case

      #{Enum.map_join(examples, "\n\n", &test/1)}

    #{@compare}  defp assert_answer(answer, expected) do
        answer = answer |> Jason.encode!() |> Jason.decode!()
        assert same?(answer, expected), "expected \#{inspect(expected)}, and the answer was \#{inspect(answer)}"
      end

      defp same?(answer, "#{@anything}"), do: answer != nil

      defp same?(answer, %{} = expected) when is_map(answer),
        do: Enum.all?(expected, fn {key, value} -> same?(answer[key], value) end)

      defp same?(answer, expected) when is_list(answer) and is_list(expected) do
        length(answer) == length(expected) and
          answer |> Enum.zip(expected) |> Enum.all?(fn {one, other} -> same?(one, other) end)
      end

      defp same?(answer, expected) when is_number(answer) and is_number(expected),
        do: abs(answer - expected) < 0.005

      defp same?(answer, expected), do: answer == expected
    end
    """

    content = code |> Code.format_string!() |> IO.iodata_to_binary()
    %{path: path, content: content <> "\n", file_type: "test"}
  end

  defp test(example) do
    env = Enum.map(example.env, fn {name, value} -> "put_env(#{lit(name)}, #{lit(value)})" end)

    rows =
      example.rows
      |> Enum.with_index()
      |> Enum.map(fn {row, index} ->
        name = if example.id == {:row, index}, do: "row", else: "_row"
        "{:ok, #{name}} = table_insert(#{lit(row.table)}, #{lit(row.values)})"
      end)

    call =
      "assert_answer(Handler.#{example.call}(#{arguments(example)}), #{lit(example.expected)})"

    "test #{lit(example.name)} do\n#{Enum.join(env ++ rows ++ [call], "\n")}\nend"
  end

  defp arguments(%{call: "handle_delete"} = example), do: id_code(example.id)
  defp arguments(%{id: nil} = example), do: lit(example.input)
  defp arguments(example), do: "#{id_code(example.id)}, #{lit(example.input)}"

  defp id_code({:row, _index}), do: ~s(row["id"])
  defp id_code(id), do: lit(id)

  # Data, and never code: `inspect` also escapes what interpolates
  defp lit(value), do: inspect(value, limit: :infinity, printable_limit: :infinity)

  # ── As docs ────────────────────────────────────────────────────

  @doc """
  The first examples that say the whole answer, for the docs, or `nil`. They passed, so what the docs
  show is what the API does.
  """
  @spec to_markdown([t()]) :: String.t() | nil
  def to_markdown(examples) do
    case examples |> Enum.reject(&open?(&1.expected)) |> Enum.take(@shown) do
      [] -> nil
      shown -> Enum.join(["## Examples" | Enum.map(shown, &show/1)], "\n\n")
    end
  end

  @doc """
  The request and the answer to show first in an API, from an example that passed. An empty map when none
  says the whole answer.
  """
  @spec sample([t()]) :: %{optional(:example_request | :example_response) => map()}
  def sample(examples) do
    good? = &(&1.call in @first_calls and &1.input != %{} and not open?(&1.expected))

    case Enum.find(examples, good?) do
      nil -> %{}
      example -> %{example_request: example.input, example_response: example.expected}
    end
  end

  defp show(example) do
    method = @methods[example.call]
    input = if example.input == %{}, do: "", else: " with\n\n#{json(example.input)}\n\n"
    "**#{example.name}**: `#{method}`#{input} answers\n\n#{json(example.expected)}"
  end

  defp json(value), do: "```json\n#{Jason.encode!(value, pretty: true)}\n```"

  # An answer with something that we did not write down
  defp open?(value) when value in [@anything, nil], do: true
  defp open?(%{} = value), do: value |> Map.values() |> Enum.any?(&open?/1)
  defp open?(value) when is_list(value), do: Enum.any?(value, &open?/1)
  defp open?(_value), do: false

  # ── Examples that are wrong ────────────────────────────────────

  @doc """
  The examples after what the other call decided about some of them, and a note for the writer of the
  code about each one. At least one example always stays.
  """
  @spec decide(String.t(), [t()]) :: {:ok, [t()], [String.t()]} | {:error, String.t()}
  def decide(answer, examples) do
    with {:ok, %{"verdicts" => [_ | _] = verdicts}} <- Block.json(answer),
         {:ok, verdicts} <- all(verdicts, &verdict(&1, examples)) do
      {examples, notes} = Enum.reduce(verdicts, {examples, []}, &apply_verdict/2)
      {:ok, examples, Enum.reverse(notes)}
    else
      {:ok, _other} -> {:error, ~s(The answer needs "verdicts", one for each example.)}
      {:error, problem} -> {:error, problem}
    end
  end

  defp verdict(%{"name" => name, "right" => right?} = data, examples) when is_boolean(right?) do
    if Enum.any?(examples, &(&1.name == name)),
      do: {:ok, %{name: name, right?: right?, expected: data["expected"], why: data["why"]}},
      else: {:error, "There is no example with the name #{inspect(name)}."}
  end

  defp verdict(_other, _examples),
    do: {:error, "Each verdict needs name, and right as a boolean."}

  defp apply_verdict(%{right?: true} = verdict, {examples, notes}),
    do: {examples, ["#{verdict.name} is right and stays: #{why(verdict)}" | notes]}

  defp apply_verdict(%{expected: %{} = expected} = verdict, {examples, notes}) do
    examples =
      Enum.map(examples, &if(&1.name == verdict.name, do: %{&1 | expected: expected}, else: &1))

    note = "#{verdict.name} was wrong, and now expects #{Jason.encode!(expected)}"
    {examples, [note | notes]}
  end

  defp apply_verdict(verdict, {[_only] = examples, notes}),
    do: {examples, ["#{verdict.name} stays: it is the only one" | notes]}

  defp apply_verdict(verdict, {examples, notes}) do
    {Enum.reject(examples, &(&1.name == verdict.name)),
     ["#{verdict.name} was wrong, and is gone" | notes]}
  end

  defp why(%{why: why}) when is_binary(why), do: why
  defp why(_verdict), do: "the request asks for it"
end
