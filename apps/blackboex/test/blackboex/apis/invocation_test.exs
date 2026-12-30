defmodule Blackboex.Apis.InvocationTest do
  use Blackboex.DataCase, async: false

  @moduletag :integration

  alias Blackboex.Apis
  alias Blackboex.Apis.InvocationLog

  defp api(content) do
    api = api_fixture()
    api_file_fixture(%{api: api, content: content})
    api
  end

  test "answers what a client gets, and records the call" do
    api = api("def handle(%{\"n\" => n}), do: %{double: n * 2}")

    assert {:ok, %{status: 200, body: %{"double" => 6}}} =
             Apis.call(api, "POST", [], %{"n" => 3})

    assert %{status_code: 200, method: "POST"} = Repo.get_by(InvocationLog, api_id: api.id)
  end

  test "an error in the code is an answer, not a crash" do
    api = api("def handle(_params), do: raise(\"broken\")")
    assert {:ok, %{status: 500, body: %{"error" => _error}}} = Apis.call(api, "POST", [], %{})
  end

  test "code that does not compile" do
    assert {:error, :compilation_failed} = Apis.call(api("def handle("), "POST", [], %{})
  end
end
