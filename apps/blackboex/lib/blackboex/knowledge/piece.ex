defmodule Blackboex.Knowledge.Piece do
  @moduledoc """
  A part of a document, small enough to answer one question. This is what the search finds.

  `vector` has the numbers that the provider gives for the meaning of the text, and `bits` one bit
  for each. PostgreSQL compares the bits, which is fast, and `Blackboex.Knowledge.Search` compares
  the vectors of the best ones.
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "knowledge_pieces" do
    field :position, :integer
    field :heading, :string
    field :page, :integer
    field :text, :string
    # A `tsvector`, that only the database reads
    field :words, :string, load_in_query: false, redact: true
    field :vector, :binary, redact: true
    field :bits, :bitstring, redact: true

    belongs_to :collection, Blackboex.Knowledge.Collection
    belongs_to :document, Blackboex.Knowledge.Document
  end
end
