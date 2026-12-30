defmodule Blackboex.Knowledge.Document do
  @moduledoc """
  A document of a collection. It is one of three: a file of the project, a page of the project, or a
  text that somebody wrote in it.

  - `waiting`: nobody read it since it changed. With an `error`, it is trying again
  - `ready`: the search finds all of it
  - `failed`: `error` says why, for people
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "knowledge_documents" do
    field :name, :string
    field :text, :string
    field :status, :string, default: "waiting"
    field :error, :string
    field :pieces_count, :integer, default: 0
    field :content_hash, :binary

    belongs_to :collection, Blackboex.Knowledge.Collection
    belongs_to :file, Blackboex.Files.StoredFile
    belongs_to :page, Blackboex.Pages.Page

    timestamps(type: :utc_datetime_usec)
  end

  @doc "`file`, `page` or `text`."
  @spec kind(t()) :: String.t()
  def kind(%__MODULE__{file_id: id}) when id != nil, do: "file"
  def kind(%__MODULE__{page_id: id}) when id != nil, do: "page"
  def kind(%__MODULE__{}), do: "text"
end
