defmodule Blackboex.Samples.GuideContent do
  @moduledoc """
  The text of a page of the guide, with what it says about the real workspace:

  - `{{flow:hello_world}}` is the address of a sample. Also `api`, `form`, `chat`, `playground`
    and `page`
  - `{{screen:/tables}}` is a screen of the project, and `{{org:/members}}` one of the organization
  - `{{examples:flow}}` is the list of all the samples of a kind, by category

  An address that does not exist raises, so a page never has a broken link.
  """

  alias Blackboex.Samples.Manifest

  @kinds %{
    "api" => :api,
    "flow" => :flow,
    "form" => :form,
    "chat" => :chat,
    "page" => :page,
    "playground" => :playground
  }

  @reference ~r/\{\{(api|flow|form|chat|page|playground|screen|org|examples):([^}]+)\}\}/

  @typedoc "The address of the project, of the organization, and of each sample."
  @type addresses :: %{
          project: String.t(),
          organization: String.t(),
          samples: %{{Manifest.kind(), String.t()} => String.t()}
        }

  @doc "What a text points to: the kind and the id of each reference."
  @spec references(String.t()) :: [{String.t(), String.t()}]
  def references(text),
    do: for([_all, type, value] <- Regex.scan(@reference, text), do: {type, value})

  @spec render(String.t(), addresses()) :: String.t()
  def render(text, addresses),
    do: Regex.replace(@reference, text, fn _all, type, value -> value(type, value, addresses) end)

  defp value("screen", path, addresses), do: addresses.project <> path
  defp value("org", path, addresses), do: addresses.organization <> path

  defp value("examples", kind, addresses) do
    groups =
      @kinds
      |> Map.fetch!(kind)
      |> Manifest.list_by_kind()
      |> Enum.group_by(& &1.category)
      |> Enum.sort()

    case groups do
      [{_only, samples}] ->
        list(samples, addresses)

      many ->
        Enum.map_join(many, "\n", fn {name, s} -> "### #{name}\n\n#{list(s, addresses)}" end)
    end
  end

  defp value(kind, id, addresses),
    do: Map.fetch!(addresses.samples, {Map.fetch!(@kinds, kind), id})

  defp list(samples, addresses) do
    rows =
      Enum.map_join(samples, "\n", fn sample ->
        address = Map.fetch!(addresses.samples, {sample.kind, sample.id})
        "| [#{cell(sample.name)}](#{address}) | #{cell(sample.description)} |"
      end)

    "| Example | What it does |\n|---|---|\n#{rows}\n"
  end

  defp cell(text), do: String.replace(text, "|", "\\|")
end
