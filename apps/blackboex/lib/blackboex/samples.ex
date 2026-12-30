defmodule Blackboex.Samples do
  @moduledoc """
  The samples of the platform, and the "Examples" project that each organization gets.

  Sits above the contexts of the samples (APIs, flows, forms, chats, pages, playgrounds): they never call it.
  `Blackboex.Samples.Manifest` has the samples themselves.
  """

  alias Blackboex.Samples.Guide
  alias Blackboex.Samples.Workspace

  defdelegate provision_for_org(organization, user, opts \\ []), to: Workspace
  defdelegate sync_workspace(project, user \\ nil), to: Workspace
  defdelegate sync_all_workspaces(opts \\ []), to: Workspace
  defdelegate sync_outdated, to: Workspace
  defdelegate dry_run(opts \\ []), to: Workspace

  # ── The guide: the documentation of the product, as pages of that project ──

  defdelegate guide(project_id), to: Guide, as: :list
  defdelegate guide_page(organization_id, screen), to: Guide, as: :find
  defdelegate guide_for(screen), to: Guide, as: :sample_for
end
