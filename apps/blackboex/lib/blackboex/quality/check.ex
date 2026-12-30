defmodule Blackboex.Quality.Check do
  @moduledoc """
  One thing that a good answer has.

  - `has`, `has_not`: a text, in any case of the letters
  - `equals`: the value is the same
  - `at_least`, `at_most`: a number
  - `ran`, `not_ran`: the id of a step, or `step:tool` for a tool of an AI step
  - `ai`: what an AI must confirm, in the words of a person

  `field` is the path of a value inside the answer, such as `order.total`. Without it, the check is
  of all the answer. In a result, `passed` and `reason` say how it went.
  """

  use Blackboex.Schema

  @type t :: %__MODULE__{}

  @kinds ~w(has has_not equals at_least at_most ran not_ran ai)
  @numbers ~w(at_least at_most)

  @derive Jason.Encoder
  embedded_schema do
    field :kind, :string
    field :field, :string
    field :value, :string
    field :passed, :boolean
    field :reason, :string
  end

  @spec kinds() :: [String.t()]
  def kinds, do: @kinds

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(check, attrs) do
    check
    |> cast(attrs, [:kind, :field, :value])
    |> update_change(:field, &(&1 && String.trim(&1)))
    |> validate_required([:kind, :value])
    |> validate_inclusion(:kind, @kinds)
    |> validate_length(:value, max: 2_000)
    |> validate_length(:field, max: 200)
    |> validate_number_text()
  end

  defp validate_number_text(changeset) do
    value = get_field(changeset, :value)

    if get_field(changeset, :kind) in @numbers and value != nil and number(value) == nil,
      do: add_error(changeset, :value, "must be a number"),
      else: changeset
  end

  @doc "The number in a value, or `nil`."
  @spec number(term()) :: number() | nil
  def number(value) when is_number(value), do: value

  def number(value) when is_binary(value) do
    case Float.parse(String.trim(value)) do
      {number, ""} -> number
      _text -> nil
    end
  end

  def number(_value), do: nil
end
