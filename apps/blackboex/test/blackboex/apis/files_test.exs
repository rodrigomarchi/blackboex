defmodule Blackboex.Apis.FilesTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.Apis

  test "infer_file_type/1 reads the type from the path" do
    assert Apis.infer_file_type("/src/handler.ex") == "source"
    assert Apis.infer_file_type("/test/handler_test.ex") == "test"
    assert Apis.infer_file_type("/README.md") == "doc"
    assert Apis.infer_file_type("") == "source"
  end
end
