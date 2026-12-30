defmodule Blackboex.FlowAgent.Prompts.Examples do
  @moduledoc """
  Compile-time few-shot examples injected into the FlowAgent system prompt.

  Four canonical templates are picked to cover the node-type surface the LLM
  most commonly needs:

    * `hello_world` — conditional 3-way routing (start, elixir_code, condition, end)
    * `rest_api_crud` — HTTP chaining with state interpolation
    * `all_nodes_demo` — webhook_wait + for_each + delay + sub_flow + condition
    * `support_assistant` — ai with answer fields + approval by a person

  Definitions are serialized at compile time so any change to the template
  source triggers recompilation of this module (via the compile-time module
  dependency), keeping the prompt in sync with the live templates.
  """

  alias Blackboex.Samples.FlowTemplates.{AllNodesDemo, HelloWorld, RestApiCrud, SupportAssistant}

  @examples [
    {"Example 1 - hello_world (3-way conditional routing)", HelloWorld.template().definition},
    {"Example 2 - rest_api_crud (HTTP chaining: POST + GET)", RestApiCrud.template().definition},
    {"Example 3 - all_nodes_demo (advanced node type showcase)",
     AllNodesDemo.template().definition},
    {"Example 4 - support_assistant (AI answer with fields, approved by a person)",
     SupportAssistant.template().definition}
  ]

  @serialized Enum.map(@examples, fn {label, def} ->
                {label, Jason.encode!(def, pretty: true)}
              end)

  @doc """
  Returns the pre-serialized few-shot block for inclusion in the system
  prompt. Each example is framed with a human-readable label and wrapped in
  a `~~~json ... ~~~` fence so the LLM learns the exact output format it
  must emit.
  """
  @spec few_shot_json() :: String.t()
  def few_shot_json do
    @serialized
    |> Enum.map_join("\n\n", fn {label, json} -> "#{label}:\n~~~json\n#{json}\n~~~" end)
  end
end
