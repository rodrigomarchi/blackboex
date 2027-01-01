defmodule BlackboexWeb.Components.StatusHelpersTest do
  use ExUnit.Case, async: true

  alias BlackboexWeb.Components.StatusHelpers

  # ── process_status_classes ────────────────────────────────────────────

  describe "process_status_classes/1" do
    test "returns warning classes for pending" do
      assert StatusHelpers.process_status_classes("pending") ==
               "border-warning bg-warning/10 text-warning-foreground"
    end

    test "returns generating classes with animate-pulse for generating" do
      result = StatusHelpers.process_status_classes("generating")
      assert result =~ "animate-pulse"
      assert result =~ "border-status-generating"
    end

    test "returns same generating classes for validating" do
      assert StatusHelpers.process_status_classes("validating") ==
               StatusHelpers.process_status_classes("generating")
    end

    test "returns info classes for running" do
      assert StatusHelpers.process_status_classes("running") ==
               "border-info bg-info/10 text-info-foreground"
    end

    test "returns fallback classes for unknown process status" do
      assert StatusHelpers.process_status_classes("idle") ==
               "border bg-muted text-muted-foreground"

      assert StatusHelpers.process_status_classes("") == "border bg-muted text-muted-foreground"
    end
  end

  # ── result_classes ────────────────────────────────────────────────────

  # ── api_key_status_classes ────────────────────────────────────────────

  describe "api_key_status_classes/1" do
    test "returns active classes for Active" do
      assert StatusHelpers.api_key_status_classes("Active") ==
               "bg-status-active/10 text-status-active-foreground"
    end

    test "returns expired classes for Expired" do
      assert StatusHelpers.api_key_status_classes("Expired") ==
               "bg-status-expired/10 text-status-expired-foreground"
    end

    test "returns destructive classes for Revoked" do
      assert StatusHelpers.api_key_status_classes("Revoked") ==
               "bg-destructive/10 text-destructive"
    end

    test "returns fallback classes for unknown key status" do
      assert StatusHelpers.api_key_status_classes("active") ==
               "bg-muted text-muted-foreground"

      assert StatusHelpers.api_key_status_classes("") == "bg-muted text-muted-foreground"
    end
  end

  # ── chart_color ───────────────────────────────────────────────────────
end
