defmodule Blackboex.Repo.Migrations.AddEnumCheckConstraintsToApis do
  use Ecto.Migration

  # DB-level CHECK constraints backing the stringly-typed enum fields on `apis`
  # (plano §1.4.3). The Ecto changeset enforces these via `validate_inclusion/3`;
  # the CHECK is the backstop for raw writes (admin, `bin/blackboex eval`).
  # Values mirror Blackboex.Apis.Api @valid_* lists exactly. `col IN (...)` lets
  # NULL through, which is fine — these columns are NOT NULL with defaults.

  def up do
    create constraint(:apis, :apis_status_check,
             check: "status IN ('draft','compiled','published','archived')"
           )

    create constraint(:apis, :apis_method_check,
             check: "method IN ('GET','POST','PUT','PATCH','DELETE')"
           )

    create constraint(:apis, :apis_template_type_check,
             check: "template_type IN ('computation','crud','webhook')"
           )

    create constraint(:apis, :apis_visibility_check, check: "visibility IN ('private','public')")
  end

  def down do
    drop constraint(:apis, :apis_status_check)
    drop constraint(:apis, :apis_method_check)
    drop constraint(:apis, :apis_template_type_check)
    drop constraint(:apis, :apis_visibility_check)
  end
end
