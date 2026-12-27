defmodule Blackboex.LLM.EveryProviderTest do
  @moduledoc """
  Every provider of the form answers a text and a stream, also the ones that ReqLLM never
  recorded: they get a recording of the same protocol.
  """

  alias Blackboex.LLM
  alias Blackboex.LLM.Providers
  alias Blackboex.ReqLLMFixtures

  use Blackboex.DataCase,
    async: true,
    parameterize: for(provider <- Providers.list(), do: %{provider: provider.id})

  import Blackboex.ReqLLMCase

  @moduletag :integration
  @moduletag :capture_log

  @values %{
    service_account_json: nil,
    access_key_id: nil,
    secret_access_key: nil,
    session_token: nil,
    region: "us-east-1",
    headers: "X-Gateway-Token: gateway-secret\nX-Team: blackboex"
  }

  setup %{provider: id} do
    {user, org} = user_and_org_fixture()
    project = Blackboex.Projects.get_default_project(org.id)
    {:ok, provider} = Providers.get(id)

    {:ok, _integration} =
      LLM.create_integration(project, %{
        "provider" => id,
        "model" => List.first(Providers.models(provider)) || "some-model",
        "base_url" => if(provider.base_url_required, do: "https://llm.test/openai/v1"),
        "credentials" =>
          for(
            %{name: name} <- provider.fields,
            name != :access_token or provider.id in ["google_vertex", "openai_codex"],
            into: %{},
            do: {to_string(name), Map.get(@values, name, key())}
          )
      })

    %{user: user, project: project, definition: provider}
  end

  test "answers a text", context do
    options = app_options(context, replay("basic"))

    # Codex only streams
    if context.provider != "openai_codex" do
      assert {:ok, %{content: <<_, _::binary>>, output_tokens: tokens}} =
               LLM.generate_text("Hello", options)

      assert tokens > 0
      assert_sent(context.definition)
    end
  end

  test "streams a text", context do
    test = self()

    options =
      app_options(context, replay("streaming")) ++
        [token_callback: &send(test, {:token, &1})]

    assert {:ok, %{content: <<_, _::binary>>}} = LLM.stream_text("Hello", options)
    assert_received {:token, _token}
    assert_sent(context.definition)
  end

  defp replay(scenario) do
    recording = ReqLLMFixtures.recording("openai", "gpt_4o", scenario)
    ReqLLMFixtures.replay(&ReqLLMFixtures.matching(recording, &1))
  end

  defp assert_sent(provider) do
    assert_received {:llm_request, %{headers: headers, body: body, url: url}}

    assert headers["x-gateway-token"] == "gateway-secret"
    assert headers["x-team"] == "blackboex"

    if Enum.any?(provider.fields, &(&1.name in [:api_key, :access_token])),
      do: assert(inspect({headers, body, url}, limit: :infinity) =~ key())
  end
end
