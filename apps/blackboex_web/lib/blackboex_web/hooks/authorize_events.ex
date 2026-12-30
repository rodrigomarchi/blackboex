defmodule BlackboexWeb.Hooks.AuthorizeEvents do
  @moduledoc """
  LiveView on_mount hook that checks the policy before an event that changes data.

  Hiding a button does not protect its event: any member can send it. `@actions`
  maps each protected event to its `Blackboex.Policy` action. A denied event never
  reaches the LiveView. The membership is read again on each check, so a role change
  applies to pages that are already open.
  """

  import Phoenix.LiveView, only: [attach_hook: 4, put_flash: 3]

  alias Blackboex.Accounts.Scope
  alias Blackboex.Organizations
  alias Blackboex.Policy

  @chat_events ~w(send_chat new_chat cancel_chat accept_proposal reject_proposal approve_plan discard_plan)

  @actions %{
    BlackboexWeb.OrgSettingsLive => %{"save" => :organization_update},
    BlackboexWeb.OrgMemberLive.Index => %{
      "send_invite" => :membership_create,
      "update_role" => :membership_update,
      "remove_member" => :membership_delete,
      "require_two_steps" => :membership_update,
      "turn_off_two_steps" => :membership_update
    },
    BlackboexWeb.ProjectSettingsLive => Map.from_keys(~w(save save_limit), :project_update),
    BlackboexWeb.ProjectMemberLive.Index => %{
      "add_member" => :project_membership_create,
      "update_role" => :project_membership_update,
      "remove_member" => :project_membership_delete
    },
    BlackboexWeb.ProjectLive.EnvVars => %{
      "create_env_var" => :project_update,
      "update_env_var" => :project_update,
      "confirm_delete_env_var" => :project_update
    },
    BlackboexWeb.ProjectLive.LlmIntegrations => %{
      "save" => :project_update,
      "activate" => :project_update,
      "delete" => :project_update,
      "test_connection" => :project_update
    },
    BlackboexWeb.ApiLive.Edit.ChatLive =>
      Map.from_keys(
        @chat_events ++ ~w(quick_action clear_conversation cancel_pipeline),
        :api_update
      ),
    BlackboexWeb.ApiLive.Edit.InfoLive => %{
      "update_info" => :api_update,
      "archive_api" => :api_unpublish
    },
    BlackboexWeb.ApiLive.Edit.PublishLive => %{
      "publish" => :api_publish,
      "publish_version" => :api_publish,
      "save_publish_settings" => :api_publish,
      "unpublish" => :api_unpublish
    },
    BlackboexWeb.ApiLive.Edit.RunLive => %{
      "send_request" => :api_run_tests,
      "quick_test" => :api_run_tests,
      "clear_history" => :api_run_tests
    },
    BlackboexWeb.PageLive.Edit =>
      Map.from_keys(@chat_events ++ ~w(save_title update_content toggle_status), :page_update),
    BlackboexWeb.PageLive.Show => %{"copy" => :page_create},
    BlackboexWeb.PlaygroundLive.Edit =>
      @chat_events
      |> Kernel.++(~w(save save_code))
      |> Map.from_keys(:playground_update)
      |> Map.merge(%{"run" => :playground_execute, "new_playground" => :playground_create}),
    BlackboexWeb.FlowLive.Edit =>
      Map.from_keys(
        @chat_events ++
          ~w(save_definition execute_test_run set_error_flow create_interface run_again test_step fix_with_ai
             test_fix allow_call restore_version show_webhook_secret save_webhook_secret
             new_webhook_secret),
        :flow_update
      ),
    # To send a flow, the policy of the project that receives it decides
    BlackboexWeb.FlowLive.Copy => %{"duplicate" => :flow_create},
    BlackboexWeb.FlowLive.Import => %{"import" => :flow_create},
    BlackboexWeb.FlowLive.Quality => %{"run" => :flow_update},
    BlackboexWeb.FlowLive.QualityCase => %{"save" => :flow_update, "delete" => :flow_update},
    BlackboexWeb.ApprovalLive.Index => %{"decide" => :flow_update},
    BlackboexWeb.ScheduleLive.Index => Map.from_keys(~w(toggle run_now delete), :flow_update),
    BlackboexWeb.ScheduleLive.Edit => %{"save" => :flow_update},
    BlackboexWeb.InterfaceLive.Index => %{
      "start_from" => :flow_create,
      "pick_flow" => :flow_update,
      "delete" => :flow_update
    },
    BlackboexWeb.InterfaceLive.Edit => Map.from_keys(~w(save publish unpublish), :flow_update),
    BlackboexWeb.FileLive.Index => %{
      "share" => :file_update,
      "stop_sharing" => :file_update,
      "keep" => :file_update,
      "delete_file" => :file_delete
    },
    BlackboexWeb.KnowledgeLive.Index => %{"delete_collection" => :knowledge_delete},
    BlackboexWeb.KnowledgeLive.Edit => %{"save" => :knowledge_update},
    BlackboexWeb.KnowledgeLive.Show =>
      Map.from_keys(~w(add_item save_text read_again delete_document), :knowledge_update),
    BlackboexWeb.TableLive.Index => %{"delete_table" => :table_delete},
    BlackboexWeb.TableLive.Edit => %{"save" => :table_update},
    BlackboexWeb.TableLive.Show => Map.from_keys(~w(save_row delete_row import), :table_update)
  }

  @spec on_mount(atom(), map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()}
  def on_mount(:default, _params, _session, socket) do
    case @actions[socket.view] do
      nil ->
        {:cont, socket}

      actions ->
        {:cont,
         attach_hook(socket, :authorize_events, :handle_event, &check(actions, &1, &2, &3))}
    end
  end

  defp check(actions, event, _params, socket) do
    case actions[event] do
      nil -> {:cont, socket}
      action -> authorize(action, socket)
    end
  end

  defp authorize(action, socket) do
    scope = refresh_membership(socket.assigns.current_scope)

    case Policy.authorize_and_track(action, scope, scope.organization) do
      :ok -> {:cont, socket}
      {:error, _reason} -> {:halt, put_flash(socket, :error, "Not authorized.")}
    end
  end

  defp refresh_membership(%Scope{organization: nil} = scope), do: scope

  defp refresh_membership(%Scope{organization: org, user: user} = scope) do
    %{scope | membership: Organizations.get_user_membership(org, user)}
  end
end
