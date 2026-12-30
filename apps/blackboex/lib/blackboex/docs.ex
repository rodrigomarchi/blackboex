defmodule Blackboex.Docs do
  @moduledoc """
  The Docs context. Generates documentation and OpenAPI specs for APIs.
  """

  defdelegate generate(api, opts \\ []), to: Blackboex.Docs.DocGenerator
end
