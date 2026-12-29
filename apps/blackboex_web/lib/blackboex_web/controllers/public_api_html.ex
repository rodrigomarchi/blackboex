defmodule BlackboexWeb.PublicApiHTML do
  @moduledoc """
  Templates for the public API landing page.
  """
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.Markdown

  embed_templates "public_api_html/*"
end
