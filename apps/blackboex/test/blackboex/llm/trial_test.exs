defmodule Blackboex.LLM.TrialTest do
  # The client is the same for all the processes
  use Blackboex.DataCase, async: false

  import Blackboex.FakeProvider

  alias Blackboex.LLM
  alias Blackboex.LLM.Usage

  @moduletag :integration
  @moduletag :capture_log

  setup :create_user_and_org

  # What a model without one of the abilities answers
  defp answer(body, broken) do
    tool = get_in(body, ["tools", Access.at(0), "function", "name"])

    cond do
      body["stream"] -> if broken == :stream, do: {:status, 400}, else: {:text, "ok"}
      tool == "say" -> if broken == :tools, do: {:text, "ok"}, else: {:tool, "say", %{word: "ok"}}
      tool || body["response_format"] -> fields(broken)
      true -> if broken == :text, do: {:status, 401}, else: {:text, "ok"}
    end
  end

  defp fields(:fields), do: {:status, 400}
  defp fields(_broken), do: {:object, %{word: "ok"}}

  defp run(ctx, broken) do
    integration = fake_provider(ctx.project, &answer(&1, broken))
    LLM.test_integration(integration, ctx.user.id)
  end

  test "a model that can do everything", ctx do
    assert run(ctx, nil) == [text: :ok, stream: :ok, tools: :ok, fields: :ok]
    assert length(requests()) == 4
    assert Repo.aggregate(where(Usage, project_id: ^ctx.project.id), :count) == 4
  end

  test "says which ability does not work, and tries the others", ctx do
    for broken <- [:stream, :tools, :fields] do
      assert [{^broken, {:error, _reason}}] = Enum.reject(run(ctx, broken), &(elem(&1, 1) == :ok))
    end
  end

  test "without an answer there is nothing else to try, and it asks once", ctx do
    assert [text: {:error, _reason}] = run(ctx, :text)
    assert length(requests()) == 1
  end
end
