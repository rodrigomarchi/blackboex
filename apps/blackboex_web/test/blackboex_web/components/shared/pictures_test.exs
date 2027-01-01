defmodule BlackboexWeb.Components.Shared.PicturesTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias BlackboexWeb.Components.Shared.Pictures

  test "excerpt/1 is the first text, as a person reads it" do
    assert Pictures.excerpt("# Title\n\nUse &lt;b&gt; **or** [this](/x) &amp;amp;") ==
             "Use <b> or this &amp;"

    assert Pictures.excerpt(nil) == nil
  end
end
