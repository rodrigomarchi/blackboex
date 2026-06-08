defmodule Blackboex.Repo.Migrations.CreateApis do
  use Ecto.Migration

  def change do
    create table(:apis, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :organization_id,
          references(:organizations, type: :binary_id, on_delete: :delete_all),
          null: false

      add :project_id,
          references(:projects,
            with: [organization_id: :organization_id],
            match: :full,
            type: :binary_id,
            on_delete: :delete_all
          ),
          null: false

      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :slug, :string, null: false
      add :description, :text
      add :template_type, :string, null: false, default: "computation"
      add :status, :string, null: false, default: "draft"
      add :method, :string, null: false, default: "POST"
      add :param_schema, :map
      add :example_request, :map
      add :example_response, :map
      add :visibility, :string, null: false, default: "private"
      add :requires_auth, :boolean, null: false, default: true
      add :documentation_md, :text
      add :generation_status, :string
      add :generation_error, :text
      add :validation_report, :map
      add :template_id, :string
      add :sample_uuid, :uuid
      add :sample_manifest_version, :string

      timestamps()
    end

    create unique_index(:apis, [:project_id, :slug])
    create index(:apis, [:user_id])
    create index(:apis, [:status])
    create index(:apis, [:project_id])
    create index(:apis, [:project_id, :organization_id])
    create index(:apis, [:organization_id, :inserted_at])
    create index(:apis, [:project_id, :inserted_at])
    create index(:apis, [:project_id, :name])

    create unique_index(:apis, [:project_id, :sample_uuid],
             where: "sample_uuid IS NOT NULL",
             name: :apis_project_id_sample_uuid_index
           )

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
end
