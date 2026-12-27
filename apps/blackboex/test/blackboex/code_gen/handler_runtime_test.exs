defmodule Blackboex.CodeGen.HandlerRuntimeTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.CodeGen.HandlerRuntime

  test "env/1 returns the value, or nil when it is not defined" do
    assert HandlerRuntime.env("TOKEN") == nil
    HandlerRuntime.put_all(%{"TOKEN" => "abc"})
    assert HandlerRuntime.env("TOKEN") == "abc"
    assert HandlerRuntime.env("OTHER") == nil
  end

  test "values belong to one process" do
    HandlerRuntime.put_env("TOKEN", "abc")
    assert Task.await(Task.async(fn -> HandlerRuntime.env("TOKEN") end)) == nil
  end

  test "error_detail/1 hides env values, including one that contains another" do
    HandlerRuntime.put_all(%{"SHORT" => "secret-1", "LONG" => "secret-1-extended"})
    detail = HandlerRuntime.error_detail(%RuntimeError{message: "bad secret-1-extended"})
    assert detail == "bad {{env.LONG}}"
  end

  test "error_detail/1 hides internal module names" do
    error = %RuntimeError{message: "in Blackboex.DynamicApi.Api_ab12.Helper"}
    assert HandlerRuntime.error_detail(error) == "in Helper"
  end
end
