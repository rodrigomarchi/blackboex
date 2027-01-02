defmodule Blackboex.Tables.Column do
  @moduledoc """
  A column of a table, and the rules of its values.

  The `id` never changes, so a column that gets another name keeps its data. Values are JSON:
  a date is `"2026-12-31"` and a date with time is `"2026-12-31T18:00:00Z"`, always in UTC, so
  their order as text is their order in time. A file is its reference (`Blackboex.Files`).
  """

  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}
  @types ~w(text long_text number boolean date datetime choice file json)
  @max_text 100_000

  @primary_key {:id, :binary_id, autogenerate: true}
  embedded_schema do
    field :name, :string
    field :type, :string, default: "text"
    field :required, :boolean, default: false
    field :unique, :boolean, default: false
    field :options, {:array, :string}, default: []
  end

  @spec types() :: [String.t()]
  def types, do: @types

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(column, attrs) do
    column
    |> cast(attrs, [:name, :type, :required, :unique, :options])
    |> validate_required([:name, :type])
    |> validate_length(:name, max: 60)
    |> validate_format(:name, ~r/^[a-z][a-z0-9_]*$/,
      message: "use lowercase letters, numbers and _, and start with a letter"
    )
    |> validate_exclusion(:name, ~w(id inserted_at updated_at), message: "already exists")
    |> validate_inclusion(:type, @types)
    |> check_options()
    |> check_unique()
  end

  @doc "The name of a column from what a person wrote: `Size (cm)` is `size_cm`, without accents."
  @spec name(String.t()) :: String.t()
  def name(text) do
    text
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{Mn}/u, "")
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9]+/, "_")
    |> String.trim("_")
  end

  @doc "Turns a value into what the column keeps. An empty one is `nil`."
  @spec cast_value(%{:type => String.t(), optional(atom()) => term()}, term()) ::
          {:ok, term()} | {:error, String.t()}
  # What read the value already knows that it is wrong. All the errors go out together
  def cast_value(_column, {:error, message}), do: {:error, message}
  def cast_value(_column, value) when value in [nil, ""], do: {:ok, nil}
  def cast_value(%{type: "json"}, value), do: {:ok, value}

  def cast_value(%{type: type}, value) when type in ~w(text long_text) do
    cond do
      is_map(value) or is_list(value) -> {:error, "must be a text"}
      String.length(to_string(value)) > @max_text -> {:error, "is too long"}
      true -> {:ok, to_string(value)}
    end
  end

  def cast_value(%{type: "number"}, value) when is_number(value), do: {:ok, whole(value)}

  def cast_value(%{type: "number"}, value) when is_binary(value) do
    text = String.trim(value)

    with {_number, rest} when rest != "" <- Integer.parse(text),
         {number, ""} <- Float.parse(text) do
      {:ok, whole(number)}
    else
      {number, ""} -> {:ok, number}
      _not_number -> {:error, "must be a number"}
    end
  end

  def cast_value(%{type: "number"}, _value), do: {:error, "must be a number"}

  def cast_value(%{type: "boolean"}, value) do
    case Ecto.Type.cast(:boolean, value) do
      {:ok, value} -> {:ok, value}
      _error -> {:error, "must be true or false"}
    end
  end

  def cast_value(%{type: "date"}, value) do
    with true <- is_binary(value),
         {:ok, date} <- value |> String.slice(0, 10) |> Date.from_iso8601() do
      {:ok, Date.to_iso8601(date)}
    else
      _error -> {:error, "must be a date, such as 2026-12-31"}
    end
  end

  def cast_value(%{type: "datetime"}, value) do
    case is_binary(value) and Ecto.Type.cast(:utc_datetime, value) do
      {:ok, datetime} -> {:ok, DateTime.to_iso8601(datetime)}
      _error -> {:error, "must be a date with time, such as 2026-12-31T18:00:00Z"}
    end
  end

  def cast_value(%{type: "file"}, %{"file_id" => id} = value) do
    case Ecto.UUID.cast(id) do
      {:ok, _id} -> {:ok, value}
      :error -> {:error, "must be a file"}
    end
  end

  def cast_value(%{type: "file"}, _value), do: {:error, "must be a file"}

  def cast_value(%{type: "choice", options: options}, value) do
    if value in options,
      do: {:ok, value},
      else: {:error, "must be one of: #{Enum.join(options, ", ")}"}
  end

  defp check_options(changeset) do
    options =
      (get_field(changeset, :options) || [])
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))
      |> Enum.uniq()

    case {get_field(changeset, :type), options} do
      {"choice", []} -> add_error(changeset, :options, "add at least one")
      {"choice", _options} -> put_change(changeset, :options, options)
      _other -> put_change(changeset, :options, [])
    end
  end

  # Two equal objects or two equal "yes" are normal
  defp check_unique(changeset) do
    if get_field(changeset, :type) in ~w(json boolean file),
      do: put_change(changeset, :unique, false),
      else: changeset
  end

  # 195.0 is 195: for a person, and in JSON
  defp whole(number) when is_float(number) and abs(number) < 1.0e15 do
    if trunc(number) == number, do: trunc(number), else: number
  end

  defp whole(number), do: number
end
