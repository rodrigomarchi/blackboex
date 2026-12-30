defmodule Blackboex.Samples.Guide do
  @moduledoc """
  The documentation of the product, as pages of the project of samples. `Blackboex.Samples.Page`
  has the pages. This module writes them with the addresses of the workspace, and finds the one
  that explains a screen.
  """

  import Ecto.Query, warn: false

  alias Blackboex.Organizations.Organization
  alias Blackboex.Pages
  alias Blackboex.Pages.Page
  alias Blackboex.Projects.Project
  alias Blackboex.Repo
  alias Blackboex.Samples.GuideContent
  alias Blackboex.Samples.Manifest

  @type entry :: %{page: Page.t(), sample: Manifest.sample()}

  @doc "The pages of the guide in a project, in the order to read them."
  @spec list(Ecto.UUID.t()) :: [entry()]
  def list(project_id) do
    pages = pages_by_uuid(project_id)

    for sample <- Manifest.list_by_kind(:page),
        page = pages[sample.sample_uuid],
        do: %{page: page, sample: sample}
  end

  @doc """
  The page that explains a screen, such as `"/tables/new"`, with its project. The first page when
  no other explains it, and `nil` when the organization has no guide.
  """
  @spec find(Ecto.UUID.t(), String.t()) :: Page.t() | nil
  def find(organization_id, screen) do
    first = hd(Manifest.list_by_kind(:page))
    sample = sample_for(screen) || first

    pages =
      from(page in Page,
        join: project in Project,
        on: project.id == page.project_id,
        where: project.organization_id == ^organization_id and project.sample_workspace,
        where: page.sample_uuid in ^[sample.sample_uuid, first.sample_uuid],
        preload: [project: project]
      )
      |> Repo.all()

    Enum.find(pages, List.first(pages), &(&1.sample_uuid == sample.sample_uuid))
  end

  @doc "The sample that explains a screen: the one with the longest address that it starts with."
  @spec sample_for(String.t()) :: Manifest.sample() | nil
  def sample_for(screen) do
    found =
      for sample <- Manifest.list_by_kind(:page),
          address <- sample.screens,
          screen == address or String.starts_with?(screen, address <> "/"),
          do: {String.length(address), sample}

    case found do
      [] -> nil
      found -> found |> Enum.max_by(&elem(&1, 0)) |> elem(1)
    end
  end

  @doc """
  Writes every page. `records` has what the pages can point to, by kind and id of the sample.
  Returns how many pages there are.
  """
  @spec write!(Project.t(), Blackboex.Accounts.User.t() | nil, map()) :: non_neg_integer()
  def write!(project, user, records) do
    samples = Manifest.list_by_kind(:page)
    existing = pages_by_uuid(project.id)

    # All of them exist before the first text, because they point to each other
    pages =
      Map.new(samples, fn sample ->
        {sample.sample_uuid, existing[sample.sample_uuid] || create!(project, user, sample)}
      end)

    addresses = addresses(project, records, samples, pages)

    Enum.each(samples, fn sample ->
      parent = pages[sample.parent_sample_uuid]

      {:ok, _page} =
        Pages.update_page(pages[sample.sample_uuid], %{
          title: sample.title,
          content: GuideContent.render(sample.content, addresses),
          status: "published",
          position: sample.position,
          parent_id: parent && parent.id,
          sample_manifest_version: Manifest.version()
        })
    end)

    length(samples)
  end

  defp create!(project, user, sample) do
    {:ok, page} =
      Pages.create_page(%{
        title: sample.title,
        status: "published",
        position: sample.position,
        organization_id: project.organization_id,
        project_id: project.id,
        user_id: user && user.id,
        sample_uuid: sample.sample_uuid,
        sample_manifest_version: Manifest.version()
      })

    page
  end

  defp pages_by_uuid(project_id) do
    from(page in Page, where: page.project_id == ^project_id and not is_nil(page.sample_uuid))
    |> Repo.all()
    |> Map.new(&{&1.sample_uuid, &1})
  end

  defp addresses(project, records, samples, pages) do
    organization = "/orgs/#{Repo.get!(Organization, project.organization_id).slug}"
    base = "#{organization}/projects/#{project.slug}"

    records =
      for sample <- samples,
          into: records,
          do: {{:page, sample.id}, pages[sample.sample_uuid]}

    %{
      organization: organization,
      project: base,
      samples:
        Map.new(records, fn {{kind, _id} = key, record} -> {key, base <> path(kind, record)} end)
    }
  end

  defp path(:api, api), do: "/apis/#{api.slug}/edit/chat"
  defp path(:flow, flow), do: "/flows/#{flow.id}/edit"
  defp path(:form, form), do: "/forms/#{form.id}"
  defp path(:chat, chat), do: "/chats/#{chat.id}"
  defp path(:playground, playground), do: "/playgrounds/#{playground.slug}/edit"
  defp path(:page, page), do: "/pages/#{page.slug}"
end
