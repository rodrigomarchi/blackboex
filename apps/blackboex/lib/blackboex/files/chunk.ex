defmodule Blackboex.Files.Chunk do
  @moduledoc "A piece of the content of a file. Without `file_id`, nobody saved the file yet."

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key false
  @foreign_key_type :binary_id
  schema "file_chunks" do
    field :content_id, :binary_id, primary_key: true
    field :position, :integer, primary_key: true
    field :size, :integer
    field :data, :binary, redact: true

    belongs_to :project, Blackboex.Projects.Project
    belongs_to :file, Blackboex.Files.StoredFile

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
