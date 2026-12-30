defmodule BlackboexWeb.Components.Shared.PermissionList do
  @moduledoc """
  A list of things to allow. Each one has a checkbox, and when it is on, a second option, such
  as "Ask a person first", and maybe `choices`: what exactly it allows. The events receive the
  `type` and the `id` of the item, and the one of a choice also its `value`.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.UI.Switch

  attr :items, :list,
    required: true,
    doc:
      "maps with `:type`, `:id`, `:name`, `:description`, `:icon`, `:color`, `:checked`, `:option` (`nil` hides it) and, when there are, `:choices` " <>
        "(`:value`, `:label`, `:checked`)"

  attr :event, :string, required: true
  attr :option_event, :string, required: true
  attr :choice_event, :string, default: nil
  attr :option_label, :string, required: true
  slot :empty, required: true, doc: "what to say when there is nothing to allow"

  @spec permission_list(map()) :: Phoenix.LiveView.Rendered.t()
  def permission_list(%{items: []} = assigns) do
    ~H"""
    <p class="rounded-lg border border-dashed p-6 text-center text-muted-caption">
      {render_slot(@empty)}
    </p>
    """
  end

  def permission_list(assigns) do
    ~H"""
    <ul class="divide-y overflow-hidden rounded-lg border">
      <li
        :for={item <- @items}
        data-role="permission"
        data-id={item.id}
        class={["transition-colors", item.checked && "bg-primary/5"]}
      >
        <button
          type="button"
          role="checkbox"
          aria-checked={to_string(item.checked)}
          phx-click={@event}
          phx-value-type={item.type}
          phx-value-id={item.id}
          class="flex w-full items-center gap-3 px-3 py-2.5 text-left hover:bg-muted/40 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
        >
          <.icon_badge icon={item.icon} color={item.color} />
          <span class="min-w-0 flex-1">
            <span class="block truncate text-sm font-medium">{item.name}</span>
            <span :if={item.description} class="block truncate text-muted-caption">
              {item.description}
            </span>
          </span>
          <span class={[
            "flex size-5 shrink-0 items-center justify-center rounded border",
            if(item.checked,
              do: "border-primary bg-primary text-primary-foreground",
              else: "border-muted-foreground/40"
            )
          ]}>
            <.icon :if={item.checked} name="hero-check-micro" class="size-3.5" />
          </span>
        </button>
        <div
          :if={item.checked and item[:choices] not in [nil, []]}
          class="flex flex-wrap gap-1.5 pb-2.5 pl-14 pr-3"
        >
          <button
            :for={choice <- item.choices}
            type="button"
            role="checkbox"
            aria-checked={to_string(choice.checked)}
            aria-label={"#{choice.label}: #{item.name}"}
            phx-click={@choice_event}
            phx-value-type={item.type}
            phx-value-id={item.id}
            value={choice.value}
            class={[
              "rounded-full border px-2.5 py-0.5 text-xs transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring",
              if(choice.checked,
                do: "border-primary bg-primary/20 text-foreground",
                else: "text-muted-foreground hover:border-primary/50"
              )
            ]}
          >
            {choice.label}
          </button>
        </div>
        <div
          :if={item.checked and item.option != nil}
          class="flex items-center justify-between gap-3 pb-2.5 pl-14 pr-3"
        >
          <span class={[
            "flex items-center gap-1.5 text-xs",
            if(item.option, do: "text-accent-sky", else: "text-muted-foreground")
          ]}>
            <.icon name="hero-hand-raised-mini" class="size-3.5" /> {@option_label}
          </span>
          <.switch
            checked={item.option}
            label={"#{@option_label}: #{item.name}"}
            phx-click={@option_event}
            phx-value-type={item.type}
            phx-value-id={item.id}
          />
        </div>
      </li>
    </ul>
    """
  end
end
