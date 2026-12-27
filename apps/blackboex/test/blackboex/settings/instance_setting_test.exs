defmodule Blackboex.Settings.InstanceSettingTest do
  use Blackboex.DataCase, async: true

  alias Blackboex.Settings.InstanceSetting

  test "requires setup_completed_at" do
    refute InstanceSetting.changeset(%InstanceSetting{id: 1}, %{}).valid?

    assert InstanceSetting.changeset(%InstanceSetting{id: 1}, %{
             setup_completed_at: DateTime.utc_now()
           }).valid?
  end
end
