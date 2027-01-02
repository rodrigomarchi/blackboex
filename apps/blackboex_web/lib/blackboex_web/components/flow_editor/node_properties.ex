defmodule BlackboexWeb.Components.FlowEditor.NodeProperties do
  @moduledoc """
  Function components for rendering node-specific property forms
  in the flow editor's properties drawer.

  Each node type (start, elixir_code, condition, etc.) has its own
  `node_properties/1` clause that renders the appropriate form fields.
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.FlowEditor.HttpBody
  import BlackboexWeb.Components.FlowEditor.KnowledgeProperties
  import BlackboexWeb.Components.FlowEditor.TableProperties
  import BlackboexWeb.Components.FlowEditor.StartHint
  import BlackboexWeb.Components.Shared.ChoiceTiles
  import BlackboexWeb.Components.Shared.CopyLink, only: [copy_button: 1]
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.InlineCode
  import BlackboexWeb.Components.Shared.LlmNotConfiguredBanner
  import BlackboexWeb.Components.Shared.PermissionList
  import BlackboexWeb.Components.Shared.UnderlineTabs
  import BlackboexWeb.Components.Tables.TableFormat, only: [column_label: 1]
  import BlackboexWeb.Components.UI.FieldLabel
  import BlackboexWeb.Components.UI.InlineInput
  import BlackboexWeb.Components.UI.InlineSelect
  import BlackboexWeb.Components.UI.InlineTextarea
  import BlackboexWeb.FlowLive.Components.SchemaBuilder
  import BlackboexWeb.FlowLive.Components.SchemaBuilder.FieldComponents, only: [type_label: 1]
  import BlackboexWeb.Components.Shared.CodeEditorField

  alias Blackboex.FlowExecutions

  # ── Node-specific property forms ─────────────────────────────────────────

  attr :type, :string, required: true
  attr :data, :map, required: true
  attr :node_id, :string, required: true
  attr :tab, :string, default: "settings"
  attr :state_variables, :list, default: []
  attr :org_flows, :list, default: []
  attr :sub_flow_schema, :list, default: []

  attr :tools, :list,
    default: [],
    doc: "APIs, flows, tables and documents that an AI node can use"

  attr :tables, :list, default: [], doc: "tables of the project"
  attr :tables_path, :string, default: nil
  attr :collections, :list, default: [], doc: "collections of documents of the project"
  attr :knowledge_path, :string, default: nil
  attr :integrations_url, :string, default: nil, doc: "set when the project has no AI integration"

  @spec node_properties(map()) :: Phoenix.LiveView.Rendered.t()
  def node_properties(%{type: "start"} = assigns) do
    ~H"""
    <div class="space-y-4">
      <.properties_tabs
        tabs={[
          {"Settings", "settings"},
          {"Input", "payload_schema"},
          {"Variables", "state_schema"}
        ]}
        active={@tab}
      />

      <div :if={@tab == "settings"} class="space-y-4">
        <.prop_field
          label="Name"
          field="name"
          value={@data["name"] || "Start"}
          placeholder="Start"
          icon="hero-tag"
          icon_color="text-accent-violet"
        />
        <.prop_field
          label="Description"
          field="description"
          value={@data["description"] || ""}
          placeholder="Describe what triggers this flow"
          type="textarea"
          icon="hero-chat-bubble-bottom-center-text"
          icon_color="text-accent-sky"
        />
        <.prop_select
          label="Who starts the flow"
          field="execution_mode"
          value={@data["execution_mode"] || "sync"}
          options={[{"Waits for the result", "sync"}, {"Gets an answer at once", "async"}]}
          icon="hero-bolt"
          icon_color="text-accent-amber"
        />
      </div>

      <div :if={@tab == "payload_schema"}>
        <.schema_builder
          schema_id="payload_schema"
          fields={@data["payload_schema"] || []}
          label="What the flow receives"
        />
      </div>

      <div :if={@tab == "state_schema"}>
        <.schema_builder
          schema_id="state_schema"
          fields={@data["state_schema"] || []}
          rules={false}
          show_initial_value={true}
          label="Variables of the flow"
        />
      </div>
    </div>
    """
  end

  def node_properties(%{type: "elixir_code"} = assigns) do
    ~H"""
    <div class="space-y-4">
      <.node_common_fields
        data={@data}
        name_default="Elixir Code"
        name_placeholder="Elixir Code"
        description_placeholder="What does this step do?"
      />
      <div>
        <.field_label icon="hero-code-bracket" icon_color="text-accent-purple">Code</.field_label>
        <p class="text-muted-caption mb-1.5">
          <.inline_code>input</.inline_code>
          is what the step before gave, and
          <.inline_code>state</.inline_code>
          has the variables. The last line goes to the next step.
        </p>
        <.code_editor_field
          id={"code-editor-#{@node_id}-code"}
          value={@data["code"] || ""}
          language="elixir"
          readonly={false}
          event="update_node_data"
          field="code"
          class="w-full rounded-lg"
          height="240px"
          max_height=""
        />
      </div>
      <.prop_duration
        label="Time Limit"
        field="timeout_ms"
        value={@data["timeout_ms"] || 5000}
        icon="hero-clock"
        icon_color="text-accent-orange"
      />
      <.skip_condition_fields node_id={@node_id} skip_condition={@data["skip_condition"] || ""} />
      <div class="border-t pt-4 mt-4">
        <.field_label icon="hero-arrow-uturn-left" icon_color="text-accent-rose">
          If a Later Step Fails
        </.field_label>
        <p class="text-muted-caption mb-1.5">
          Code that undoes this step. What it returned is in <.inline_code>result</.inline_code>.
        </p>
        <.code_editor_field
          id={"code-editor-#{@node_id}-undo_code"}
          value={@data["undo_code"] || ""}
          language="elixir"
          readonly={false}
          event="update_node_data"
          field="undo_code"
          class="w-full rounded-lg"
          height="100px"
          max_height=""
        />
      </div>
    </div>
    """
  end

  def node_properties(%{type: "condition"} = assigns) do
    ~H"""
    <div class="space-y-4">
      <.node_common_fields
        data={@data}
        name_default="Condition"
        name_placeholder="Condition"
        description_placeholder="Describe the branching logic"
      />
      <div>
        <.field_label icon="hero-code-bracket" icon_color="text-accent-blue">
          Which Branch
        </.field_label>
        <p class="text-muted-caption mb-1.5">
          Gives the number of the branch to follow. The first one is <.inline_code>0</.inline_code>.
        </p>
        <.code_editor_field
          id={"code-editor-#{@node_id}-expression"}
          value={@data["expression"] || ""}
          language="elixir"
          readonly={false}
          event="update_node_data"
          field="expression"
          class="w-full rounded-lg"
          height="120px"
          max_height=""
        />
      </div>
      <div>
        <.field_label icon="hero-tag" icon_color="text-accent-teal">
          Names of the Branches
        </.field_label>
        <p class="text-muted-caption mb-2">
          One in each line, from the first branch
        </p>
        <.inline_textarea
          name="branch_labels"
          value={format_branch_labels(@data["branch_labels"])}
          rows="4"
          placeholder={"Large\nSmall"}
          class="text-xs leading-relaxed"
          data-testid="flow-prop-branch_labels"
          phx-blur="update_node_data"
          phx-value-field="branch_labels"
        />
      </div>
    </div>
    """
  end

  def node_properties(%{type: "end"} = assigns) do
    ~H"""
    <div class="space-y-4">
      <.properties_tabs
        tabs={[{"Settings", "settings"}, {"Answer", "response_schema"}]}
        active={@tab}
      />

      <div :if={@tab == "settings"} class="space-y-4">
        <.node_common_fields
          data={@data}
          name_default="End"
          name_placeholder="End"
          description_placeholder="Describe how the flow ends"
        />
      </div>

      <div :if={@tab == "response_schema"} class="space-y-4">
        <.schema_builder
          schema_id="response_schema"
          rules={false}
          fields={@data["response_schema"] || []}
          label="What the flow returns"
        />
        <.response_mapping
          mapping={@data["response_mapping"] || []}
          response_schema={@data["response_schema"] || []}
          state_variables={@state_variables}
        />
      </div>
    </div>
    """
  end

  def node_properties(%{type: "http_request"} = assigns) do
    ~H"""
    <div class="space-y-4">
      <.properties_tabs
        tabs={[{"Settings", "settings"}, {"Authentication", "auth"}, {"Advanced", "advanced"}]}
        active={@tab}
      />

      <div :if={@tab == "settings"} class="space-y-4">
        <.prop_field
          label="Name"
          field="name"
          value={@data["name"] || "HTTP Request"}
          icon="hero-tag"
          icon_color="text-accent-violet"
        />
        <.prop_select
          label="Method"
          field="method"
          value={@data["method"] || "GET"}
          options={[
            {"GET", "GET"},
            {"POST", "POST"},
            {"PUT", "PUT"},
            {"PATCH", "PATCH"},
            {"DELETE", "DELETE"}
          ]}
          icon="hero-command-line"
          icon_color="text-accent-amber"
        />
        <.prop_field
          label="URL"
          field="url"
          value={@data["url"] || ""}
          placeholder="https://api.example.com/orders/{{input.id}}"
          icon="hero-link"
          icon_color="text-accent-blue"
        />
        <.hint>
          <.inline_code>{"{{input.name}}"}</.inline_code>
          is a value of the step before,
          <.inline_code>{"{{state.name}}"}</.inline_code>
          a variable and
          <.inline_code>{"{{env.NAME}}"}</.inline_code>
          an env var of the project.
        </.hint>
        <.start_hint />
        <.http_headers headers={@data["headers"] || %{}} node_id={@node_id} />
        <.http_body :if={@data["method"] not in [nil, "GET"]} data={@data} node_id={@node_id} />
      </div>

      <div :if={@tab == "auth"} class="space-y-4">
        <.prop_select
          label="Authentication"
          field="auth_type"
          value={@data["auth_type"] || "none"}
          options={[
            {"None", "none"},
            {"Bearer Token", "bearer"},
            {"Basic Auth", "basic"},
            {"API Key", "api_key"}
          ]}
          icon="hero-lock-closed"
          icon_color="text-accent-rose"
        />
        <.prop_field
          :if={@data["auth_type"] == "bearer"}
          label="Token"
          field="auth_token"
          value={get_in(@data, ["auth_config", "token"]) || ""}
          placeholder="{{env.MY_TOKEN}}"
          icon="hero-key"
          icon_color="text-accent-amber"
        />
        <.prop_field
          :if={@data["auth_type"] == "basic"}
          label="Username"
          field="auth_username"
          value={get_in(@data, ["auth_config", "username"]) || ""}
          icon="hero-user"
          icon_color="text-accent-sky"
        />
        <.prop_field
          :if={@data["auth_type"] == "basic"}
          label="Password"
          field="auth_password"
          value={get_in(@data, ["auth_config", "password"]) || ""}
          placeholder="{{env.MY_PASSWORD}}"
          icon="hero-lock-closed"
          icon_color="text-accent-rose"
        />
        <.prop_field
          :if={@data["auth_type"] == "api_key"}
          label="Key Name"
          field="auth_key_name"
          value={get_in(@data, ["auth_config", "key_name"]) || ""}
          placeholder="X-API-Key"
          icon="hero-key"
          icon_color="text-accent-amber"
        />
        <.prop_field
          :if={@data["auth_type"] == "api_key"}
          label="Key Value"
          field="auth_key_value"
          value={get_in(@data, ["auth_config", "key_value"]) || ""}
          placeholder="{{env.MY_KEY}}"
          icon="hero-lock-closed"
          icon_color="text-accent-rose"
        />
        <.hint :if={@data["auth_type"] not in [nil, "none"]}>
          Keep the secret in an env var, in Settings of the project. Here it is only <.inline_code>{"{{env.NAME}}"}</.inline_code>, and the history never shows its value.
        </.hint>
      </div>

      <div :if={@tab == "advanced"} class="space-y-4">
        <.prop_duration
          label="Time Limit"
          field="timeout_ms"
          value={@data["timeout_ms"] || 10000}
          icon="hero-clock"
          icon_color="text-accent-orange"
        />
        <.prop_field
          label="Tries Again, at Most"
          field="max_retries"
          value={@data["max_retries"] || "3"}
          type="number"
          icon="hero-arrow-path"
          icon_color="text-accent-cyan"
        />
        <.prop_field
          label="Status of a Success"
          field="expected_status"
          value={format_status_codes(@data["expected_status"])}
          placeholder="Any 2xx"
          icon="hero-check-badge"
          icon_color="text-accent-emerald"
        />
        <.skip_condition_fields node_id={@node_id} skip_condition={@data["skip_condition"] || ""} />
        <div class="border-t pt-4 mt-4">
          <.field_label icon="hero-arrow-uturn-left" icon_color="text-accent-rose">
            If a Later Step Fails
          </.field_label>
          <p class="text-muted-caption mb-1.5">
            A call that undoes this one
          </p>
          <.prop_select
            label="Method"
            field="undo_method"
            value={get_in(@data, ["undo_config", "method"]) || ""}
            options={[
              {"Nothing to undo", ""},
              {"DELETE", "DELETE"},
              {"POST", "POST"},
              {"PUT", "PUT"},
              {"PATCH", "PATCH"}
            ]}
            icon="hero-arrows-right-left"
            icon_color="text-accent-rose"
          />
          <div :if={get_in(@data, ["undo_config", "method"]) not in [nil, ""]} class="mt-2 space-y-2">
            <.prop_field
              label="Undo URL"
              field="undo_url"
              value={get_in(@data, ["undo_config", "url"]) || ""}
              placeholder="https://api.example.com/orders/{{result.body.id}}"
              icon="hero-link"
              icon_color="text-accent-rose"
            />
            <.hint>
              <.inline_code>{"{{result.body.id}}"}</.inline_code>
              is a value of the answer of this step. The headers and the authentication are the same.
            </.hint>
          </div>
        </div>
      </div>
    </div>
    """
  end

  def node_properties(%{type: "delay"} = assigns) do
    ~H"""
    <div class="space-y-4">
      <.prop_field
        label="Name"
        field="name"
        value={@data["name"] || "Delay"}
        icon="hero-tag"
        icon_color="text-accent-violet"
      />
      <.prop_duration
        label="How Long"
        field="duration_ms"
        value={@data["duration_ms"] || 1000}
        icon="hero-clock"
        icon_color="text-accent-amber"
      />
      <.prop_field
        label="Description"
        field="description"
        value={@data["description"] || ""}
        placeholder="Why is this delay needed?"
        type="textarea"
        icon="hero-chat-bubble-bottom-center-text"
        icon_color="text-accent-sky"
      />
      <.skip_condition_fields node_id={@node_id} skip_condition={@data["skip_condition"] || ""} />
    </div>
    """
  end

  def node_properties(%{type: "sub_flow"} = assigns) do
    ~H"""
    <div class="space-y-4">
      <.prop_field
        label="Name"
        field="name"
        value={@data["name"] || "Sub-Flow"}
        icon="hero-tag"
        icon_color="text-accent-violet"
      />

      <div>
        <.field_label icon="hero-squares-2x2" icon_color="text-accent-purple">Flow</.field_label>
        <form id="flow-prop-form-flow_id" phx-change="select_sub_flow">
          <.inline_select
            name="flow_id"
            value={@data["flow_id"]}
            options={[{"Select a flow...", ""} | Enum.map(@org_flows, &{&1.name, &1.id})]}
            data-testid="flow-prop-flow_id"
          />
        </form>
      </div>

      <%= if @data["flow_id"] && @data["flow_id"] != "" do %>
        <div>
          <.field_label icon="hero-arrows-right-left" icon_color="text-accent-teal" class="mb-2">
            What It Receives
          </.field_label>
          <p class="text-muted-caption mb-3">
            The value of each field, in Elixir
          </p>

          <%= if (@sub_flow_schema) == [] do %>
            <p class="text-muted-caption italic">
              This flow does not say what it receives. Describe it in the Input of its Start step.
            </p>
          <% end %>

          <div class="space-y-3">
            <div
              :for={field <- @sub_flow_schema}
              class="space-y-1"
            >
              <div class="flex items-center gap-1.5">
                <span class="text-xs font-medium text-foreground">{field["name"]}</span>
                <span
                  :if={field["required"]}
                  class="text-xs text-destructive"
                  title="It needs a value"
                >
                  *
                </span>
                <span class="text-muted-caption">{type_label(field["type"])}</span>
              </div>
              <.code_editor_field
                id={"code-editor-#{@node_id}-mapping-#{field["name"]}"}
                value={get_in(@data, ["input_mapping", field["name"]]) || ""}
                language="elixir"
                readonly={false}
                event="update_input_mapping"
                field={field["name"]}
                class="w-full rounded-lg"
                height="36px"
                max_height=""
              />
            </div>
          </div>
        </div>
      <% end %>

      <.prop_duration
        label="Time Limit"
        field="timeout_ms"
        value={@data["timeout_ms"] || 600_000}
        icon="hero-clock"
        icon_color="text-accent-orange"
      />
      <.skip_condition_fields node_id={@node_id} skip_condition={@data["skip_condition"] || ""} />
    </div>
    """
  end

  def node_properties(%{type: "for_each"} = assigns) do
    ~H"""
    <div class="space-y-4">
      <.properties_tabs tabs={[{"Settings", "settings"}, {"Code", "code"}]} active={@tab} />

      <div :if={@tab == "settings"} class="space-y-4">
        <.prop_field
          label="Name"
          field="name"
          value={@data["name"] || "For Each"}
          icon="hero-tag"
          icon_color="text-accent-violet"
        />
        <div>
          <.field_label icon="hero-funnel" icon_color="text-accent-teal">
            List
          </.field_label>
          <p class="text-muted-caption mb-1.5">
            What to go through, in Elixir, such as
            <.inline_code>input["items"]</.inline_code>
          </p>
          <.code_editor_field
            id={"code-editor-#{@node_id}-source_expression"}
            value={@data["source_expression"] || ""}
            language="elixir"
            readonly={false}
            event="update_node_data"
            field="source_expression"
            class="w-full rounded-lg"
            height="60px"
            max_height=""
          />
        </div>
        <.prop_field
          label="Name of Each Item"
          field="item_variable"
          value={@data["item_variable"] || "item"}
          placeholder="item"
          icon="hero-variable"
          icon_color="text-accent-purple"
        />
        <.prop_field
          label="Variable for the Results"
          field="accumulator"
          value={@data["accumulator"] || "results"}
          placeholder="results"
          icon="hero-archive-box"
          icon_color="text-accent-amber"
        />
        <.prop_field
          label="At the Same Time"
          field="batch_size"
          value={@data["batch_size"] || "10"}
          placeholder="10"
          type="number"
          icon="hero-squares-2x2"
          icon_color="text-accent-purple"
        />
        <.prop_duration
          label="Time Limit of Each Item"
          field="timeout_ms"
          value={@data["timeout_ms"] || 5000}
          icon="hero-clock"
          icon_color="text-accent-orange"
        />
        <.skip_condition_fields node_id={@node_id} skip_condition={@data["skip_condition"] || ""} />
      </div>

      <div :if={@tab == "code"}>
        <.field_label icon="hero-code-bracket" icon_color="text-accent-purple">
          Code for Each Item
        </.field_label>
        <p class="text-muted-caption mb-1.5">
          It has <.inline_code>{@data["item_variable"] || "item"}</.inline_code>, <.inline_code>index</.inline_code>, from 0, and
          <.inline_code>state</.inline_code>
        </p>
        <.code_editor_field
          id={"code-editor-#{@node_id}-body_code"}
          value={@data["body_code"] || ""}
          language="elixir"
          readonly={false}
          event="update_node_data"
          field="body_code"
          class="w-full rounded-lg"
          height="200px"
          max_height=""
        />
      </div>
    </div>
    """
  end

  def node_properties(%{type: "webhook_wait"} = assigns) do
    event = assigns.data["event_type"]
    event = if event in [nil, ""], do: "payment", else: event
    address = "{{state.resume_url}}/#{FlowExecutions.resume_segment(event)}"
    assigns = assign(assigns, :address, address)

    ~H"""
    <div class="space-y-4">
      <.prop_field
        label="Name"
        field="name"
        value={@data["name"] || "Webhook Wait"}
        icon="hero-tag"
        icon_color="text-accent-violet"
      />
      <.prop_field
        label="Event"
        field="event_type"
        value={@data["event_type"] || ""}
        placeholder="e.g. approval, payment.confirmed"
        icon="hero-bell-alert"
        icon_color="text-accent-rose"
      />
      <.prop_duration
        label="Time Limit"
        field="timeout_ms"
        value={@data["timeout_ms"] || 3_600_000}
        icon="hero-clock"
        icon_color="text-accent-orange"
      />
      <div>
        <.field_label icon="hero-link" icon_color="text-accent-blue">
          Where the event goes
        </.field_label>
        <div class="flex items-center gap-2 rounded-lg border bg-muted/50 px-3 py-2">
          <code class="min-w-0 flex-1 break-all text-xs" data-role="resume-url">{@address}</code>
          <.copy_button url={@address} label="Copy the address" />
        </div>
        <p class="mt-1.5 text-muted-caption">
          Each run has its own. Send it to the other system in a step before this one. Who sends JSON to
          it continues the flow, and the next step receives that JSON.
        </p>
      </div>
      <.skip_condition_fields node_id={@node_id} skip_condition={@data["skip_condition"] || ""} />
    </div>
    """
  end

  def node_properties(%{type: "ai"} = assigns) do
    ~H"""
    <div class="space-y-4">
      <.llm_not_configured_banner :if={@integrations_url} project_url={@integrations_url} />
      <.properties_tabs
        tabs={[
          {"Task", "settings"},
          {tools_label(@data["tools"]), "tools"},
          {"Answer", "answer"},
          {"Advanced", "advanced"}
        ]}
        active={@tab}
      />

      <div :if={@tab == "settings"} class="space-y-4">
        <.prop_field
          label="Name"
          field="name"
          value={@data["name"] || "AI"}
          icon="hero-tag"
          icon_color="text-accent-violet"
        />
        <.prop_field
          label="Instructions"
          field="instructions"
          value={@data["instructions"] || ""}
          placeholder="Read the message of the customer and write a short, kind reply."
          type="textarea"
          rows="10"
          icon="hero-sparkles"
          icon_color="text-accent-purple"
        />
        <.hint icon="hero-arrow-down-on-square-mini">
          The model also receives the output of the previous step. To point at one value, write
          <.inline_code>{"{{input.name}}"}</.inline_code>
          or <.inline_code>{"{{state.name}}"}</.inline_code>.
        </.hint>
        <.start_hint />
      </div>

      <div :if={@tab == "tools"} class="space-y-3">
        <p class="text-muted-caption">
          What the model can use to do the task. It decides when, and with which values.
        </p>
        <.permission_list
          items={tool_items(@tools, @data["tools"])}
          event="toggle_tool"
          option_event="toggle_tool_approval"
          choice_event="toggle_tool_action"
          option_label="Ask a person first"
        >
          <:empty>
            This project has no table, no documents, no other flow and no compiled API yet.
          </:empty>
        </.permission_list>
      </div>

      <div :if={@tab == "answer"} class="space-y-4">
        <.choice_tiles
          options={[
            {"text", "Text", "hero-bars-3-bottom-left"},
            {"fields", "Fields", "hero-table-cells"}
          ]}
          selected={@data["answer_format"] || "text"}
          event="update_node_data"
          field="answer_format"
          label="Format of the answer"
          cols="2"
        />
        <p :if={@data["answer_format"] != "fields"} class="text-muted-caption">
          The next step receives the text that the model writes.
        </p>
        <div :if={@data["answer_format"] == "fields"} class="space-y-3">
          <p class="text-muted-caption">
            The next step receives an object with these fields. To choose between options, use a
            string with a list of values.
          </p>
          <.schema_builder
            schema_id="answer_fields"
            fields={@data["answer_fields"] || []}
            label="Answer Fields"
          />
        </div>
      </div>

      <div :if={@tab == "advanced"} class="space-y-4">
        <.prop_field
          label="Variable for the Result"
          field="state_key"
          value={@data["state_key"] || "ai"}
          placeholder="ai"
          icon="hero-key"
          icon_color="text-accent-emerald"
        />
        <.prop_field
          label="Maximum Turns"
          field="max_turns"
          value={@data["max_turns"] || "10"}
          type="number"
          icon="hero-arrow-path"
          icon_color="text-accent-cyan"
        />
        <.hint>Each turn is one call to the model. The flow fails when it needs more.</.hint>
        <.skip_condition_fields node_id={@node_id} skip_condition={@data["skip_condition"] || ""} />
      </div>
    </div>
    """
  end

  def node_properties(%{type: "table"} = assigns) do
    ~H"""
    <div class="space-y-4">
      <.properties_tabs tabs={[{"Rows", "settings"}, {"Advanced", "advanced"}]} active={@tab} />

      <div :if={@tab == "settings"} class="space-y-5">
        <.prop_field
          label="Name"
          field="name"
          value={@data["name"] || "Table"}
          icon="hero-tag"
          icon_color="text-accent-violet"
        />
        <.table_properties
          data={@data}
          node_id={@node_id}
          tables={@tables}
          tables_path={@tables_path}
        />
      </div>

      <div :if={@tab == "advanced"} class="space-y-4">
        <.prop_field
          label="Variable for the Result"
          field="state_key"
          value={@data["state_key"] || "table"}
          placeholder="table"
          icon="hero-key"
          icon_color="text-accent-emerald"
        />
        <div :if={@data["operation"] in [nil, "find"]} class="space-y-4">
          <.prop_select
            label="Order by"
            field="sort"
            value={@data["sort"] || ""}
            options={[{"The newest first", ""} | sort_options(@tables, @data["table_id"])]}
            icon="hero-bars-arrow-down"
            icon_color="text-accent-sky"
          />
          <.prop_select
            :if={@data["sort"] not in [nil, ""]}
            label="Direction"
            field="sort_direction"
            value={@data["sort_direction"] || "asc"}
            options={[{"From the smallest", "asc"}, {"From the largest", "desc"}]}
            icon="hero-arrows-up-down"
            icon_color="text-accent-sky"
          />
          <.prop_field
            :if={@data["result"] != "first"}
            label="At Most"
            field="limit"
            value={@data["limit"] || "100"}
            type="number"
            icon="hero-hashtag"
            icon_color="text-accent-amber"
          />
        </div>
        <.prop_select
          :if={@data["operation"] == "update"}
          label="When No Row Matches"
          field="insert_missing"
          value={to_string(@data["insert_missing"] == true)}
          options={[{"Do nothing", "false"}, {"Add a row with the values", "true"}]}
          icon="hero-plus-circle"
          icon_color="text-accent-emerald"
        />
        <.prop_select
          :if={@data["operation"] == "insert"}
          label="If the Flow Fails Later"
          field="undo"
          value={to_string(@data["undo"] == true)}
          options={[{"Keep the row", "false"}, {"Delete the row", "true"}]}
          icon="hero-arrow-uturn-left"
          icon_color="text-accent-red"
        />
        <.skip_condition_fields node_id={@node_id} skip_condition={@data["skip_condition"] || ""} />
      </div>
    </div>
    """
  end

  def node_properties(%{type: "knowledge"} = assigns) do
    ~H"""
    <div class="space-y-4">
      <.properties_tabs tabs={[{"Search", "settings"}, {"Advanced", "advanced"}]} active={@tab} />

      <div :if={@tab == "settings"} class="space-y-5">
        <.prop_field
          label="Name"
          field="name"
          value={@data["name"] || "Documents"}
          icon="hero-tag"
          icon_color="text-accent-violet"
        />
        <.knowledge_properties
          data={@data}
          collections={@collections}
          knowledge_path={@knowledge_path}
        />
      </div>

      <div :if={@tab == "advanced"} class="space-y-4">
        <.prop_field
          label="Variable for the Result"
          field="state_key"
          value={@data["state_key"] || "knowledge"}
          placeholder="knowledge"
          icon="hero-key"
          icon_color="text-accent-emerald"
        />
        <.prop_field
          label="At Most"
          field="limit"
          value={@data["limit"] || "5"}
          type="number"
          icon="hero-hashtag"
          icon_color="text-accent-amber"
        />
        <.hint>How many pieces the next step receives. The largest number is 20.</.hint>
        <.skip_condition_fields node_id={@node_id} skip_condition={@data["skip_condition"] || ""} />
      </div>
    </div>
    """
  end

  def node_properties(%{type: "approval"} = assigns) do
    ~H"""
    <div class="space-y-4">
      <.prop_field
        label="Name"
        field="name"
        value={@data["name"] || "Approval"}
        icon="hero-tag"
        icon_color="text-accent-violet"
      />
      <.prop_field
        label="Question"
        field="title"
        value={@data["title"] || ""}
        placeholder="Refund {{input.customer}}?"
        icon="hero-hand-raised"
        icon_color="text-accent-sky"
      />
      <.prop_field
        label="Details"
        field="message"
        value={@data["message"] || ""}
        placeholder="What the person needs to know to decide"
        type="textarea"
        rows="4"
        icon="hero-chat-bubble-bottom-center-text"
        icon_color="text-accent-blue"
      />
      <.hint icon="hero-inbox-arrow-down-mini">
        It appears in Approvals, with the data of the previous step. Texts can have
        <.inline_code>{"{{input.name}}"}</.inline_code>
        and <.inline_code>{"{{state.name}}"}</.inline_code>.
      </.hint>
      <.start_hint />
      <.prop_field
        label="Expires After (hours)"
        field="expires_in_hours"
        value={@data["expires_in_hours"] || ""}
        placeholder={if @data["link_flow_id"] in [nil, ""], do: "Never", else: "72"}
        type="number"
        icon="hero-clock"
        icon_color="text-accent-orange"
      />
      <.prop_select
        label="A person without an account can decide"
        field="link_flow_id"
        value={@data["link_flow_id"] || ""}
        options={[
          {"No, only the team", ""}
          | for(
              flow <- @org_flows,
              flow[:sends_link] or flow.id == @data["link_flow_id"],
              do: {"Yes, this flow sends the link: #{flow.name}", flow.id}
            )
        ]}
        icon="hero-link"
        icon_color="text-accent-emerald"
      />
      <.hint :if={@data["link_flow_id"] not in [nil, ""]} icon="hero-paper-airplane-mini">
        That flow receives <.inline_code>title</.inline_code>, <.inline_code>message</.inline_code>, <.inline_code>link</.inline_code>,
        <.inline_code>expires_at</.inline_code>
        and the
        <.inline_code>input</.inline_code>
        of this step. The page shows only the question and the details, and the link works for one
        decision.
      </.hint>
      <.hint>
        The input goes on by <strong>Approved</strong>, or by <strong>Rejected</strong> when the
        person refuses or the time ends. The decision is in <.inline_code>state["approval"]</.inline_code>.
      </.hint>
      <.skip_condition_fields node_id={@node_id} skip_condition={@data["skip_condition"] || ""} />
    </div>
    """
  end

  def node_properties(%{type: "fail"} = assigns) do
    ~H"""
    <div class="space-y-4">
      <.node_common_fields
        data={@data}
        name_default="Fail"
        name_placeholder="Fail"
        description_placeholder="When does this error occur?"
      />
      <div>
        <.field_label icon="hero-exclamation-triangle" icon_color="text-accent-red">
          Error Message
        </.field_label>
        <p class="text-muted-caption mb-1.5">
          A text in Elixir, between quotes. It can use
          <.inline_code>input</.inline_code>
          and <.inline_code>state</.inline_code>.
        </p>
        <.code_editor_field
          id={"code-editor-#{@node_id}-message"}
          value={@data["message"] || ~S|"The flow stopped here"|}
          language="elixir"
          readonly={false}
          event="update_node_data"
          field="message"
          class="w-full rounded-lg"
          height="100px"
          max_height=""
        />
      </div>
      <.prop_select
        label="Show the Variables in the Error"
        field="include_state"
        value={to_string(@data["include_state"] || false)}
        options={[{"No", "false"}, {"Yes", "true"}]}
        icon="hero-document-text"
        icon_color="text-accent-amber"
      />
    </div>
    """
  end

  def node_properties(%{type: "debug"} = assigns) do
    ~H"""
    <div class="space-y-4">
      <.prop_field
        label="Name"
        field="name"
        value={@data["name"] || "Debug"}
        placeholder="Debug"
        icon="hero-tag"
        icon_color="text-accent-violet"
      />
      <div>
        <.field_label icon="hero-bug-ant" icon_color="text-accent-purple">What to See</.field_label>
        <p class="text-muted-caption mb-1.5">
          A value, in Elixir. Empty is the input of the step.
        </p>
        <.code_editor_field
          id={"code-editor-#{@node_id}-expression"}
          value={@data["expression"] || ""}
          language="elixir"
          readonly={false}
          event="update_node_data"
          field="expression"
          class="w-full rounded-lg"
          height="100px"
          max_height=""
        />
      </div>
      <.prop_select
        label="Level in the Log"
        field="log_level"
        value={@data["log_level"] || "info"}
        options={[{"Debug", "debug"}, {"Info", "info"}, {"Warning", "warning"}]}
        icon="hero-signal"
        icon_color="text-accent-cyan"
      />
      <.prop_field
        label="Variable for the Result"
        field="state_key"
        value={@data["state_key"] || "debug"}
        placeholder="debug"
        icon="hero-key"
        icon_color="text-accent-emerald"
      />
    </div>
    """
  end

  def node_properties(assigns) do
    ~H"""
    <div class="space-y-4">
      <.prop_field
        label="Name"
        field="name"
        value={@data["name"] || ""}
        placeholder="Name"
      />
    </div>
    """
  end

  defp sort_options(tables, id) do
    case Enum.find(tables, &(&1.id == id)) do
      nil -> []
      table -> Enum.map(table.columns, &{column_label(&1.name), &1.name})
    end
  end

  defp tools_label(tools) when tools in [nil, []], do: "Tools"
  defp tools_label(tools), do: "Tools (#{length(tools)})"

  @tool_types %{
    "api" => {"hero-cube", "accent-blue"},
    "flow" => {"hero-arrow-path-rounded-square", "accent-violet"},
    "table" => {"hero-table-cells", "accent-teal"},
    "knowledge" => {"hero-book-open", "accent-amber"}
  }

  # The tools that the node has but no longer exist stay in the list, so they can be removed
  defp tool_items(available, chosen) do
    chosen = Map.new(chosen || [], &{{&1["type"], &1["id"]}, &1})
    known = MapSet.new(available, &{&1.type, &1.id})

    missing =
      for {{type, id} = key, _tool} <- chosen, key not in known do
        %{type: type, id: id, name: "No longer exists", description: "Remove it from this step"}
      end

    for item <- missing ++ available do
      {icon, color} = Map.fetch!(@tool_types, item.type)
      tool = chosen[{item.type, item.id}]

      Map.merge(item, %{
        icon: icon,
        color: color,
        checked: tool != nil,
        option: tool_approval(item.type, tool),
        choices: tool_actions(item.type, tool)
      })
    end
  end

  # Only what changes a table can need a person
  defp tool_approval("table", tool) when tool != nil do
    if allowed_actions(tool) == ["find"], do: nil, else: tool["approval"] == true
  end

  # A search changes nothing
  defp tool_approval("knowledge", _tool), do: nil
  defp tool_approval(_type, tool), do: tool != nil and tool["approval"] == true

  @table_actions [{"find", "Read"}, {"insert", "Add"}, {"update", "Change"}, {"delete", "Delete"}]

  defp tool_actions("table", tool) when tool != nil do
    allowed = allowed_actions(tool)

    for {value, label} <- @table_actions,
        do: %{value: value, label: label, checked: value in allowed}
  end

  defp tool_actions(_type, _tool), do: []

  defp allowed_actions(tool), do: tool["actions"] || ["find"]

  # ── Private helper components ─────────────────────────────────────────────

  attr :node_id, :string, required: true
  attr :skip_condition, :string, default: ""

  defp skip_condition_fields(assigns) do
    ~H"""
    <div class="border-t pt-4 mt-4">
      <.field_label icon="hero-funnel" icon_color="text-yellow-400">Skip When</.field_label>
      <p class="text-muted-caption mb-1.5">
        The step does not run when this is true
      </p>
      <.code_editor_field
        id={"code-editor-#{@node_id}-skip_condition"}
        value={@skip_condition}
        language="elixir"
        readonly={false}
        event="update_node_data"
        field="skip_condition"
        class="w-full rounded-lg"
        height="60px"
        max_height=""
      />
    </div>
    """
  end

  attr :data, :map, required: true
  attr :name_default, :string, required: true
  attr :name_placeholder, :string, default: ""
  attr :description_placeholder, :string, required: true

  defp node_common_fields(assigns) do
    ~H"""
    <.prop_field
      label="Name"
      field="name"
      value={@data["name"] || @name_default}
      placeholder={@name_placeholder}
      icon="hero-tag"
      icon_color="text-accent-violet"
    />
    <.prop_field
      label="Description"
      field="description"
      value={@data["description"] || ""}
      placeholder={@description_placeholder}
      type="textarea"
      icon="hero-chat-bubble-bottom-center-text"
      icon_color="text-accent-sky"
    />
    """
  end

  # ── Reusable property field components ───────────────────────────────────

  @doc false
  @spec format_branch_labels(term()) :: String.t()
  def format_branch_labels(labels) when is_map(labels) do
    labels
    |> Enum.sort_by(fn {k, _v} -> String.to_integer(k) end)
    |> Enum.map_join("\n", fn {_k, v} -> v end)
  end

  def format_branch_labels(labels) when is_binary(labels), do: labels
  def format_branch_labels(_), do: ""

  @doc false
  @spec format_status_codes(term()) :: String.t()
  def format_status_codes(codes) when is_list(codes), do: Enum.join(codes, ", ")
  def format_status_codes(_), do: ""

  attr :label, :string, required: true
  attr :field, :string, required: true
  attr :value, :string, default: ""
  attr :placeholder, :string, default: ""
  attr :type, :string, default: "text"
  attr :rows, :string, default: "3", doc: "of a textarea"
  attr :icon, :string, default: nil
  attr :icon_color, :string, default: "text-accent-blue"

  @spec prop_field(map()) :: Phoenix.LiveView.Rendered.t()
  def prop_field(%{type: "textarea"} = assigns) do
    ~H"""
    <div>
      <.field_label icon={@icon} icon_color={@icon_color}>{@label}</.field_label>
      <.inline_textarea
        name={@field}
        value={@value}
        rows={@rows}
        placeholder={@placeholder}
        data-testid={"flow-prop-#{@field}"}
        phx-blur="update_node_data"
        phx-value-field={@field}
      />
    </div>
    """
  end

  def prop_field(assigns) do
    ~H"""
    <div>
      <.field_label icon={@icon} icon_color={@icon_color}>{@label}</.field_label>
      <.inline_input
        name={@field}
        type={@type}
        value={@value}
        placeholder={@placeholder}
        data-testid={"flow-prop-#{@field}"}
        phx-blur="update_node_data"
        phx-value-field={@field}
      />
    </div>
    """
  end

  attr :label, :string, required: true
  attr :field, :string, required: true
  attr :value, :string, default: ""
  attr :options, :list, required: true
  attr :icon, :string, default: nil
  attr :icon_color, :string, default: "text-accent-blue"

  @spec prop_select(map()) :: Phoenix.LiveView.Rendered.t()
  def prop_select(assigns) do
    ~H"""
    <form id={"flow-prop-form-#{@field}"} phx-change="update_node_data">
      <.field_label icon={@icon} icon_color={@icon_color}>{@label}</.field_label>
      <.inline_select
        name={@field}
        options={@options}
        value={@value}
        data-testid={"flow-prop-#{@field}"}
      />
    </form>
    """
  end

  @units [{"seconds", 1_000}, {"minutes", 60_000}, {"hours", 3_600_000}, {"days", 86_400_000}]

  attr :label, :string, required: true
  attr :field, :string, required: true
  attr :value, :any, required: true, doc: "milliseconds"
  attr :icon, :string, default: nil
  attr :icon_color, :string, default: "text-accent-blue"

  @doc "A time, in the unit that reads best."
  @spec prop_duration(map()) :: Phoenix.LiveView.Rendered.t()
  def prop_duration(assigns) do
    {amount, unit} = amount(assigns.value)
    assigns = assign(assigns, amount: amount, unit: unit, units: @units)

    ~H"""
    <form
      id={"flow-prop-form-#{@field}"}
      phx-change="update_node_duration"
      phx-submit="update_node_duration"
      phx-value-field={@field}
    >
      <.field_label icon={@icon} icon_color={@icon_color}>{@label}</.field_label>
      <div class="flex gap-2">
        <.inline_input
          name="amount"
          type="number"
          min="0"
          step="any"
          value={@amount}
          phx-debounce="blur"
          aria-label={@label}
          data-testid={"flow-prop-#{@field}"}
        />
        <.inline_select
          name="unit"
          value={@unit}
          options={@units}
          class="w-32 shrink-0"
          aria-label="Unit"
          data-testid={"flow-prop-#{@field}-unit"}
        />
      </div>
    </form>
    """
  end

  defp amount(ms) when is_integer(ms) and ms > 0 do
    {_name, unit} =
      @units
      |> Enum.reverse()
      |> Enum.find(hd(@units), fn {_name, unit} -> rem(ms, unit) == 0 end)

    {if(rem(ms, unit) == 0, do: div(ms, unit), else: ms / unit), unit}
  end

  defp amount(_value), do: {nil, 1_000}

  # ── Properties tab bar ───────────────────────────────────────────────────

  attr :tabs, :list, required: true
  attr :active, :string, required: true

  @spec properties_tabs(map()) :: Phoenix.LiveView.Rendered.t()
  def properties_tabs(assigns) do
    assigns =
      assign(assigns, :normalized_tabs, Enum.map(assigns.tabs, fn {label, id} -> {id, label} end))

    ~H"""
    <.underline_tabs
      tabs={@normalized_tabs}
      active={@active}
      click_event="set_properties_tab"
      class="-mx-4 px-4"
    />
    """
  end
end
