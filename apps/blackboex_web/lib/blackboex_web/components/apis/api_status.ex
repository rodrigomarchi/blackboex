defmodule BlackboexWeb.Components.Apis.ApiStatus do
  @moduledoc "If people can call an API, or what AI does with it now."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.UI.StatusDot

  @working ~w(pending generating validating)

  attr :api, :map, required: true
  attr :generation, :string, default: nil, doc: "when it is newer than the one of the API"

  @spec api_status(map()) :: Phoenix.LiveView.Rendered.t()
  def api_status(%{api: api} = assigns) do
    {status, label} =
      case {assigns.generation || api.generation_status, api.status} do
        {working, _status} when working in @working -> {"running", "AI is working"}
        # People can still call it: a change that failed is not in the code
        {_done, "published"} -> {"active", "Published"}
        {"failed", _status} -> {"failed", "AI did not finish"}
        _not_yet -> {"draft", "Not published"}
      end

    assigns = assign(assigns, status: status, label: label)

    ~H"""
    <.status_dot status={@status} label={@label} pulse={@status == "running"} />
    """
  end
end
