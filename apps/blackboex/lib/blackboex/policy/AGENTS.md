# Policy Context — Who Can Do What

`Blackboex.Policy` (`lib/blackboex/policy.ex`) is the only place that says which role can do each
action. It uses the LetMe DSL. `checks.ex` has the two checks of the `allow` lines.

The policy answers "can this scope do this action?". It does not check that a record belongs to
the organization or the project: the query that reads the record does that.

## The Two Checks

| Check | Looks at | For |
|---|---|---|
| `org_role: role` | The role in the organization, exactly | What belongs to the organization: itself, its members, its projects, API keys |
| `project_role: role` | The role in the project of the scope, at least | What is inside a project: APIs, flows, pages, playgrounds, tables, documents |

The order in a project is `:admin` > `:editor` > `:viewer`. The owners and the admins of the
organization are admins of all of its projects.

Both compare the organization of the scope with the one that is the third argument, and refuse a
scope without a membership. The `allow` lines of an action are alternatives.

## Rules

1. **The scope must have the project of the item.** `Projects.enter/2` makes it. A person can be an
   admin of one project and only see another, so the scope of the open project says nothing about
   an item of another one (the list of projects has actions on all of them).
2. **Each event that changes data is checked.** In a LiveView, its entry in `@actions` of
   `BlackboexWeb.Hooks.AuthorizeEvents` does it. LiveComponents, controllers and contexts call
   `Policy.authorize_and_track/3`. Hiding a button is not enough.
3. The action is the full atom: `:api_delete`, `:table_update`, `:membership_create`. An action that
   does not exist is refused for everybody.
4. Only owners manage the members of an organization: an admin who could change roles could become
   an owner.

`view_only?/1` says if a person can see a project and change nothing in it: the screens say so.

`authorize_and_track/3` is `authorize/3` plus the `[:blackboex, :policy, :denied]` event. Use
`authorize/3` only in tests.

## A New Action

```elixir
object :report do
  action :update do
    allow project_role: :editor
  end
end
```

```elixir
with {:ok, scope} <- Projects.enter(scope, report.project_id),
     :ok <- Policy.authorize_and_track(:report_update, scope, scope.organization) do
  # change it
end
```

Add its roles to `test/blackboex/policy_test.exs`: who can, who cannot, and somebody of another
organization.
