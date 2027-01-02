defmodule BlackboexWeb.Components.Shared.ValueField do
  @moduledoc """
  A field for a value whose type comes from data: a column of a table, or a field of a form.
  The types are the ones of `Blackboex.Tables.Column`, and `email`, `list` and `files` for the forms.
  A file needs an `upload`.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.FileChip
  import BlackboexWeb.Components.Shared.FileDrop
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
  attr :pills, :boolean, default: false, doc: "shows few options as buttons, not as a list"
  attr :upload, :any, default: nil, doc: "of a field of files, from `BlackboexWeb.FileUploads`"

  attr :on_remove, :string,
    default: nil,
    doc: "event with the `name` of the field and the id of the `file`, to take it out"

  slot :icon, doc: "before the label"

  @spec value_field(map()) :: Phoenix.LiveView.Rendered.t()
  def value_field(assigns) do
    ~H"""
    <div>
      <label
        for={if @upload, do: @upload.ref, else: @id}
        class="mb-1.5 flex items-center gap-1.5 text-sm font-medium"
      >
        {render_slot(@icon)}
        {@label}
        <span :if={@required} class="text-destructive" title="Required">*</span>
        <span :if={@type == "datetime"} class="ml-auto text-2xs text-muted-foreground">UTC</span>
      </label>
      <.option_pills
        :if={@pills and options(@type, @options) != nil}
        id={@id}
        name={@name}
        value={@value}
        label={@label}
        options={options(@type, @options)}
        required={@required}
      />
      <.value_input
        :if={!@upload and (!@pills or options(@type, @options) == nil)}
        id={@id}
        name={@name}
        type={@type}
        value={@value}
        options={@options}
        class={@error && "border-destructive"}
        aria-invalid={@error && "true"}
        aria-describedby={@error && "#{@id}-error"}
      />
      <div :for={file <- files(@upload, @value)} class="mb-2 flex items-center gap-1">
        <.file_chip file={file} class="flex-1" />
        <.button
          type="button"
          variant="ghost-muted"
          size="icon-sm"
          phx-click={@on_remove}
          phx-value-name={@upload.name}
          phx-value-file={file["file_id"]}
          title="Remove the file"
          aria-label="Remove the file"
        >
          <.icon name="hero-x-mark" class="size-4" />
        </.button>
      </div>
      <.file_drop
        :if={@upload && (@type == "files" || files(@upload, @value) == [])}
        upload={@upload}
        compact
        invalid={@error != nil}
      />
      <.hint :if={@help && !@error} class="mt-1.5">{@help}</.hint>
      <.hint :if={@error} id={"#{@id}-error"} tone="error" class="mt-1.5">
        {String.capitalize(String.first(@error)) <> String.slice(@error, 1..-1//1)}
      </.hint>
    </div>
    """
  end

  defp files(upload, value),
    do: if(upload, do: for(%{"file_id" => _id} = file <- List.wrap(value), do: file), else: [])

  attr :id, :string, required: true
  attr :name, :string, required: true
  attr :value, :any, required: true
  attr :label, :string, required: true
  attr :options, :list, required: true
  attr :required, :boolean, required: true

  # The hidden input sends an empty value when nothing is chosen
  defp option_pills(assigns) do
    ~H"""
    <div id={@id} class="flex flex-wrap gap-2" role="radiogroup" aria-label={@label}>
      <input type="hidden" name={@name} value="" />
      <label
        :for={{label, value} <- @options}
        class="flex cursor-pointer items-center gap-2 rounded-lg border border-input bg-background px-3 py-2 text-sm transition-colors hover:border-muted-foreground/50 has-checked:border-primary has-checked:bg-primary/10 has-focus-visible:ring-2 has-focus-visible:ring-ring"
      >
        <input
          type="radio"
          name={@name}
          value={value}
          checked={to_string(@value) == value}
          class="size-3.5 accent-primary"
        />
        <span class="text-foreground">{label}</span>
      </label>
      <label
        :if={!@required and @value not in [nil, ""]}
        class="flex cursor-pointer items-center rounded-lg px-2 text-xs text-muted-foreground hover:text-foreground has-focus-visible:ring-2 has-focus-visible:ring-ring"
      >
        <input type="radio" name={@name} value="" class="sr-only" /> Clear
      </label>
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

  def value_input(%{type: type} = assigns) when type in ~w(long_text list json) do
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

  @doc "The errors without the one of the field that just changed, from the event of its form."
  @spec errors_after_change(map(), map()) :: map()
  def errors_after_change(errors, params), do: Map.drop(errors, List.wrap(params["_target"]))

  @doc """
  The values that a form sent, for columns or fields with a `name` and a `type`. One that is not
  valid is `{:error, text}`: who checks the others says all that is wrong together.
  """
  @spec from_inputs([%{name: String.t(), type: String.t()}], map()) :: map()
  def from_inputs(fields, values) do
    Map.new(fields, fn %{name: name, type: type} ->
      with {:ok, value} <- from_input(type, values[name]),
           do: {name, value},
           else: (error -> {name, error})
    end)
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

  # Up to 5 options fit in one look
  defp options("boolean", _options), do: [{"Yes", "true"}, {"No", "false"}]
  defp options("choice", options) when length(options) <= 5, do: Enum.map(options, &{&1, &1})
  defp options(_type, _options), do: nil

  defp input_type("email"), do: "email"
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
