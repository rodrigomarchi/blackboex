defmodule Blackboex.SlugTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.Slug

  defp put(attrs, opts \\ []) do
    {%{}, %{name: :string, slug: :string}}
    |> Ecto.Changeset.cast(attrs, [:name, :slug])
    |> Slug.put(:name, opts)
  end

  test "comes from the name" do
    assert put(%{name: "  My first API! "}).changes.slug == "my-first-api"
  end

  test "never has two hyphens together" do
    assert put(%{name: "Orders - 2026 -- new"}).changes.slug == "orders-2026-new"
  end

  test "has a random end when it must be unique" do
    assert put(%{name: "My API"}, unique: true).changes.slug =~ ~r/^my-api-[a-z0-9]{6}$/
  end

  test "is valid even when the name has no usable letter" do
    changeset = put(%{name: "日本"}, unique: true)
    assert changeset.valid?
    assert changeset.changes.slug =~ ~r/^[a-z0-9]{6}$/
  end

  test "a name without usable letters also gives a slug that is not unique" do
    assert put(%{name: "日本"}).valid?
  end

  test "keeps the letters that have an accent" do
    assert put(%{name: "Cr\u00E8me Br\u00FBl\u00E9e"}).changes.slug == "creme-brulee"
  end

  test "is valid for a very long name" do
    assert put(%{name: String.duplicate("long name ", 30)}, unique: true).valid?
  end

  test "keeps the given slug, and refuses an invalid one" do
    assert put(%{name: "My API", slug: "other"}).changes.slug == "other"
    refute put(%{name: "My API", slug: "-Bad-"}).valid?
    refute put(%{}).valid?
  end
end
