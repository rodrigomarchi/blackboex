defmodule Blackboex.Encrypted.Map do
  @moduledoc """
  Cloak.Ecto field type for encrypted maps.

  The map is stored as encrypted JSON in a `:binary` column, so it loads with string keys.
  """

  use Cloak.Ecto.Map, vault: Blackboex.Vault
end
