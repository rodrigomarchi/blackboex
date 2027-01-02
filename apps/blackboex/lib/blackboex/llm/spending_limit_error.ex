defmodule Blackboex.LLM.SpendingLimitError do
  @moduledoc """
  Why a call to a model did not start: the project or the flow already spent what it can in this
  month. The message is for people.
  """

  alias Blackboex.LLM.Cost

  defexception [:message, :scope, :limit]

  @type t :: %__MODULE__{message: String.t(), scope: :project | :flow, limit: Cost.t()}

  @doc "What every message of this error says."
  @spec reached() :: String.t()
  def reached, do: "reached its limit of AI spending"

  @impl true
  def exception(options) do
    scope = Keyword.fetch!(options, :scope)
    limit = Keyword.fetch!(options, :limit)

    %__MODULE__{
      scope: scope,
      limit: limit,
      message: "This #{scope} #{reached()} for the month (#{Cost.format(limit)})."
    }
  end
end
