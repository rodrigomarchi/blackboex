defmodule Blackboex.Docs.DocPrompts do
  @moduledoc """
  The prompt for the README of an API.

  The model says only what the code does. What it cannot know, such as the address, and what we know better,
  such as the examples, is not in its hands.
  """

  alias Blackboex.Apis.Api
  alias Blackboex.LLM.PromptSanitizer

  @spec system_prompt() :: String.t()
  def system_prompt do
    """
    You write the README of an API, for the person who will call it. This person may not program in Elixir. Say what
    the code does, and nothing else. Use these parts, and leave out the ones that have nothing to say:

    - The name as a title, and one or two sentences: what it is for.
    - `## What it receives`: a table with each field, its type, if it is required, and its rules.
    - `## What it answers`: a table with each field and what it means.
    - `## Rules`: what the code calculates or decides, with the numbers that it uses.
    - `## When it refuses`: each case, and what the answer has then.

    How to write:

    - Only the code says what the API does now. The description is what somebody asked for at the start, and can be old: take
      from it only what the API is for, and never a rule, a name or a number that is not in the code.
    - What the code reads from a table or from a setting can change at any time. Say where it comes from, and never its values.
    - Say each thing one time. A short text that is right is better than a long one.
    - An answer that refuses is an answer as the others, with the status 200. What tells them apart is its fields.
    - You do not know the address of the API, its keys, its limits of calls or its other status codes, and another
      screen shows them. Do not write about them.
    - Write no examples of calls, of answers or of code. The ones of the tests go after your text.
    - Write in the language of the description.
    - Answer only with the Markdown.
    """
  end

  @spec build_doc_prompt(Api.t(), String.t() | nil) :: String.t()
  def build_doc_prompt(%Api{} = api, source_code \\ nil) do
    """
    Name: #{sanitize_field(api.name)}
    Description from the start: #{sanitize_field(api.description || "There is none")}

    The code:

    #{PromptSanitizer.block(source_code || "# There is no code", "elixir")}
    """
  end

  defp sanitize_field(text), do: PromptSanitizer.sanitize(text, max_chars: 10_000)
end
