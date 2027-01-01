defmodule BlackboexWeb.Components.Shared.FileDrop do
  @moduledoc """
  Where a person drops files or chooses them, and the ones that they chose. Goes inside a form with
  `phx-change`. The upload comes from `BlackboexWeb.FileUploads.allow/4` or `allow_upload/3`.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.FileChip
  import BlackboexWeb.Components.Shared.Hint

  alias Blackboex.Files

  attr :upload, :any, required: true
  attr :hint, :string, default: nil, doc: "what fits here. Without it, the size of a file"
  attr :compact, :boolean, default: false
  attr :invalid, :boolean, default: false

  @doc "Events: `cancel_file` with `upload` and `ref`."
  @spec file_drop(map()) :: Phoenix.LiveView.Rendered.t()
  def file_drop(assigns) do
    ~H"""
    <div class="space-y-2" data-role="file-drop">
      <%!-- The browser sends the files from this input, so it only hides when nothing else fits --%>
      <label
        hidden={length(@upload.entries) >= @upload.max_entries}
        phx-drop-target={@upload.ref}
        class={[
          "flex cursor-pointer items-center rounded-lg [&[hidden]]:hidden border border-dashed bg-background transition-colors hover:border-primary hover:bg-primary/5 has-focus-visible:ring-2 has-focus-visible:ring-ring phx-drop-target-active:border-primary phx-drop-target-active:bg-primary/10",
          if(@compact,
            do: "gap-3 px-3 py-2.5 text-left",
            else: "flex-col justify-center gap-1 px-4 py-7 text-center"
          ),
          @invalid && "border-destructive"
        ]}
      >
        <.icon
          name="hero-arrow-up-tray"
          class={"shrink-0 text-primary #{if @compact, do: "size-5", else: "mb-1 size-7"}"}
        />
        <span class="min-w-0">
          <span class="block text-sm font-medium">
            Drop {if @upload.max_entries == 1, do: "the file", else: "files"} here, or
            <span class="text-primary underline-offset-2 hover:underline">choose</span>
          </span>
          <span class="block text-xs text-muted-foreground">{@hint || limits(@upload)}</span>
        </span>
        <.live_file_input upload={@upload} class="sr-only" />
      </label>
      <.chosen_files upload={@upload} />
    </div>
    """
  end

  attr :upload, :any, required: true
  attr :class, :any, default: nil

  @doc "Only the files that the person chose, with what is wrong about each one."
  @spec chosen_files(map()) :: Phoenix.LiveView.Rendered.t()
  def chosen_files(assigns) do
    # LiveView keeps a file that the person took out until its process ends
    assigns = assign(assigns, :chosen, Enum.reject(assigns.upload.entries, & &1.cancelled?))

    ~H"""
    <ul :if={@chosen != []} class={classes(["space-y-2", @class])}>
      <li
        :for={entry <- @chosen}
        class={[
          "rounded-lg border bg-card p-1.5",
          upload_errors(@upload, entry) != [] && "border-destructive"
        ]}
        data-role="chosen-file"
      >
        <div class="flex items-center gap-2.5 text-sm">
          <span
            :if={String.starts_with?(entry.client_type || "", "image/") and entry.valid?}
            class="size-9 shrink-0 overflow-hidden rounded-md bg-muted"
          >
            <.live_img_preview entry={entry} class="size-full object-cover" />
          </span>
          <.file_picture
            :if={!String.starts_with?(entry.client_type || "", "image/") or !entry.valid?}
            type={entry.client_type}
          />
          <span class="min-w-0 flex-1">
            <span class="block truncate font-medium" data-role="file-name">{entry.client_name}</span>
            <span class="block text-2xs text-muted-foreground tabular-nums">
              {Files.size_text(entry.client_size)}
            </span>
          </span>
          <.button
            type="button"
            variant="ghost-muted"
            size="icon-sm"
            phx-click="cancel_file"
            phx-value-upload={@upload.name}
            phx-value-ref={entry.ref}
            title="Remove the file"
            aria-label={"Remove #{entry.client_name}"}
          >
            <.icon name="hero-x-mark" class="size-4" />
          </.button>
        </div>
        <progress
          :if={entry.progress in 1..99}
          value={entry.progress}
          max="100"
          class="mt-1.5 h-1 w-full accent-primary"
          aria-label={"Sending #{entry.client_name}"}
        />
        <.hint :for={error <- upload_errors(@upload, entry)} tone="error" class="mt-1 px-1">
          {error_text(error, @upload)}
        </.hint>
      </li>
    </ul>
    <.hint :for={error <- upload_errors(@upload)} tone="error">{error_text(error, @upload)}</.hint>
    <%!-- LiveView drops a file with nothing inside before it tells the server --%>
    <.hint
      id={"#{@upload.ref}-empty"}
      tone="error"
      class="[&[hidden]]:hidden"
      phx-hook="EmptyFiles"
      phx-update="ignore"
      data-upload={@upload.ref}
      hidden
    >
      There is nothing inside <b data-names></b>.
    </.hint>
    """
  end

  @doc "What is wrong with a file, for people."
  @spec error_text(term(), Phoenix.LiveView.UploadConfig.t()) :: String.t()
  def error_text(:too_large, upload),
    do: "It is larger than #{Files.size_text(upload.max_file_size)}."

  def error_text(:not_accepted, %{accept: accept}) when is_binary(accept),
    do: "It has to be one of: #{accept |> String.replace(",", ", ")}."

  def error_text(:too_many_files, %{max_entries: 1}), do: "Choose only one file."
  def error_text(:too_many_files, upload), do: "Choose at most #{upload.max_entries} files."

  def error_text({:writer_failure, :no_space}, _upload),
    do: "It does not fit: the files of this project already take all its space."

  def error_text(_other, _upload), do: "It did not arrive. Try again."

  defp limits(%{max_entries: 1} = upload), do: "Up to #{Files.size_text(upload.max_file_size)}"

  defp limits(upload),
    do: "Up to #{upload.max_entries} files of #{Files.size_text(upload.max_file_size)}"
end
