defmodule Blackboex.Files.FileUse do
  @moduledoc """
  An execution, a row of a table, a document of a collection or a case of quality that has a file.
  It goes away together with them.
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @foreign_key_type :binary_id
  schema "file_uses" do
    belongs_to :file, Blackboex.Files.StoredFile
    belongs_to :execution, Blackboex.FlowExecutions.FlowExecution
    belongs_to :row, Blackboex.Tables.Row
    belongs_to :document, Blackboex.Knowledge.Document
    belongs_to :case, Blackboex.Quality.TestCase
  end
end
