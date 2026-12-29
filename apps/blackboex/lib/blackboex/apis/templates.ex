defmodule Blackboex.Apis.Templates do
  @moduledoc """
  The catalogue of API templates. `Apis.Creation` makes APIs from them.
  """

  alias Blackboex.Samples.Manifest

  @type template :: %{
          id: String.t(),
          name: String.t(),
          description: String.t(),
          category: String.t(),
          icon: String.t(),
          method: String.t(),
          template_type: String.t(),
          files: %{
            handler: String.t(),
            helpers: String.t(),
            request_schema: String.t(),
            response_schema: String.t(),
            test: String.t(),
            readme: String.t()
          },
          param_schema: map(),
          example_request: map(),
          example_response: map(),
          validation_report: map()
        }

  @category_order [
    "AI Agent Tools",
    "Webhooks",
    "Mocks",
    "Prototypes"
  ]

  @doc "Returns all available templates."
  @spec list() :: [template()]
  def list, do: Manifest.list_by_kind(:api)

  @doc "Returns a template by its id, or nil if not found."
  @spec get(String.t()) :: template() | nil
  def get(id) do
    Manifest.get_by_kind_and_id(:api, id)
  end

  @doc "Returns the unique sorted list of categories present in the template library."
  @spec categories() :: [String.t()]
  def categories do
    present =
      list()
      |> Enum.map(& &1.category)
      |> Enum.uniq()
      |> MapSet.new()

    Enum.filter(@category_order, &MapSet.member?(present, &1))
  end

  @doc "Returns templates grouped by category, in canonical category order."
  @spec list_by_category() :: [{String.t(), [template()]}]
  def list_by_category, do: Manifest.group_by_category(:api, @category_order)
end
