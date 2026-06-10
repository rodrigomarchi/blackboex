defmodule BlackboexWeb.Components.Editor.ArtifactReviewBarTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :unit

  import BlackboexWeb.Components.Editor.ArtifactReviewBar

  describe "artifact_review_bar/1" do
    test "renders nothing without a proposal" do
      html =
        rendered_to_string(artifact_review_bar(%{proposal: nil}))

      refute html =~ "Accept"
      refute html =~ "Reject"
    end

    test "renders review actions in the artifact shell" do
      html =
        rendered_to_string(
          artifact_review_bar(%{
            proposal: %{proposal_id: "p1", summary: "Update handler"},
            label: "API proposal ready"
          })
        )

      assert html =~ "API proposal ready"
      assert html =~ "Update handler"
      assert html =~ ~s(phx-click="accept_proposal")
      assert html =~ ~s(phx-click="reject_proposal")
    end
  end
end
