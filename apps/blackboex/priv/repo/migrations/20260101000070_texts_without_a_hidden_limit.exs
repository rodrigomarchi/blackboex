defmodule Blackboex.Repo.Migrations.TextsWithoutAHiddenLimit do
  use Ecto.Migration

  # `:string` is varchar(255): a longer text raised an error of the database, even when the schema
  # accepts it. PostgreSQL stores both in the same way, so the schemas alone have the limits.
  def up do
    execute("""
    DO $$
    DECLARE found record;
    BEGIN
      FOR found IN
        SELECT table_name, column_name FROM information_schema.columns
        WHERE table_schema = current_schema() AND data_type = 'character varying'
          AND table_name NOT LIKE 'oban%' AND table_name <> 'schema_migrations'
      LOOP
        EXECUTE format('ALTER TABLE %I ALTER COLUMN %I TYPE text', found.table_name, found.column_name);
      END LOOP;
    END $$;
    """)
  end

  def down, do: :ok
end
