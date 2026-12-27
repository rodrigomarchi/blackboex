defmodule Blackboex.Testing.ResponseValidatorTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.Testing.ResponseValidator

  test "a 2xx response with a JSON body is valid" do
    assert ResponseValidator.validate(%{status: 200, body: ~s({"total": 10})}) == []
    assert ResponseValidator.validate(%{status: 201, body: "[1, 2]"}) == []
  end

  test "a status outside 2xx is a violation" do
    for status <- [302, 404, 500] do
      assert [%{type: :unexpected_status}] =
               ResponseValidator.validate(%{status: status, body: "{}"})
    end
  end

  test "a body that is not JSON is a violation" do
    assert [%{type: :invalid_json}] =
             ResponseValidator.validate(%{status: 200, body: "<html></html>"})
  end

  test "a body that is not text is not checked" do
    assert ResponseValidator.validate(%{status: 200, body: nil}) == []
  end
end
