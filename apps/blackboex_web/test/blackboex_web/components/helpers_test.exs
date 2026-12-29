defmodule BlackboexWeb.Components.HelpersTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  import BlackboexWeb.ComponentHelpers, only: [height_style: 2]
  import BlackboexWeb.Components.Helpers, only: [format_changeset_errors: 1]

  test "format_changeset_errors/1 has each field, with the numbers in the messages" do
    changeset =
      {%{}, %{name: :string, slug: :string}}
      |> Ecto.Changeset.change(name: "ab")
      |> Ecto.Changeset.validate_length(:name, min: 3)
      |> Ecto.Changeset.add_error(:slug, "is taken")

    assert format_changeset_errors(changeset) ==
             "name: should be at least 3 character(s); slug: is taken"
  end

  test "height_style/2 joins the height and the other styles" do
    assert height_style(nil, nil) == nil
    assert height_style(nil, "color: red") == "color: red"
    assert height_style("10rem", nil) == "height: 10rem;"
    assert height_style("10rem", "color: red") == "height: 10rem; color: red"
  end
end
