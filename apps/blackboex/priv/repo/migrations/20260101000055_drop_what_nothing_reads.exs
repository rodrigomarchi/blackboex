defmodule Blackboex.Repo.Migrations.DropWhatNothingReads do
  use Ecto.Migration

  def up do
    # The tests of an API are files of type "test"
    drop table(:test_suites)

    # The output of a playground is in its executions
    alter table(:playgrounds) do
      remove :last_output
    end
  end
end
