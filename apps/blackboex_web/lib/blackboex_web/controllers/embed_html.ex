defmodule BlackboexWeb.EmbedHTML do
  @moduledoc "An example of a site that has a form or a chat."
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.SitePreview

  @spec site(map()) :: Phoenix.LiveView.Rendered.t()
  def site(assigns) do
    ~H"""
    <div class="min-h-screen bg-white" data-role="example-site">
      <.site_lines class="mx-auto max-w-3xl px-6 py-12">
        <script async src={~p"/assets/js/embed.js"} data-page={@page.token}>
        </script>
      </.site_lines>
    </div>
    """
  end
end
