defmodule Blackboex.Files.Upload do
  @moduledoc """
  A file that arrived and is not saved yet: its name, and its content in memory or already in the
  database (`Blackboex.Files.Content`).
  """

  alias Blackboex.Files.Content

  @enforce_keys [:name, :content]
  defstruct [:name, :content]

  @type t :: %__MODULE__{name: String.t(), content: binary() | Content.t()}
end
