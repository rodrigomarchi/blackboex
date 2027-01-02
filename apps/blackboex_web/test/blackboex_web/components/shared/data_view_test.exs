defmodule BlackboexWeb.Components.Shared.DataViewTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :unit

  import BlackboexWeb.Components.Shared.DataView

  defp text(data), do: render_component(&data_view/1, data: data)

  test "an object has a line for each field" do
    html = text(%{"unit_price" => 4.5, "sold" => false, "note" => nil, "tags" => ["a"]})
    for part <- ["Unit price", "4.5", "No", "—", "Tags"], do: assert(html =~ part)
    refute html =~ "&quot;"
  end

  test "an object inside another has its lines too, and what is deeper is JSON" do
    html =
      text(%{
        "reply" => %{
          "text" => "Hello\n\nBye",
          "is_urgent" => true,
          "more" => %{"a" => %{"b" => 1}}
        }
      })

    for part <- ["Reply", "Is urgent", "Yes", "Hello\n\nBye"], do: assert(html =~ part)
    refute html =~ "&quot;text&quot;"
    assert html =~ "&quot;b&quot;: 1"
  end

  test "a list has a line for each item, and its objects have their fields" do
    html =
      text(%{"lines" => [%{"unit_price" => 2}, %{"unit_price" => 3}], "names" => ["Ana", "Bia"]})

    assert length(String.split(html, "Unit price</dt>")) == 3
    for part <- ["Ana", "Bia", "<li"], do: assert(html =~ part)
    refute html =~ "&quot;"
  end

  test "a time is in the clock of who reads it" do
    html = text(%{"at" => "2027-01-02T13:55:00.275739Z", "note" => "2027-01-02Too late"})
    assert html =~ "<time"
    assert html =~ "Jan 2, 2027, 13:55"
    assert html =~ "2027-01-02Too late"
  end

  test "shows any other value, and nothing when there is no data" do
    assert text("<b>hi</b>") =~ "&lt;b&gt;hi"
    assert text([1, 2]) =~ "2"
    for empty <- [nil, "", %{}, []], do: assert(text(empty) == "")
  end
end
