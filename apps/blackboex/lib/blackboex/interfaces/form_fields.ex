defmodule Blackboex.Interfaces.FormFields do
  @moduledoc """
  Turns the payload schema of the Start step into the fields of a form, and the values that a
  person typed into the input of the flow.
  """

  alias Blackboex.Files
  alias Blackboex.Files.StoredFile
  alias Blackboex.FlowExecutor.SchemaValidator
  alias Blackboex.Interfaces.FormField
  alias Blackboex.Tables

  @text_types ~w(text long_text email date datetime)
  @max_files 10
  @email ~r/^[^\s@]+@[^\s@]+\.[^\s@]+$/
  @long_names ~r/message|description|comment|detail|reason|notes|feedback/

  @doc "The fields that the schema has now, with what was saved about each one."
  @spec resolve([map()] | nil, [FormField.t()]) :: [FormField.t()]
  def resolve(schema, saved) do
    saved = Map.new(saved, &{&1.name, &1})

    for {name, field, required} <- leaves(schema || [], "", true) do
      types = types(field)

      merge(
        %FormField{
          name: name,
          type: default_type(field, types),
          label: label(name),
          required: required,
          options: field["constraints"]["enum"] || [],
          types: types,
          kinds: field["constraints"]["kinds"] || [],
          max_files: max_files(types, field["constraints"]["max_items"])
        },
        saved[name]
      )
    end
  end

  @doc """
  The input of the flow. `values` has what the person typed, by the name of the field. A field of
  files only takes `%StoredFile{}`: what arrives from a browser never has one. A value that could
  not be read is `{:error, text}`, so all that is wrong comes together. The errors are in the words
  of the person who fills the form.
  """
  @spec build_input([map()] | nil, [FormField.t()], map()) ::
          {:ok, map()} | {:error, %{String.t() => String.t()}}
  def build_input(schema, fields, values) do
    asked = for field <- fields, not field.hidden, into: %{}, do: {field.name, field}
    {input, errors} = build(schema || [], "", asked, values)

    rules =
      case SchemaValidator.validate_payload(input, schema) do
        {:ok, _input} -> %{}
        {:error, errors} -> errors |> Enum.reverse() |> Map.new(&rule/1)
      end

    case Map.merge(rules, errors) do
      errors when errors == %{} -> {:ok, input}
      errors -> {:error, errors}
    end
  end

  @doc "The values of an input, by the name of the field."
  @spec values([FormField.t()], map()) :: map()
  def values(fields, input) do
    Map.new(fields, fn %{name: name} ->
      {name, Enum.reduce(String.split(name, "."), input, &dig/2)}
    end)
  end

  @doc """
  The fields to change an input that exists, and its values as a person types them. A value that
  its field would lose, such as a text with lines in a field of one line, gets one that shows it.
  """
  @spec for_input([FormField.t()], map()) :: {[FormField.t()], map()}
  def for_input(fields, input) do
    values = values(fields, input)
    fields = Enum.map(fields, &%{&1 | type: fit(&1.type, values[&1.name])})
    {fields, Map.new(fields, &{&1.name, typed(&1.type, values[&1.name])})}
  end

  defp fit(type, nil), do: type

  defp fit(type, value) when type in ~w(text email date) and is_binary(value) do
    cond do
      value =~ "\n" -> "long_text"
      type == "email" and not (value =~ @email) -> "text"
      type == "date" and not match?({:ok, _date}, Date.from_iso8601(value)) -> "text"
      true -> type
    end
  end

  defp fit("list", items) when is_list(items),
    do: if(Enum.any?(items, &(not one_line?(&1))), do: "json", else: "list")

  defp fit(type, _value), do: type

  defp one_line?(item) when is_binary(item),
    do: item != "" and item == String.trim(item) and not (item =~ "\n")

  defp one_line?(item), do: is_number(item)

  defp typed("list", items) when is_list(items), do: Enum.join(items, "\n")
  defp typed(_type, value), do: value

  # ── Fields ───────────────────────────────────────────────────

  # An object is a group of fields. Its fields are required only when it is required too
  defp leaves(schema, parent, parent_required) do
    Enum.flat_map(schema, fn field ->
      name = join(parent, field["name"])
      required = parent_required and field["required"] == true

      if group?(field),
        do: leaves(field["fields"], name, required),
        else: [{name, field, required}]
    end)
  end

  defp group?(field), do: match?(%{"type" => "object", "fields" => [_ | _]}, field)

  defp types(%{"type" => "string", "constraints" => %{"enum" => [_ | _]}}), do: ["choice"]
  defp types(%{"type" => "string"}), do: @text_types
  defp types(%{"type" => number}) when number in ~w(integer float), do: ["number"]
  defp types(%{"type" => "boolean"}), do: ["boolean"]

  defp types(%{"type" => "file"}), do: ["file"]
  defp types(%{"type" => "array", "constraints" => %{"item_type" => "file"}}), do: ["files"]

  defp types(%{"type" => "array", "constraints" => %{"item_type" => item}})
       when item in ~w(string integer float),
       do: ["list"]

  defp types(_field), do: ["json"]

  defp max_files(["file"], _max_items), do: 1
  defp max_files(["files"], max_items), do: max_items || @max_files
  defp max_files(_types, _max_items), do: 0

  defp default_type(%{"name" => name} = field, [_, _ | _]) do
    cond do
      name =~ "email" -> "email"
      name =~ @long_names or (field["constraints"]["max_length"] || 0) > 200 -> "long_text"
      name =~ ~r/(^|_)date$/ -> "date"
      true -> "text"
    end
  end

  defp default_type(_field, [type]), do: type

  defp merge(field, nil), do: field

  defp merge(field, saved) do
    %{
      field
      | type: if(saved.type in field.types, do: saved.type, else: field.type),
        label: saved.label || field.label,
        help: saved.help,
        # A field that the flow needs is always there
        hidden: saved.hidden and not field.required
    }
  end

  # "address.zip_code" is "Address: zip code"
  defp label(name) do
    name |> String.replace(".", ": ") |> String.replace("_", " ") |> String.capitalize()
  end

  # ── Input ────────────────────────────────────────────────────

  # The values that are right stay in the input, so the rules of the flow see them too
  defp build(schema, parent, asked, values) do
    Enum.reduce(schema, {%{}, %{}}, fn field, {input, errors} ->
      name = join(parent, field["name"])
      {value, more} = value(group?(field), field, name, asked, values)
      input = if value == nil, do: input, else: Map.put(input, field["name"], value)
      {input, Map.merge(errors, more)}
    end)
  end

  defp value(true, field, name, asked, values) do
    {group, errors} = build(field["fields"], name, asked, values)
    {if(group != %{} or field["required"] == true, do: group), errors}
  end

  defp value(false, field, name, asked, values) do
    case asked[name] && cast(asked[name], field, values[name]) do
      {:ok, value} -> {value, %{}}
      {:error, message} -> {nil, %{name => message}}
      nil -> {nil, %{}}
    end
  end

  defp cast(_form_field, _field, {:error, message}), do: {:error, message}
  defp cast(%{type: "json"}, _field, []), do: {:ok, []}
  defp cast(_form_field, _field, value) when value in [nil, "", []], do: {:ok, nil}

  defp cast(%{type: "file"}, _field, [%StoredFile{} = file]), do: {:ok, Files.reference(file)}

  defp cast(%{type: "files", max_files: max}, _field, [%StoredFile{} | _more] = files) do
    if length(files) > max,
      do: {:error, "can have at most #{max} files"},
      else: {:ok, Enum.map(files, &Files.reference/1)}
  end

  defp cast(%{type: type}, _field, _value) when type in ~w(file files),
    do: {:error, "must be a file"}

  defp cast(%{type: "email"}, _field, value) do
    value = value |> to_string() |> String.trim()

    if value =~ @email,
      do: {:ok, value},
      else: {:error, "is not a valid email"}
  end

  defp cast(%{type: "list"}, field, value) when is_binary(value) do
    lines = value |> String.split("\n") |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))
    type = if field["constraints"]["item_type"] == "string", do: "text", else: "number"
    items = Enum.map(lines, &Tables.cast_value(%{type: type}, &1))

    cond do
      items == [] -> {:ok, nil}
      Enum.all?(items, &match?({:ok, _item}, &1)) -> {:ok, for({:ok, item} <- items, do: item)}
      true -> {:error, "must have one number in each line"}
    end
  end

  defp cast(%{type: "list"}, _field, _value), do: {:error, "must be a text"}
  defp cast(form_field, _field, value), do: Tables.cast_value(form_field, value)

  # A rule about one item of a list is an error of its field: "item 2 must be an image"
  defp rule(%{field: path, message: message}) do
    case Regex.run(~r/^([^\[]+)\[(\d+)\]\.?(.*)$/, path) do
      nil -> {path, friendly(message)}
      [_path, name, index, ""] -> {name, "item #{number(index)} #{friendly(message)}"}
      [_path, name, index, of] -> {name, "item #{number(index)}: #{of} #{friendly(message)}"}
    end
  end

  defp number(index), do: String.to_integer(index) + 1

  # The rules of a flow are for who writes flows
  defp friendly("must match pattern" <> _pattern), do: "is not in the expected format"
  defp friendly("pattern" <> _error), do: "is not in the expected format"
  defp friendly(message), do: message |> String.split(", got ") |> hd()

  defp dig(key, %{} = map), do: map[key]
  defp dig(_key, _value), do: nil

  defp join("", name), do: name
  defp join(parent, name), do: "#{parent}.#{name}"
end
