defmodule Blackboex.Repo.Migrations.RepairArtifactProposalsTable do
  use Ecto.Migration

  def up do
    execute("""
    CREATE TABLE IF NOT EXISTS artifact_proposals (
      id uuid PRIMARY KEY,
      subject_type varchar NOT NULL,
      api_id uuid REFERENCES apis(id) ON DELETE CASCADE,
      flow_id uuid REFERENCES flows(id) ON DELETE CASCADE,
      page_id uuid REFERENCES pages(id) ON DELETE CASCADE,
      playground_id uuid REFERENCES playgrounds(id) ON DELETE CASCADE,
      subject_id uuid GENERATED ALWAYS AS (COALESCE(api_id, flow_id, page_id, playground_id)) STORED,
      organization_id uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
      project_id uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
      run_id uuid NOT NULL REFERENCES agent_runs(id) ON DELETE CASCADE,
      created_by_id bigint NOT NULL REFERENCES users(id) ON DELETE SET NULL,
      resolved_by_id bigint REFERENCES users(id) ON DELETE SET NULL,
      status varchar NOT NULL DEFAULT 'pending',
      summary text,
      payload jsonb NOT NULL DEFAULT '{}'::jsonb,
      validation_metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
      resolved_at timestamp(6) without time zone,
      inserted_at timestamp(6) without time zone NOT NULL,
      updated_at timestamp(6) without time zone NOT NULL,
      CONSTRAINT artifact_proposals_subject_match CHECK (
        (
          subject_type = 'api' AND api_id IS NOT NULL AND flow_id IS NULL AND page_id IS NULL AND playground_id IS NULL
        ) OR (
          subject_type = 'flow' AND flow_id IS NOT NULL AND api_id IS NULL AND page_id IS NULL AND playground_id IS NULL
        ) OR (
          subject_type = 'page' AND page_id IS NOT NULL AND api_id IS NULL AND flow_id IS NULL AND playground_id IS NULL
        ) OR (
          subject_type = 'playground' AND playground_id IS NOT NULL AND api_id IS NULL AND flow_id IS NULL AND page_id IS NULL
        )
      ),
      CONSTRAINT artifact_proposals_subject_type_check CHECK (
        subject_type IN ('api', 'flow', 'page', 'playground')
      ),
      CONSTRAINT artifact_proposals_status_check CHECK (
        status IN ('pending', 'accepted', 'rejected', 'superseded')
      )
    )
    """)

    execute("""
    CREATE UNIQUE INDEX IF NOT EXISTS artifact_proposals_run_id_index
    ON artifact_proposals (run_id)
    """)

    execute("""
    CREATE INDEX IF NOT EXISTS artifact_proposals_subject_type_subject_id_status_index
    ON artifact_proposals (subject_type, subject_id, status)
    """)

    execute("""
    CREATE INDEX IF NOT EXISTS artifact_proposals_api_id_status_index
    ON artifact_proposals (api_id, status)
    """)

    execute("""
    CREATE INDEX IF NOT EXISTS artifact_proposals_flow_id_status_index
    ON artifact_proposals (flow_id, status)
    """)

    execute("""
    CREATE INDEX IF NOT EXISTS artifact_proposals_page_id_status_index
    ON artifact_proposals (page_id, status)
    """)

    execute("""
    CREATE INDEX IF NOT EXISTS artifact_proposals_playground_id_status_index
    ON artifact_proposals (playground_id, status)
    """)

    execute("""
    CREATE INDEX IF NOT EXISTS artifact_proposals_organization_id_status_index
    ON artifact_proposals (organization_id, status)
    """)

    execute("""
    CREATE INDEX IF NOT EXISTS artifact_proposals_project_id_status_index
    ON artifact_proposals (project_id, status)
    """)

    execute("""
    CREATE INDEX IF NOT EXISTS artifact_proposals_created_by_id_index
    ON artifact_proposals (created_by_id)
    """)

    execute("""
    CREATE INDEX IF NOT EXISTS artifact_proposals_resolved_by_id_index
    ON artifact_proposals (resolved_by_id)
    """)

    execute("""
    DO $$
    BEGIN
      IF to_regclass('api_edit_proposals') IS NOT NULL THEN
        EXECUTE $repair$
          INSERT INTO artifact_proposals (
            id,
            subject_type,
            api_id,
            organization_id,
            project_id,
            run_id,
            created_by_id,
            resolved_by_id,
            status,
            summary,
            payload,
            validation_metadata,
            resolved_at,
            inserted_at,
            updated_at
          )
          SELECT
            id,
            'api',
            api_id,
            organization_id,
            project_id,
            run_id,
            created_by_id,
            resolved_by_id,
            status,
            summary,
            jsonb_build_object(
              'files', COALESCE(files, '[]'::jsonb),
              'api_attrs', COALESCE(api_attrs, '{}'::jsonb)
            ),
            COALESCE(validation_metadata, '{}'::jsonb),
            resolved_at,
            inserted_at,
            updated_at
          FROM api_edit_proposals
          ON CONFLICT (run_id) DO NOTHING
        $repair$;
      END IF;
    END $$;
    """)
  end

  def down do
    :ok
  end
end
