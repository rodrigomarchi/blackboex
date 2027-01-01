defmodule Blackboex.Organizations.OrganizationEdgeCasesTest do
  use Blackboex.DataCase, async: true

  alias Blackboex.Organizations.Organization

  @moduletag :unit

  describe "slug generation edge cases" do
    test "special characters only still gives a slug" do
      changeset = Organization.changeset(%Organization{}, %{name: "!!!"})
      assert changeset.valid?
      assert Ecto.Changeset.get_change(changeset, :slug) =~ ~r/^[a-z0-9]+$/
    end

    test "spaces only produces invalid slug" do
      changeset = Organization.changeset(%Organization{}, %{name: "   "})
      refute changeset.valid?
    end

    test "unicode characters are stripped from slug" do
      changeset = Organization.changeset(%Organization{}, %{name: "Cafe"})
      assert changeset.valid?
      assert Ecto.Changeset.get_change(changeset, :slug) == "cafe"
    end

    test "a name has at most 100 characters" do
      changeset = Organization.changeset(%Organization{}, %{name: String.duplicate("a", 100)})
      assert changeset.valid?
      assert String.length(Ecto.Changeset.get_change(changeset, :slug)) <= 100

      refute Organization.changeset(%Organization{}, %{name: String.duplicate("a", 101)}).valid?
    end

    test "name with leading/trailing special chars" do
      changeset = Organization.changeset(%Organization{}, %{name: "---my org---"})
      assert changeset.valid?
      assert Ecto.Changeset.get_change(changeset, :slug) == "my-org"
    end

    test "directly provided invalid slug format is rejected" do
      changeset =
        Organization.changeset(%Organization{}, %{name: "My Org", slug: "INVALID SLUG!"})

      refute changeset.valid?

      assert "must contain only lowercase letters, numbers, and hyphens, and not start/end with a hyphen" in errors_on(
               changeset
             ).slug
    end

    test "directly provided valid slug is accepted" do
      changeset = Organization.changeset(%Organization{}, %{name: "My Org", slug: "custom-slug"})
      assert changeset.valid?
      assert Ecto.Changeset.get_change(changeset, :slug) == "custom-slug"
    end
  end
end
