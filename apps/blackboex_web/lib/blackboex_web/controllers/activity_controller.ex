defmodule BlackboexWeb.ActivityController do
  @moduledoc "Downloads the activity of the organization, with the filters of the screen."
  use BlackboexWeb, :controller

  alias Blackboex.Audit
  alias Blackboex.Policy
  alias BlackboexWeb.ActivityFilters
  alias BlackboexWeb.CsvDownload

  @spec export(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def export(conn, params) do
    %{organization: organization} = scope = conn.assigns.current_scope

    if Policy.authorize?(:organization_audit, scope, organization) do
      filters = params |> ActivityFilters.read() |> ActivityFilters.to_audit()
      send_file = &Audit.export_csv(organization.id, filters, &1, &2)
      CsvDownload.send(conn, "#{organization.slug}-activity", send_file)
    else
      conn |> put_status(404) |> put_view(html: BlackboexWeb.ErrorHTML) |> render(:"404")
    end
  end
end
