defmodule Blackboex.CodeGen.SandboxTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.CodeGen.Sandbox

  # We'll create real compiled modules for sandbox testing
  defmodule NormalHandler do
    def call(params) do
      x = Map.get(params, "a", 0)
      y = Map.get(params, "b", 0)
      %{result: x + y}
    end
  end

  defmodule InfiniteLoopHandler do
    def call(_params) do
      loop()
    end

    defp loop, do: loop()
  end

  defmodule MemoryHogHandler do
    def call(_params) do
      # Allocate a huge list to exceed heap limit
      build_list([], 10_000_000)
    end

    defp build_list(acc, 0), do: acc
    defp build_list(acc, n), do: build_list([n | acc], n - 1)
  end

  defmodule RuntimeErrorHandler do
    def call(_params) do
      _ = 1 / 0
    end
  end

  defmodule ExceptionHandler do
    def call(_params) do
      raise "something went wrong"
    end
  end

  describe "execute/3" do
    test "executes normal function and returns result" do
      assert {:ok, %{result: 3}} = Sandbox.execute(NormalHandler, %{"a" => 1, "b" => 2})
    end

    test "returns :timeout for infinite loop" do
      assert {:error, :timeout} = Sandbox.execute(InfiniteLoopHandler, %{}, timeout: 50)
    end

    @tag :capture_log
    test "returns :memory_exceeded for excessive allocation" do
      assert {:error, :memory_exceeded} = Sandbox.execute(MemoryHogHandler, %{})
    end

    test "returns runtime error for division by zero" do
      assert {:error, {:exception, _message}} = Sandbox.execute(RuntimeErrorHandler, %{})
    end

    test "returns exception for raised errors" do
      assert {:error, {:exception, message}} = Sandbox.execute(ExceptionHandler, %{})
      assert message =~ "something went wrong"
    end

    test "caller process survives sandbox failure" do
      me = self()
      assert Process.alive?(me)

      assert {:error, :timeout} = Sandbox.execute(InfiniteLoopHandler, %{}, timeout: 50)

      # Caller still alive
      assert Process.alive?(me)
    end

    test "respects custom timeout option" do
      # Short timeout should trigger before the loop would naturally end
      assert {:error, :timeout} = Sandbox.execute(InfiniteLoopHandler, %{}, timeout: 20)
    end

    test "handles empty params" do
      assert {:ok, %{result: 0}} = Sandbox.execute(NormalHandler, %{})
    end

    test "handles params with various types" do
      params = %{"a" => 10, "b" => 20}
      assert {:ok, %{result: 30}} = Sandbox.execute(NormalHandler, params)
    end

    test "concurrent sandbox executions don't interfere" do
      tasks =
        for i <- 1..5 do
          Task.async(fn ->
            Sandbox.execute(NormalHandler, %{"a" => i, "b" => i})
          end)
        end

      results = Task.await_many(tasks, 5_000)

      for {result, i} <- Enum.with_index(results, 1) do
        assert {:ok, %{result: expected}} = result
        assert expected == i * 2
      end
    end

    test "exception message is captured correctly" do
      assert {:error, {:exception, msg}} = Sandbox.execute(ExceptionHandler, %{})
      assert msg == "something went wrong"
    end
  end

  # ──────────────────────────────────────────────────────────────
  # execute_plug/3
  # ──────────────────────────────────────────────────────────────

  defmodule NormalPlug do
    @behaviour Plug

    @impl true
    def init(opts), do: opts

    @impl true
    def call(conn, _opts) do
      Plug.Conn.send_resp(conn, 200, ~s|{"status": "ok"}|)
    end
  end

  defmodule SlowPlug do
    @behaviour Plug

    @impl true
    def init(opts), do: opts

    @impl true
    def call(_conn, _opts) do
      Process.sleep(:infinity)
    end
  end

  defmodule CrashingPlug do
    @behaviour Plug

    @impl true
    def init(opts), do: opts

    @impl true
    def call(_conn, _opts) do
      raise "plug crashed"
    end
  end

  defmodule MemoryHogPlug do
    @behaviour Plug

    @impl true
    def init(opts), do: opts

    @impl true
    def call(conn, _opts) do
      list = Enum.to_list(1..1_000_000)
      Plug.Conn.send_resp(conn, 200, "#{length(list)}")
    end
  end

  defmodule HeaderPlug do
    @behaviour Plug

    @impl true
    def init(opts), do: opts

    @impl true
    def call(conn, _opts) do
      conn
      |> Plug.Conn.assign(:handler_error, "detail")
      |> Plug.Conn.put_resp_header("x-inner", "2")
      |> Plug.Conn.send_resp(422, "invalid")
    end
  end

  defmodule SilentPlug do
    @behaviour Plug

    @impl true
    def init(opts), do: opts

    @impl true
    def call(conn, _opts), do: conn
  end

  describe "execute_plug/3" do
    test "executes normal plug and returns conn" do
      conn = Plug.Test.conn(:get, "/test")
      assert {:ok, result_conn} = Sandbox.execute_plug(NormalPlug, conn)
      assert result_conn.status == 200
      assert result_conn.resp_body == ~s|{"status": "ok"}|
    end

    test "returns exception for crashing plug" do
      conn = Plug.Test.conn(:get, "/test")
      assert {:error, {:exception, msg}} = Sandbox.execute_plug(CrashingPlug, conn)
      assert msg =~ "plug crashed"
    end

    test "returns timeout for slow plug" do
      conn = Plug.Test.conn(:get, "/test")
      assert {:error, :timeout} = Sandbox.execute_plug(SlowPlug, conn, timeout: 50)
    end

    test "stops a plug that exceeds the memory limit" do
      conn = Plug.Test.conn(:get, "/test")

      assert {:error, :memory_exceeded} =
               Sandbox.execute_plug(MemoryHogPlug, conn, max_heap_size: 100_000)
    end

    test "sends the response from the calling process, running before_send there" do
      test_pid = self()

      conn =
        :get
        |> Plug.Test.conn("/test")
        |> Plug.Conn.register_before_send(fn conn ->
          send(test_pid, {:before_send, self()})
          conn
        end)

      assert {:ok, %{state: :sent}} = Sandbox.execute_plug(NormalPlug, conn)
      assert_received {:before_send, ^test_pid}
      refute_received {:before_send, _other_pid}
    end

    test "keeps headers and assigns set by the plug" do
      conn = :get |> Plug.Test.conn("/test") |> Plug.Conn.put_resp_header("x-outer", "1")

      assert {:ok, result} = Sandbox.execute_plug(HeaderPlug, conn)
      assert Plug.Conn.get_resp_header(result, "x-outer") == ["1"]
      assert Plug.Conn.get_resp_header(result, "x-inner") == ["2"]
      assert result.assigns.handler_error == "detail"
      assert result.status == 422
    end

    test "returns an error when the plug sends no response" do
      conn = Plug.Test.conn(:get, "/test")
      assert {:error, {:runtime, :no_response}} = Sandbox.execute_plug(SilentPlug, conn)
    end
  end

  defmodule InspectConnPlug do
    @spec init(term()) :: term()
    def init(opts), do: opts

    @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
    def call(conn, _opts) do
      seen = inspect({conn.secret_key_base, conn.private, conn.req_headers, conn.req_cookies})
      Plug.Conn.send_resp(conn, 200, seen)
    end
  end

  test "user code does not see the session of the visitor or the secrets of the instance" do
    conn =
      Plug.Test.conn(:get, "/")
      |> Map.put(:secret_key_base, "hidden-1")
      |> Plug.Conn.put_private(:plug_session, "hidden-2")
      |> Plug.Conn.put_req_header("cookie", "session=hidden-3")
      |> Plug.Conn.put_req_header("authorization", "Bearer hidden-4")
      |> Plug.Conn.put_req_header("x-custom", "visible")
      |> Plug.Conn.fetch_cookies()

    assert {:ok, result} = Sandbox.execute_plug(InspectConnPlug, conn)
    assert result.resp_body =~ "visible"
    refute result.resp_body =~ "hidden"
  end
end
