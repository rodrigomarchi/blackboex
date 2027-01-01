defmodule Blackboex.Apis.FileNamesTest do
  use Blackboex.DataCase, async: true

  @moduletag :unit

  alias Blackboex.Apis
  alias Blackboex.CodeGen

  test "each kind of file has its folder, and a name becomes the name of a file" do
    assert Apis.new_file_path(:source, "Price Rules") == {:ok, "/src/price_rules.ex"}
    assert Apis.new_file_path(:source, " pre\u00E7os.ex ") == {:ok, "/src/precos.ex"}
    assert Apis.new_file_path(:test, "prices") == {:ok, "/test/prices_test.ex"}
    assert Apis.new_file_path(:test, "prices_test.ex") == {:ok, "/test/prices_test.ex"}
    assert Apis.new_file_path(:doc, "How to call.md") == {:ok, "/docs/how_to_call.md"}
  end

  test "a name that makes no file, or takes the name of a module of Elixir, is refused" do
    for name <- ["", " .ex", "🚀", "2_prices", String.duplicate("a", 61)] do
      assert {:error, reason} = Apis.new_file_path(:source, name)
      assert reason =~ "letter"
    end

    assert {:error, reason} = Apis.new_file_path(:source, "Enum")
    assert reason =~ "Elixir already has Enum"
    assert {:ok, _path} = Apis.new_file_path(:doc, "Enum")
  end

  test "a file keeps its folder with another name" do
    assert Apis.renamed_file_path("/src/rules/prices.ex", "taxes") == {:ok, "/src/rules/taxes.ex"}
    assert Apis.renamed_file_path("/test/a_test.ex", "b") == {:ok, "/test/b_test.ex"}
    assert Apis.renamed_file_path("/README.md", "intro") == {:ok, "/intro.md"}
  end

  test "what a new file starts with passes the checks" do
    text = Apis.new_file_text("/src/price_rules.ex")
    assert text =~ "defmodule PriceRules do"
    assert Enum.all?(CodeGen.lint(text), &(&1.issues == []))

    assert Apis.new_file_text("/test/prices_test.ex") =~ "defmodule PricesTest do"
    assert Apis.new_file_text("/docs/how_to_call.md") == "# How to call\n"
  end
end
