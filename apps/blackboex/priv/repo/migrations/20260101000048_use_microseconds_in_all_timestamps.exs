defmodule Blackboex.Repo.Migrations.UseMicrosecondsInAllTimestamps do
  use Ecto.Migration

  # Rows of the same second had no order
  def up do
    execute("""
    DO $$
    DECLARE c record;
    BEGIN
      FOR c IN
        SELECT table_name, column_name FROM information_schema.columns
        WHERE table_schema = current_schema() AND data_type = 'timestamp without time zone'
          AND datetime_precision = 0 AND table_name <> 'schema_migrations'
      LOOP
        EXECUTE format('ALTER TABLE %I ALTER COLUMN %I TYPE timestamp(6)', c.table_name, c.column_name);
      END LOOP;
    END $$
    """)
  end

  # The old code reads these columns too
  def down, do: :ok
end
