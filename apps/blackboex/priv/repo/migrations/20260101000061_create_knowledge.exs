defmodule Blackboex.Repo.Migrations.CreateKnowledge do
  use Ecto.Migration

  def change do
    # Nobody asks to index a document, and what was spent stays when a person leaves
    alter table(:llm_usage) do
      modify :user_id, references(:users, on_delete: :nilify_all),
        null: true,
        from: {references(:users, on_delete: :delete_all), null: false}
    end

    create table(:knowledge_collections, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :slug, :string, null: false
      add :description, :text
      add :language, :string, null: false, default: "english"

      # Without an integration, the search is only by words
      add :integration_id,
          references(:llm_integrations, type: :binary_id, on_delete: :nilify_all)

      add :model, :string

      add :organization_id,
          references(:organizations, type: :binary_id, on_delete: :delete_all),
          null: false

      add :project_id,
          references(:projects,
            type: :binary_id,
            on_delete: :delete_all,
            with: [organization_id: :organization_id],
            match: :full
          ),
          null: false

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:knowledge_collections, [:project_id, :slug])
    create index(:knowledge_collections, [:project_id, :organization_id])
    create index(:knowledge_collections, [:organization_id])
    create index(:knowledge_collections, [:integration_id])

    create table(:knowledge_documents, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :collection_id,
          references(:knowledge_collections, type: :binary_id, on_delete: :delete_all),
          null: false

      add :name, :string, null: false
      add :file_id, references(:files, type: :binary_id, on_delete: :delete_all)
      add :page_id, references(:pages, type: :binary_id, on_delete: :delete_all)
      add :text, :text
      add :status, :string, null: false, default: "waiting"
      add :error, :text
      add :pieces_count, :integer, null: false, default: 0
      add :content_hash, :binary

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:knowledge_documents, [:collection_id, :file_id])
    create unique_index(:knowledge_documents, [:collection_id, :page_id])
    create index(:knowledge_documents, [:collection_id, :name])
    create index(:knowledge_documents, [:file_id])
    create index(:knowledge_documents, [:page_id])
    create index(:knowledge_documents, [:updated_at], where: "status = 'waiting'")

    create constraint(:knowledge_documents, :knowledge_documents_one_source,
             check: "num_nonnulls(file_id, page_id, text) = 1"
           )

    create table(:knowledge_pieces, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :collection_id,
          references(:knowledge_collections, type: :binary_id, on_delete: :delete_all),
          null: false

      add :document_id,
          references(:knowledge_documents, type: :binary_id, on_delete: :delete_all),
          null: false

      add :position, :integer, null: false
      add :heading, :text
      add :page, :integer
      add :text, :text, null: false

      # What the search by words reads
      add :words, :tsvector

      # What the search by meaning reads: the vector, and one bit for each of its numbers
      add :vector, :binary
      add :bits, :"bit varying"
    end

    create unique_index(:knowledge_pieces, [:document_id, :position])
    create index(:knowledge_pieces, [:collection_id])
    create index(:knowledge_pieces, [:words], using: :gin)

    # A file stays while a document is made of it
    alter table(:file_uses) do
      add :document_id,
          references(:knowledge_documents, type: :binary_id, on_delete: :delete_all)
    end

    create unique_index(:file_uses, [:file_id, :document_id])
    create index(:file_uses, [:document_id])

    drop constraint(:file_uses, :file_uses_one_owner,
           check: "num_nonnulls(execution_id, row_id) = 1"
         )

    create constraint(:file_uses, :file_uses_one_owner,
             check: "num_nonnulls(execution_id, row_id, document_id) = 1"
           )
  end
end
