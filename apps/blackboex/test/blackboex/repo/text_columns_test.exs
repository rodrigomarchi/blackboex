defmodule Blackboex.Repo.TextColumnsTest do
  use Blackboex.DataCase, async: true

  @moduletag :integration

  test "no column has a limit of length that the schemas do not know" do
    query = """
    SELECT table_name || '.' || column_name FROM information_schema.columns
    WHERE table_schema = current_schema() AND character_maximum_length IS NOT NULL
      AND table_name NOT LIKE 'oban%'
    """

    assert Repo.query!(query).rows == [], "use :text in migrations, not :string"
  end
end
