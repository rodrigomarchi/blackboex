defmodule Blackboex.CodeGen.SourceFilesTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.CodeGen.SourceFiles

  @handler %{path: "/src/handler.ex", content: "def handle(_), do: Prices.find()"}
  @prices %{path: "/src/prices.ex", content: "defmodule Prices do\n  def find, do: 1\nend"}

  test "the modules come before, with the name of the API, and have a short name inside" do
    assert {:ok, %{before: before, body: body}} = SourceFiles.build("My.Api", [@handler, @prices])
    assert before =~ "defmodule My.Api.Prices do"
    assert body == "alias My.Api.Prices\ndef handle(_), do: Prices.find()"
  end

  test "a handler can come with its module" do
    handler = %{@handler | content: "defmodule Handler do\ndef handle(_), do: 1\nend"}
    assert {:ok, %{body: "def handle(_), do: 1"}} = SourceFiles.build("My.Api", [handler])
  end

  test "a handler that begins with a module and ends with a function stays as it is" do
    code = "defmodule Request do\n  def a, do: 1\nend\n\ndef handle(_) do\n  1\nend"
    assert {:ok, %{body: ^code}} = SourceFiles.build("My.Api", [%{@handler | content: code}])
  end

  test "code out of a module is refused, with the name of its file" do
    loose = %{@prices | content: "def find, do: 1"}
    handler = %{@handler | content: "def handle(_), do: 1"}
    assert {:error, [problem]} = SourceFiles.build("My.Api", [handler, loose])
    assert problem =~ "/src/prices.ex"
  end

  test "there is nothing to do without files" do
    assert {:error, [_problem]} = SourceFiles.build("My.Api", [])
  end
end
