defmodule Blackboex.Playgrounds.HttpTest do
  use Blackboex.DataCase, async: false

  alias Blackboex.Playgrounds.Http

  describe "validate_url/1 (via get/1)" do
    test "refuses a private address" do
      assert {:error, "10.0.0.1 is in the private network" <> _} =
               Http.get("http://10.0.0.1/secret")
    end

    test "calls this instance" do
      assert {:error, "connection error" <> _} = Http.get(Http.base_url() <> "/nonexistent")
    end

    test "blocks ftp scheme" do
      assert {:error, "the address must start with http:// or https://"} =
               Http.get("ftp://example.com/file")
    end

    test "blocks file scheme" do
      assert {:error, "the address must start with http:// or https://"} =
               Http.get("file:///etc/passwd")
    end

    test "blocks missing scheme" do
      assert {:error, "the address must start with http:// or https://"} =
               Http.get("example.com/path")
    end
  end

  describe "call count limit" do
    test "enforces max 5 HTTP calls per execution" do
      # Use private IPs — blocked instantly by SSRF check, but still count
      # since check_call_count runs before validate_url
      # Actually, call count is checked first, then URL validation.
      # Private IPs fail at validate_url (after count check passes), so count is NOT incremented.
      # We need URLs that pass validation but fail fast at connection.
      # Use localhost with a port that's unlikely to be listening.
      for _ <- 1..5 do
        result = Http.get("http://localhost:19999/test")

        case result do
          {:error, msg} -> refute msg =~ "call limit exceeded"
          {:ok, _} -> :ok
        end
      end

      # 6th call should be blocked by rate limit
      assert {:error, "HTTP call limit exceeded: max 5 calls per execution"} =
               Http.get("http://localhost:19999/test")
    end
  end

  describe "post/3" do
    test "passes body and headers" do
      # Use private IP to fail fast at SSRF validation
      result =
        Http.post("http://10.0.0.1/test", ~s({"key":"val"}), [
          {"content-type", "application/json"}
        ])

      assert {:error, "10.0.0.1 is in the private network" <> _} = result
    end
  end

  describe "put/3" do
    test "accepts body and headers" do
      result =
        Http.put("http://10.0.0.1/test", ~s({"key":"val"}), [{"content-type", "application/json"}])

      assert {:error, "10.0.0.1 is in the private network" <> _} = result
    end
  end

  describe "patch/3" do
    test "accepts body and headers" do
      result =
        Http.patch("http://10.0.0.1/test", ~s({"key":"val"}), [
          {"content-type", "application/json"}
        ])

      assert {:error, "10.0.0.1 is in the private network" <> _} = result
    end
  end

  describe "delete/2" do
    test "accepts url and headers" do
      result = Http.delete("http://10.0.0.1/test", [{"x-custom", "val"}])
      assert {:error, "10.0.0.1 is in the private network" <> _} = result
    end
  end
end
