defmodule BlackboexWeb.Components.UI.ChangeForm do
  @moduledoc """
  The form of a control that stands alone and answers to `phx-change`.

  The browser only sends the change of a control that is inside of a form. The inline controls use
  this, so nobody has to remember it. Without `phx-change` there is no form.
  """
  use BlackboexWeb.Component

  attr :rest, :map, required: true, doc: "the global attributes of the control"
  slot :inner_block, required: true, doc: "the control, with the attributes that stay in it"

  @spec change_form(map()) :: Phoenix.LiveView.Rendered.t()
  def change_form(%{rest: %{"phx-change": event}} = assigns) do
    {form, control} =
      assigns.rest
      |> Map.delete(:"phx-change")
      |> Map.split_with(fn {key, _value} ->
        name = to_string(key)
        name == "phx-target" or String.starts_with?(name, "phx-value-")
      end)

    assigns = assign(assigns, id: id(event, form), event: event, form: form, control: control)

    # Enter in an input submits the form, and without phx-submit the browser would leave the page
    ~H"""
    <form id={@id} class="contents" phx-change={@event} phx-submit={@event} {@form}>
      {render_slot(@inner_block, @control)}
    </form>
    """
  end

  def change_form(assigns), do: ~H"{render_slot(@inner_block, @rest)}"

  # The event and its values say which control it is
  defp id(event, form) do
    Enum.map_join([event | Enum.sort(Map.values(form))], "-", fn value ->
      value |> to_string() |> String.replace(~r/[^\w-]+/, "-")
    end)
  end

  @doc "The name of the control: what answers to a change needs one."
  @spec control_name(String.t() | nil, map()) :: String.t() | nil
  def control_name(nil, %{"phx-change": _event}), do: "value"
  def control_name(name, _rest), do: name
end
