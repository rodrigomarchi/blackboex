defmodule Blackboex.Files.FileUse do
  @moduledoc "An execution or a row of a table that has a file. It goes away together with them."

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @foreign_key_type :binary_id
  schema "file_uses" do
    belongs_to :file, Blackboex.Files.StoredFile
    belongs_to :execution, Blackboex.FlowExecutions.FlowExecution
    belongs_to :row, Blackboex.Tables.Row
  end
end
