# AGENTS.md — Two Steps Context

The second step of the login: a code of an app in the phone. Facade: `Blackboex.TwoSteps` (`two_steps.ex`).

| Module | Role |
|--------|------|
| `Device` | Table `login_devices`, one for each person that turned it on: the encrypted secret, the hashed recovery codes, the last code used and the wrong ones |
| `Codes` | Pure: the code of a moment (RFC 6238), and the recovery codes |

## Public API

| Function | Returns | Description |
|----------|---------|-------------|
| `on?(user)` | `boolean()` | |
| `status(user)` | `%{since, recovery_codes} \| nil` | How many recovery codes are left |
| `prepare(user)` | `%{secret, uri, text}` | Nothing is saved. `uri` goes in the QR code, `text` is for who has no camera |
| `turn_on(user, secret, code)` | `{:ok, [recovery_code]} \| {:error, problem}` | The only time that the recovery codes can be read |
| `check(user, code)` | `{:ok, :app \| {:recovery, left}} \| {:error, :wrong_code \| :too_many}` | Takes a code of the app or a recovery code |
| `new_recovery_codes(user, code)`, `turn_off(user, code)` | `{:ok, codes}`, `:ok`, or `{:error, problem}` | |
| `allowed?(organization, user)` | `boolean()` | False when the organization needs it and the person does not have it |
| `required_by(user)` | `[String.t()]` | Names of the organizations of the person that need it |
| `members_on(organization)` | `MapSet.t(user_id)` | |
| `set_required(organization, by, required?)` | `{:ok, organization} \| {:error, :turn_on_first}` | Who asks for it must have it first |
| `can_turn_off_for?(owner, person)`, `turn_off_for(organization, owner, person)` | `boolean()`, `:ok \| {:error, :not_allowed}` | For who lost the phone. The person gets an email |

## Rules

- A code of the app works once, and so does a recovery code. Five wrong ones in a row stop the check for 15 minutes.
- `Projects.can_enter?/2` and `SetOrganizationFromUrl` (plug and hook) ask `allowed?/2`. API keys, webhooks and
  public pages are not people, so nothing changes for them.
- An owner can turn it off only for a person whose organizations are all theirs too. If not, an owner could open the
  door of the organization of somebody else. A platform admin always can.
- The callers check the role: `require_two_steps` and `turn_off_two_steps` in `AuthorizeEvents`.
- Every change is in the audit log (`two_steps.*`).
- Tests: `two_steps_fixture/1` gives a person that has it on, and `app_code/1` is the code of that person now.
