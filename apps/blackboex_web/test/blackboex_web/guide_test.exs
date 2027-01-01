defmodule BlackboexWeb.GuideTest do
  @moduledoc """
  The guide follows the screens. When one of these tests fails, the product changed and a page of
  `apps/blackboex/priv/samples/guide` still describes the old one.
  """
  use ExUnit.Case, async: true

  alias Blackboex.Samples.Guide
  alias Blackboex.Samples.GuideContent
  alias Blackboex.Samples.Manifest
  alias BlackboexWeb.Areas
  alias BlackboexWeb.FlowLive.EditHelpers

  @project "/orgs/:org_slug/projects/:project_slug"
  @organization "/orgs/:org_slug"

  # The start page of a project and of an organization open the first page of the guide
  @start [@project <> "/", @project, @organization <> "/", @organization]

  # What the names in bold are searched in
  @sources Path.wildcard(Path.expand("../../lib/**/*.{ex,heex}", __DIR__)) ++
             Path.wildcard(
               Path.expand("../../../blackboex/lib/blackboex/{interfaces,pages}/*.ex", __DIR__)
             )

  defp pages, do: Manifest.list_by_kind(:page)

  defp screens do
    for %{path: path, plug: Phoenix.LiveView.Plug} <- BlackboexWeb.Router.__routes__(),
        String.starts_with?(path, @organization),
        path not in @start,
        do: path
  end

  test "every screen of a project and of an organization has a page" do
    for path <- screens() do
      screen = path |> String.replace(@project, "") |> String.replace(@organization, "")
      assert Guide.sample_for(screen), "no page of the guide explains #{path}"
    end
  end

  test "the pages point only to screens that exist" do
    paths = screens()

    for page <- pages(), {type, screen} <- GuideContent.references(page.content) do
      base = %{"screen" => @project, "org" => @organization}[type]
      assert base == nil or (base <> screen) in paths, "#{page.id} points to #{screen}"
    end

    for page <- pages(), screen <- page.screens do
      assert (@project <> screen) in paths or (@organization <> screen) in paths,
             "#{page.id} explains #{screen}"
    end
  end

  test "every step of the editor is explained, and no other" do
    text = Manifest.get_by_kind_and_id(:page, "flow_steps").content
    titles = for [_all, title] <- Regex.scan(~r/^### (.+)$/m, text), do: title
    labels = Enum.map(EditHelpers.node_types(), & &1.label)

    assert Enum.sort(titles) == Enum.sort(labels)
    assert text =~ "There are #{length(labels)} kinds of step"
  end

  test "bold is only for names that are on the screen" do
    source = Enum.map_join(@sources, "\n", &File.read!/1)
    # The screens of every kind of thing are the same, with another name
    names = for %{one: one} when one != nil <- Areas.project(), do: one

    sources =
      Enum.map_join(
        names,
        "\n",
        &String.replace(source, ~r/\{@(about\.name|(list\.)?area\.one)\}/, &1)
      )

    missing =
      for page <- pages(),
          text = String.replace(page.content, ~r/^ *```.*?^ *```/ms, ""),
          [_all, name] <- Regex.scan(~r/\*\*(.+?)\*\*/, text),
          name != "+",
          not String.contains?(sources, name),
          do: {page.id, name}

    assert missing == []
  end
end
