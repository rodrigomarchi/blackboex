defmodule Blackboex.Interfaces.Interface do
  @moduledoc """
  A page where people start a flow. `kind` says which one: a `form` has the fields of the Start
  step. A flow has one of each kind.

  - `token` is its public address. It does not change
  - `access`: `public` is anyone with the link, `project` is only who can see the project
  - `hourly_limit` is how many times in an hour a public page can start the flow
  - `ending`: after a form is sent, its `message`, or the `result` of the flow
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Blackboex.Interfaces.FormField

  @type t :: %__MODULE__{}

  @kinds ~w(form)
  @colors ~w(blue violet emerald teal amber orange rose)

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "interfaces" do
    field :kind, :string
    field :token, :string, autogenerate: {__MODULE__, :new_token, []}
    field :title, :string
    field :description, :string
    field :color, :string, default: "blue"
    field :access, :string, default: "public"
    field :hourly_limit, :integer, default: 100
    field :published, :boolean, default: false
    field :submit_label, :string, default: "Send"
    field :ending, :string, default: "message"
    field :done_message, :string, default: "Thank you! We received your answer."

    embeds_many :fields, FormField, on_replace: :delete
    belongs_to :flow, Blackboex.Flows.Flow

    timestamps(type: :utc_datetime_usec)
  end

  @spec colors() :: [String.t()]
  def colors, do: @colors

  @doc "The flow and the kind come from the struct, never from a form."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(interface, attrs) do
    interface
    |> cast(attrs, [
      :title,
      :description,
      :color,
      :access,
      :hourly_limit,
      :submit_label,
      :ending,
      :done_message
    ])
    |> cast_embed(:fields)
    |> validate_required([:flow_id, :kind, :title, :color, :access, :hourly_limit])
    |> validate_required([:submit_label, :ending, :done_message])
    |> validate_length(:title, max: 120)
    |> validate_length(:description, max: 2_000)
    |> validate_length(:submit_label, max: 40)
    |> validate_length(:done_message, max: 2_000)
    |> validate_inclusion(:kind, @kinds)
    |> validate_inclusion(:color, @colors)
    |> validate_inclusion(:access, ~w(public project))
    |> validate_inclusion(:ending, ~w(message result))
    |> validate_number(:hourly_limit, greater_than: 0, less_than_or_equal_to: 10_000)
    |> unique_constraint(:flow_id,
      name: :interfaces_flow_id_kind_index,
      message: "already has one"
    )
    |> foreign_key_constraint(:flow_id)
  end

  @doc "Nobody can guess an address that has 96 random bits."
  @spec new_token() :: String.t()
  def new_token, do: 12 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)
end
