defmodule BlackboexWeb.ComponentHelpersTest do
  use ExUnit.Case, async: true

  import BlackboexWeb.ComponentHelpers
  import Phoenix.Component
  import Phoenix.LiveViewTest

  @moduletag :unit

  describe "side_variant/2" do
    test "centers horizontally by default for top and bottom" do
      assert side_variant("top") ==
               "left-1/2 -translate-x-1/2 slide-in-from-left-1/2 bottom-full mb-2"
    end

    test "aligns horizontally for top and bottom" do
      assert side_variant("bottom", "end") == "right-0 top-full mt-2"
    end

    test "aligns vertically for left and right" do
      assert side_variant("left", "start") == "top-0 right-full mr-2"
      assert side_variant("right", "end") == "bottom-0 left-full ml-2"
    end
  end

  describe "variant_class/2" do
    @config %{
      variants: %{
        variant: %{default: "v-default", outline: "v-outline"},
        size: %{default: "s-default", lg: "s-lg"}
      },
      default_variants: %{variant: "default", size: "default"}
    }

    test "uses the given variants" do
      assert variant_class(@config, %{variant: "outline", size: "lg"})
             |> String.split()
             |> Enum.sort() ==
               ["s-lg", "v-outline"]
    end

    test "falls back to the default variants" do
      assert variant_class(@config, %{variant: "outline"}) |> String.split() |> Enum.sort() ==
               ["s-default", "v-outline"]
    end
  end

  describe "dynamic/1" do
    test "renders an HTML tag and forwards attributes" do
      assigns = %{}

      assert rendered_to_string(~H|<.dynamic tag="button" class="x">Go</.dynamic>|) ==
               ~s|<button class="x">Go</button>|
    end

    test "renders a function component" do
      assigns = %{}

      assert rendered_to_string(~H|<.dynamic tag={&shout/1} text="hi" />|) == "<b>hi</b>"
    end
  end

  describe "prepare_assign/1" do
    test "takes id, name and value from the form field" do
      field = to_form(%{"email" => "a@b.c"}, as: :user)[:email]

      assert %{id: "user_email", name: "user[email]", value: "a@b.c", field: nil} =
               prepare_assign(%{__changed__: nil, field: field})
    end

    test "explicit values win over the form field" do
      field = to_form(%{"email" => "a@b.c"}, as: :user)[:email]

      assert %{id: "x", value: "z"} =
               prepare_assign(%{__changed__: nil, field: field, id: "x", value: "z"})
    end

    test "uses the default value when the value is empty" do
      assert %{value: "d"} =
               prepare_assign(%{:__changed__ => nil, :value => "", :"default-value" => "d"})
    end
  end

  describe "style/1" do
    test "joins property maps and raw strings" do
      assert style([%{"--w": "1rem"}, "color: red"]) == "--w: 1rem;; color: red"
    end
  end

  defp shout(assigns), do: ~H"<b>{@text}</b>"

  test "merge_classes/1 knows the smallest size of text" do
    assert merge_classes(["text-xs font-bold", "text-2xs text-success"]) ==
             "font-bold text-2xs text-success"

    assert merge_classes(["text-2xs", nil, false, ["text-sm"]]) == "text-sm"
  end
end
