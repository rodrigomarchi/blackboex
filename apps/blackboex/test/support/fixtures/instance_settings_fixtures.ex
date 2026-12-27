defmodule Blackboex.InstanceSettingsFixtures do
  @moduledoc "Fixtures for `Blackboex.Settings`."

  alias Blackboex.Settings

  @spec instance_setting_fixture() :: Blackboex.Settings.InstanceSetting.t()
  def instance_setting_fixture do
    Settings.invalidate_cache()
    Settings.mark_setup_completed!()
  end
end
