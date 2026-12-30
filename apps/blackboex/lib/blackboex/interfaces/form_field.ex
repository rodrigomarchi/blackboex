defmodule Blackboex.Interfaces.FormField do
  @moduledoc """
  A field of a form. The Start step of the flow says which fields exist and their rules. Only
  how each one looks is saved here: its label, its help, its type and if the form asks for it.

  `name` is the path of the value in the input of the flow: `"email"`, `"address.city"`.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @primary_key false
  embedded_schema do
    field :name, :string
    field :type, :string
    field :label, :string
    field :help, :string
    field :hidden, :boolean, default: false

    # From the Start step
    field :required, :boolean, virtual: true, default: false
    field :options, {:array, :string}, virtual: true, default: []
    field :types, {:array, :string}, virtual: true, default: []
    field :kinds, {:array, :string}, virtual: true, default: []
    field :max_files, :integer, virtual: true, default: 0
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(field, attrs) do
    field
    |> cast(attrs, [:name, :type, :label, :help, :hidden])
    |> validate_required([:name, :type])
    |> validate_length(:label, max: 200)
    |> validate_length(:help, max: 500)
  end
end
