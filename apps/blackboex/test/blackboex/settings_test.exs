defmodule Blackboex.SettingsTest do
  use Blackboex.DataCase, async: false

  alias Blackboex.Settings
  alias Blackboex.Settings.InstanceSetting

  setup :clear_settings_cache

  defp clear_settings_cache(_ctx) do
    Settings.invalidate_cache()
    :ok
  end

  describe "setup_completed?/0" do
    test "returns false when no instance_setting row exists" do
      refute Settings.setup_completed?()
    end

    test "returns true after mark_setup_completed!/0" do
      Settings.mark_setup_completed!()

      assert Settings.setup_completed?()
    end

    test "uses :persistent_term cache (does not re-query DB)" do
      Settings.mark_setup_completed!()

      assert Settings.setup_completed?()

      # Bypass the context to bust DB state without invalidating the cache.
      Repo.delete_all(InstanceSetting)

      # Cache still serves true.
      assert Settings.setup_completed?()

      # Explicit invalidation now reflects the empty DB.
      Settings.invalidate_cache()
      refute Settings.setup_completed?()
    end
  end

  describe "mark_setup_completed!/0" do
    test "inserts the singleton and sets setup_completed_at" do
      settings =
        Settings.mark_setup_completed!()

      assert settings.id == 1
      assert %DateTime{} = settings.setup_completed_at
    end

    test "raises when called twice (singleton constraint)" do
      Settings.mark_setup_completed!()

      assert_raise Ecto.ConstraintError, fn ->
        Settings.mark_setup_completed!()
      end
    end

    test "invalidates cache so subsequent setup_completed?/0 reflects new state" do
      refute Settings.setup_completed?()

      Settings.mark_setup_completed!()

      assert Settings.setup_completed?()
    end
  end
end
