defmodule Blackboex.Samples.GuideTest do
  @moduledoc "The guide says what the product does today, and every link of it works."
  use Blackboex.DataCase, async: true

  alias Blackboex.CodeGen.HandlerTables
  alias Blackboex.LLM.SecurityConfig
  alias Blackboex.Pages
  alias Blackboex.Playgrounds.Executor
  alias Blackboex.Projects
  alias Blackboex.Samples
  alias Blackboex.Samples.Guide
  alias Blackboex.Samples.GuideContent
  alias Blackboex.Samples.Manifest
  alias Blackboex.Tables.Column

  @kinds [:api, :flow, :form, :chat, :page, :playground]

  defp text(id), do: Manifest.get_by_kind_and_id(:page, id).content

  describe "the texts" do
    test "point only to samples that exist" do
      for page <- Manifest.list_by_kind(:page),
          {type, id} <- GuideContent.references(page.content),
          type in Enum.map(@kinds, &to_string/1) do
        kind = Enum.find(@kinds, &(to_string(&1) == type))
        assert Manifest.get_by_kind_and_id(kind, id), "#{page.id} points to #{type} #{id}"
      end
    end

    test "every page can be reached from another one" do
      linked =
        for page <- Manifest.list_by_kind(:page),
            {"page", id} <- GuideContent.references(page.content),
            into: MapSet.new(["welcome", "self_hosting"]),
            do: id

      ids = :page |> Manifest.list_by_kind() |> MapSet.new(& &1.id)
      assert MapSet.difference(ids, linked) == MapSet.new()
    end

    test "every form and chat that people can start from is explained" do
      for {kind, id} <- [form: "forms", chat: "chats"], sample <- Manifest.list_by_kind(kind) do
        assert text(id) =~ "{{#{kind}:#{sample.id}}}"
      end
    end

    test "the list of examples has every kind" do
      for kind <- @kinds -- [:page], do: assert(text("examples") =~ "{{examples:#{kind}}}")
    end

    test "every type of column is explained" do
      for type <- Column.types(), do: assert(text("tables") =~ "| `#{type}` |")
    end

    test "every function that an API has for tables is explained" do
      for {name, _arity} <- HandlerTables.__info__(:functions),
          String.starts_with?(to_string(name), "table_") do
        assert text("tables") =~ "#{name}("
      end
    end

    test "every role is explained" do
      roles =
        Ecto.Enum.values(Blackboex.Organizations.Membership, :role) ++
          Ecto.Enum.values(Blackboex.Projects.ProjectMembership, :role)

      for role <- roles, do: assert(text("people") =~ "| `#{role}` |")
    end

    test "every setting of the server is explained" do
      settings = File.read!(Path.expand("../../../../../.env.example", __DIR__))

      for [_all, name] <- Regex.scan(~r/^# ([A-Z_]+)=/m, settings),
          do: assert(text("self_hosting") =~ name)
    end

    test "the modules that it names can be used" do
      assert "Jason" in SecurityConfig.allowed_modules()
      assert "Blackboex.Playgrounds.Http" in Executor.allowed_modules()
    end
  end

  describe "sample_for/1" do
    test "finds the page of a screen, also for the ones inside it" do
      assert Guide.sample_for("/tables").id == "tables"
      assert Guide.sample_for("/tables/new").id == "tables"
      assert Guide.sample_for("/settings/api-keys").id == "api_test_publish"
      assert Guide.sample_for("/").id == "overview"
      assert Guide.sample_for("/apis/my-api/edit/chat").id == "apis"
      assert Guide.sample_for("/nothing") == nil
    end
  end

  describe "in a workspace" do
    setup do
      org = org_fixture(%{user: user_fixture(), materialize_samples: true})
      %{org: org, project: Projects.get_default_project(org.id)}
    end

    test "every address is a real one", %{org: org, project: project} do
      guide = Samples.guide(project.id)
      assert length(guide) == length(Manifest.list_by_kind(:page))

      base = "/orgs/#{org.slug}/projects/#{project.slug}"
      welcome = hd(guide).page
      tables = Pages.get_page(project.id, Samples.guide_page(org.id, "/tables").id)

      assert welcome.content =~ "](#{base}/pages/#{tables.slug})"
      assert welcome.content =~ "](/orgs/#{org.slug}/projects)"

      for %{page: page} <- guide, do: assert(GuideContent.references(page.content) == [])
    end

    test "a screen without a page opens the first one", %{org: org, project: project} do
      page = Samples.guide_page(org.id, "/nothing")
      assert page.id == hd(Samples.guide(project.id)).page.id
      assert page.project.id == project.id
    end

    test "there is no guide without the project of samples", %{org: org, project: project} do
      {:ok, _project} = Projects.delete_project(project)
      assert Samples.guide_page(org.id, "/tables") == nil
    end
  end
end
