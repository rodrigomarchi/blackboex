defmodule Blackboex.Repo.Migrations.MakeApiEventSequenceUnique do
  use Ecto.Migration

  def up do
    execute("""
    WITH duplicate_runs AS (
      SELECT DISTINCT run_id
      FROM (
        SELECT run_id, sequence
        FROM events
        GROUP BY run_id, sequence
        HAVING count(*) > 1
      ) duplicates
    ),
    ordered_events AS (
      SELECT
        id,
        row_number() OVER (
          PARTITION BY run_id
          ORDER BY sequence ASC, inserted_at ASC, id ASC
        ) - 1 AS new_sequence
      FROM events
      WHERE run_id IN (SELECT run_id FROM duplicate_runs)
    )
    UPDATE events AS event
    SET sequence = ordered_events.new_sequence
    FROM ordered_events
    WHERE event.id = ordered_events.id
      AND event.sequence <> ordered_events.new_sequence
    """)

    drop_if_exists index(:events, [:run_id, :sequence], name: :events_run_id_sequence_index)
    create unique_index(:events, [:run_id, :sequence], name: :events_run_id_sequence_index)
  end

  def down do
    drop_if_exists index(:events, [:run_id, :sequence], name: :events_run_id_sequence_index)
    create index(:events, [:run_id, :sequence], name: :events_run_id_sequence_index)
  end
end
