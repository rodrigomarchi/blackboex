defmodule BlackboexWeb.Components.Shared.DataViewTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :unit

  import BlackboexWeb.Components.Shared.DataView

  defp text(data), do: render_component(&data_view/1, data: data)

  test "an object has a line for each field" do
    html = text(%{"unit_price" => 4.5, "sold" => false, "note" => nil, "tags" => ["a"]})
    for part <- ["Unit price", "4.5", "No", "—", "&quot;a&quot;"], do: assert(html =~ part)
  end

  test "an object inside another has its lines too, and what is deeper is JSON" do
    html =
      text(%{"reply" => %{"text" => "Hello\n\nBye", "is_urgent" => true, "more" => %{"a" => 1}}})

    for part <- ["Reply", "Is urgent", "Yes", "Hello\n\nBye"], do: assert(html =~ part)
    refute html =~ "&quot;text&quot;"
    assert html =~ "&quot;a&quot;: 1"
  end

  test "shows any other value, and nothing when there is no data" do
    assert text("<b>hi</b>") =~ "&lt;b&gt;hi"
    assert text([1, 2]) =~ "2"
    for empty <- [nil, "", %{}, []], do: assert(text(empty) == "")
  end
end
