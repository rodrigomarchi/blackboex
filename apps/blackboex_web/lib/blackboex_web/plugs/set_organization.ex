defmodule BlackboexWeb.Plugs.SetOrganization do
  @moduledoc """
  Plug that sets the current organization and membership on the scope.

  Loads the organization from the session `organization_id` key.
  If the org doesn't exist, the user lost membership, or no org_id is set,
  falls back to the user's first organization.
  """

  import Plug.Conn

  alias Blackboex.Accounts.Scope
  alias Blackboex.Organizations

  @behaviour Plug

  @impl Plug
  @spec init(keyword()) :: keyword()
  def init(opts), do: opts

  @impl Plug
  @spec call(Plug.Conn.t(), keyword()) :: Plug.Conn.t()
  def call(conn, _opts) do
    case conn.assigns[:current_scope] do
      %Scope{} = scope ->
        org_id = get_session(conn, :organization_id)
        assign(conn, :current_scope, Organizations.put_in_scope(scope, org_id))

      nil ->
        conn
    end
  end
end
