defmodule BlackboexWeb.Components.Shared.ValueField do
  @moduledoc """
  A field for a value whose type comes from data: a column of a table, or a field of a form.
  The types are the ones of `Blackboex.Tables.Column`.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.UI.InlineInput
  import BlackboexWeb.Components.UI.InlineSelect
  import BlackboexWeb.Components.UI.InlineTextarea

  attr :id, :string, required: true
  attr :name, :string, required: true
  attr :type, :string, required: true
  attr :label, :string, required: true
  attr :value, :any, default: nil
  attr :options, :list, default: [], doc: "of a choice"
  attr :required, :boolean, default: false
  attr :help, :string, default: nil
  attr :error, :string, default: nil
  slot :icon, doc: "before the label"

  @spec value_field(map()) :: Phoenix.LiveView.Rendered.t()
  def value_field(assigns) do
    ~H"""
    <div>
      <label for={@id} class="mb-1.5 flex items-center gap-1.5 text-sm font-medium">
        {render_slot(@icon)}
        {@label}
        <span :if={@required} class="text-destructive" title="Required">*</span>
        <span :if={@type == "datetime"} class="ml-auto text-2xs text-muted-foreground">UTC</span>
      </label>
      <.value_input
        id={@id}
        name={@name}
        type={@type}
        value={@value}
        options={@options}
        class={@error && "border-destructive"}
        aria-invalid={@error && "true"}
        aria-describedby={@error && "#{@id}-error"}
      />
      <.hint :if={@help && !@error} class="mt-1.5">{@help}</.hint>
      <.hint :if={@error} id={"#{@id}-error"} tone="error" class="mt-1.5">
        {String.capitalize(String.first(@error)) <> String.slice(@error, 1..-1//1)}
      </.hint>
    </div>
    """
  end

  attr :id, :string, default: nil
  attr :name, :string, required: true
  attr :type, :string, required: true
  attr :value, :any, default: nil
  attr :options, :list, default: []
  attr :class, :any, default: nil
  attr :rest, :global

  @doc "Only the input, for a label of its own."
  @spec value_input(map()) :: Phoenix.LiveView.Rendered.t()
  def value_input(%{type: "choice"} = assigns) do
    ~H"""
    <.inline_select
      id={@id}
      name={@name}
      value={@value}
      options={[{"—", ""} | Enum.map(@options, &{&1, &1})]}
      class={@class}
      {@rest}
    />
    """
  end

  def value_input(%{type: "boolean"} = assigns) do
    ~H"""
    <.inline_select
      id={@id}
      name={@name}
      value={@value}
      options={[{"—", ""}, {"Yes", "true"}, {"No", "false"}]}
      class={@class}
      {@rest}
    />
    """
  end

  def value_input(%{type: type} = assigns) when type in ~w(long_text json) do
    ~H"""
    <.inline_textarea
      id={@id}
      name={@name}
      value={text(@value)}
      rows="4"
      spellcheck={if @type == "json", do: "false"}
      class={classes([@type == "json" && "font-mono text-xs", @class])}
      {@rest}
    />
    """
  end

  def value_input(assigns) do
    assigns = assign(assigns, input: input_type(assigns.type), text: text(assigns))

    ~H"""
    <.inline_input
      id={@id}
      type={@input}
      name={@name}
      value={@text}
      step={if @type == "number", do: "any"}
      autocomplete="off"
      class={@class}
      {@rest}
    />
    """
  end

  @doc """
  The value that a field sent, for `Blackboex.Tables`. Only JSON is read here: the columns turn
  the other texts into numbers and dates.
  """
  @spec from_input(String.t(), term()) :: {:ok, term()} | {:error, String.t()}
  def from_input("json", value) when is_binary(value) do
    case String.trim(value) == "" || Jason.decode(value) do
      true -> {:ok, nil}
      {:ok, value} -> {:ok, value}
      {:error, _reason} -> {:error, "is not valid JSON"}
    end
  end

  # The browser sends a time without seconds and without a zone
  def from_input("datetime", <<_date_and_time::binary-size(16)>> = value),
    do: {:ok, value <> ":00Z"}

  def from_input("datetime", <<_date_and_time::binary-size(19)>> = value), do: {:ok, value <> "Z"}
  def from_input(_type, value), do: {:ok, value}

  defp input_type("number"), do: "number"
  defp input_type("date"), do: "date"
  defp input_type("datetime"), do: "datetime-local"
  defp input_type(_text), do: "text"

  # "2026-12-31T18:00:00Z" is "2026-12-31T18:00:00" in the browser
  defp text(%{type: "datetime", value: value}) when is_binary(value),
    do: String.trim_trailing(value, "Z")

  defp text(%{type: _type, value: value}), do: text(value)
  defp text(value) when is_binary(value) or is_nil(value), do: value
  defp text(value), do: Jason.encode!(value, pretty: true)
end
