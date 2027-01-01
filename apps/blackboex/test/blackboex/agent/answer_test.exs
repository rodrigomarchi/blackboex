defmodule Blackboex.Agent.AnswerTest do
  use ExUnit.Case, async: true

  alias Blackboex.Agent.Answer

  @moduletag :unit

  @handler "/src/handler.ex"
  @files [%{path: @handler, content: "def handle(x), do: x\n", file_type: "source"}]

  defp edit(path, search, replace),
    do: "<<<< #{path}\n<<<<<<< SEARCH\n#{search}\n=======\n#{replace}\n>>>>>>> REPLACE\n"

  describe "apply/2" do
    test "writes whole files, new ones too, and ignores what is around them" do
      answer = """
      Here it is:

      <<<< /src/prices.ex
      ```elixir
      defmodule Prices do
        @doc \"\"\"
        ```
        find(1)
        ```
        \"\"\"
        def find(_id), do: 1
      end
      ```

      <<<< #{@handler}
      ```elixir
      def handle(x), do: Prices.find(x)
      ```
      Done.
      """

      assert %{files: [handler, prices], problems: [], disputes: []} =
               Answer.apply(@files, answer)

      assert handler.content == "def handle(x), do: Prices.find(x)\n"
      assert %{path: "/src/prices.ex", file_type: "source"} = prices
      assert prices.content =~ "find(1)\n  ```"
    end

    test "changes only a part with an edit" do
      assert %{files: [%{content: "def handle(x), do: x + 1\n"}], problems: []} =
               Answer.apply(@files, edit(@handler, "do: x", "do: x + 1"))
    end

    test "an edit without lines to put takes the old ones out" do
      files = [%{hd(@files) | content: "a = 1\nb = 2\n"}]
      answer = "<<<< #{@handler}\n<<<<<<< SEARCH\na = 1\n=======\n>>>>>>> REPLACE\n"
      assert %{files: [%{content: content}], problems: []} = Answer.apply(files, answer)
      assert String.trim(content) == "b = 2"
    end

    test "an edit that cannot be applied changes nothing, and the model hears why" do
      for {answer, problem} <- [
            {edit(@handler, "nothing like this", "x"), "is not in it"},
            {edit("/src/none.ex", "a", "b"), "There is no file /src/none.ex"},
            {"<<<< /etc/passwd\n```elixir\n1\n```", "/etc/passwd"},
            {"<<<< /test/new_test.ex\n```elixir\n1\n```", "/test/new_test.ex"},
            {"<<<< #{@handler}\n```elixir\ndef handle(", "does not end"},
            {"<<<< #{@handler}\nnothing", "has no code"},
            {"I do not know", "no files"}
          ] do
        assert %{files: @files, problems: [said]} = Answer.apply(@files, answer)
        assert said =~ problem
      end
    end

    test "a test that exists can change" do
      files = @files ++ [%{path: "/test/a_test.ex", content: "one", file_type: "test"}]

      assert %{problems: [], files: [_, %{content: "two"}]} =
               Answer.apply(files, edit("/test/a_test.ex", "one", "two"))
    end

    test "says with which examples the model does not agree" do
      answer = "<<<< DISPUTE too heavy\n30 kg is allowed.\n\n<<<< DISPUTE other\nNo.\n"

      assert %{files: @files, problems: [], disputes: disputes} = Answer.apply(@files, answer)
      assert disputes == [{"too heavy", "30 kg is allowed."}, {"other", "No."}]
    end
  end

  describe "stream/2" do
    defp events(tokens) do
      test = self()
      {push, finish} = Answer.stream(&send(test, {:event, &1}), &send(test, {:text, &1}))
      Enum.each(tokens, push)
      finish.()
      received()
    end

    defp received do
      receive do
        event -> [event | received()]
      after
        0 -> []
      end
    end

    test "shows the code of each file, and nothing else" do
      answer =
        "Sure\n<<<< /src/a.ex\n```elixir\none\ntwo\n```\n<<<< /src/b.ex\n```elixir\nthree\n```\nBye"

      expected = [
        {:event, {:file_started, %{path: "/src/a.ex"}}},
        {:text, "one\n"},
        {:text, "two\n"},
        {:event, {:file_completed, %{path: "/src/a.ex"}}},
        {:event, {:file_started, %{path: "/src/b.ex"}}},
        {:text, "three\n"},
        {:event, {:file_completed, %{path: "/src/b.ex"}}}
      ]

      assert events([answer]) == expected
      assert events(String.graphemes(answer)) == expected
    end

    test "a fence in the documentation is part of the code" do
      answer = "<<<< /src/a.ex\n```elixir\none\n```\ntwo\n```\nthree\n```\n"
      shown = for {:text, text} <- events([answer]), into: "", do: text
      assert shown == "one\n```\ntwo\n```\nthree\n"
    end

    test "edits are not code to show" do
      assert events([edit("/src/a.ex", "one", "two")]) == []
    end
  end
end
