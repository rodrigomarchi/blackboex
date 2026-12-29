defmodule BlackboexWeb.ApiDocsHTML do
  @moduledoc "The public documentation page of an API, drawn by Swagger UI."

  use BlackboexWeb, :html

  embed_templates "api_docs_html/*"
end
