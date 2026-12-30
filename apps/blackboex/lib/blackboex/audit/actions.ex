defmodule Blackboex.Audit.Actions do
  @moduledoc """
  Everything that goes in the activity of an organization, in groups, with the words that people
  read between who did it and the name of the thing.
  """

  @groups [
    login: [
      {"login.done", "logged in"},
      {"password.changed", "changed their password"},
      {"email.changed", "changed their email to"},
      {"two_steps.on", "turned on the login in two steps"},
      {"two_steps.off", "turned off the login in two steps"},
      {"two_steps.new_recovery_codes", "made new recovery codes"}
    ],
    people: [
      {"member.invited", "invited"},
      {"member.joined", "joined the organization"},
      {"member.role_changed", "changed the role of"},
      {"member.removed", "removed from the organization"},
      {"project_member.added", "gave access to a project to"},
      {"project_member.role_changed", "changed the role in a project of"},
      {"project_member.removed", "took the access to a project from"},
      {"two_steps.off_by_owner", "turned off the two steps of"}
    ],
    secrets: [
      {"api_key.created", "created the API key"},
      {"api_key.revoked", "revoked the API key"},
      {"env_var.created", "created the env var"},
      {"env_var.updated", "changed the env var"},
      {"env_var.deleted", "deleted the env var"},
      {"integration.created", "connected the AI provider"},
      {"integration.updated", "changed the AI provider"},
      {"integration.activated", "chose the AI provider"},
      {"integration.deleted", "disconnected the AI provider"},
      {"flow.secret_changed", "changed the webhook secret of the flow"}
    ],
    open: [
      {"api.published", "published the API"},
      {"api.unpublished", "unpublished the API"},
      {"api.access_changed", "changed who can call the API"},
      {"flow.activated", "activated the flow"},
      {"flow.deactivated", "deactivated the flow"},
      {"form.published", "published the form"},
      {"form.unpublished", "closed the form"},
      {"form.access_changed", "changed who can open the form"},
      {"chat.published", "published the chat"},
      {"chat.unpublished", "closed the chat"},
      {"chat.access_changed", "changed who can open the chat"},
      {"file.shared", "shared the file"},
      {"file.unshared", "stopped sharing the file"}
    ],
    decisions: [
      {"approval.approved", "approved"},
      {"approval.rejected", "rejected"}
    ],
    settings: [
      {"organization.updated", "changed the settings of the organization"},
      {"two_steps.required", "made the login in two steps required for everyone"},
      {"two_steps.optional", "made the login in two steps optional"},
      {"project.created", "created the project"},
      {"project.updated", "changed the settings of the project"},
      {"schedule.resumed", "resumed the schedule of the flow"},
      {"schedule.paused", "paused the schedule of the flow"}
    ],
    gone: [
      {"project.deleted", "deleted the project"},
      {"api.deleted", "deleted the API"},
      {"flow.deleted", "deleted the flow"},
      {"page.deleted", "deleted the page"},
      {"playground.deleted", "deleted the playground"},
      {"table.deleted", "deleted the table"},
      {"collection.deleted", "deleted the knowledge base"},
      {"file.deleted", "deleted the file"},
      {"form.deleted", "deleted the form"},
      {"chat.deleted", "deleted the chat"},
      {"schedule.deleted", "deleted the schedule of the flow"},
      {"api.moved", "moved to another project the API"},
      {"flow.moved", "moved to another project the flow"},
      {"playground.moved", "moved to another project the playground"}
    ]
  ]

  @words @groups |> Keyword.values() |> List.flatten() |> Map.new()
  @group_of for {group, actions} <- @groups,
                {action, _words} <- actions,
                into: %{},
                do: {action, group}

  @type group :: :login | :people | :secrets | :open | :decisions | :settings | :gone

  @spec groups() :: [group()]
  def groups, do: Keyword.keys(@groups)

  @doc "The actions of a group."
  @spec of(group()) :: [String.t()]
  def of(group), do: Enum.map(@groups[group], &elem(&1, 0))

  @doc "The group of an action. An action that is not here is a mistake in the code."
  @spec group(String.t()) :: group()
  def group(action), do: Map.fetch!(@group_of, action)

  @spec words(String.t()) :: String.t()
  def words(action), do: Map.fetch!(@words, action)
end
