defmodule Blackboex.Agents.SingleCallTest do
  use Blackboex.DataCase, async: true

  import Mox

  @moduletag :integration

  alias Blackboex.Agents.SingleCall
  alias Blackboex.LLM.ClientMock

  @answer %{content: "answer", usage: %{input_tokens: 3, output_tokens: 5}}

  setup :create_user_and_org

  defp run(ctx, opts \\ [], check \\ &{:ok, %{text: &1}}) do
    owner = [
      project_id: ctx.project.id,
      organization_id: ctx.org.id,
      user_id: ctx.user.id,
      provider: :stub,
      model: "stub:model"
    ]

    SingleCall.run("test", "system", "prompt", [client: ClientMock] ++ owner ++ opts, check)
  end

  defp answers(answers) do
    for answer <- answers do
      expect(ClientMock, :stream_text, fn prompt, _opts ->
        send(self(), {:prompt, prompt})
        {:ok, %{@answer | content: answer}}
      end)
    end
  end

  defp wants_good("good"), do: {:ok, %{text: "good"}}
  defp wants_good(_other), do: {:error, "it is not good"}

  test "gives what the check reads, and tells what the call used", ctx do
    expect(ClientMock, :stream_text, fn "prompt", opts ->
      assert opts[:system] == "system"
      {:ok, @answer}
    end)

    assert {:ok, %{text: "answer"}} = run(ctx, on_usage: &send(self(), {:usage, &1}))
    assert_received {:usage, %{input_tokens: 3, output_tokens: 5}}
  end

  test "sends each token to the callback", ctx do
    test = self()

    expect(ClientMock, :stream_text, fn "prompt", _opts ->
      {:ok, stream_response_fixture("one two", %{input_tokens: 1, output_tokens: 2})}
    end)

    callback = fn token ->
      send(test, {:token, token})
      :ok
    end

    assert {:ok, %{text: "one two"}} = run(ctx, token_callback: callback)
    assert_received {:token, _token}
  end

  test "the model hears what is wrong, and corrects it", ctx do
    answers(["bad", "good"])
    assert {:ok, %{text: "good"}} = run(ctx, [], &wants_good/1)
    assert_received {:prompt, "prompt"}
    assert_received {:prompt, correction}

    assert [[%{text: "prompt"}], [%{text: "bad"}], [%{text: problem}]] =
             Enum.map(correction, & &1.content)

    assert problem =~ "it is not good"
    # The person reads the last answer, and never saw the first one
    assert problem =~ "Nobody saw that answer"
  end

  test "after two corrections the person hears the problem", ctx do
    answers(["bad", "bad", "bad"])
    assert {:error, error} = run(ctx, [], &wants_good/1)
    assert error =~ "could not correct it: it is not good"
  end

  test "an answer that is good to show is not lost when the model cannot correct it", ctx do
    answers(["bad", "bad", "last"])
    assert {:ok, %{text: "last"}} = run(ctx, [], &{:error, "almost", %{text: &1}})
  end

  test "a failure of the provider is a sentence, and is not a reason to correct", ctx do
    expect(ClientMock, :stream_text, fn _prompt, _opts -> {:error, :timeout} end)
    assert {:error, "The AI provider took too long to answer"} = run(ctx)
  end
end
