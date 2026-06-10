import { test, expect } from '@playwright/test';
import { waitForAgentProposalOrFailure } from '../../helpers/agentProposal';
import { seedWorkspace } from '../../helpers/workspace';
import { ApiEditorPage } from '../../pages/ApiEditorPage';
import { IntegrationsPage } from '../../pages/IntegrationsPage';
import { LoginPage } from '../../pages/LoginPage';

const realAgentEnabled = process.env.E2E_RUN_REAL_AGENTS === '1';
const anthropicKey = process.env.E2E_ANTHROPIC_API_KEY;

test.describe('@feature:agent-apis Real API Agent', () => {
  test.skip(
    !realAgentEnabled || !anthropicKey,
    'Set E2E_RUN_REAL_AGENTS=1 and E2E_ANTHROPIC_API_KEY to run costly real-agent E2E.',
  );

  test('runs the API Agent from a blank API, reviews the proposal, accepts it, and invokes the generated endpoint', async ({
    page,
  }) => {
    test.setTimeout(300_000);

    const workspace = seedWorkspace();
    const marker = `E2E_API_AGENT_${Date.now()}`;
    const apiName = `Factorial API ${Date.now()}`;

    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const integrations = new IntegrationsPage(page);
    await integrations.open(workspace);
    await integrations.saveKey(anthropicKey!);

    const editor = new ApiEditorPage(page);
    await editor.openProjectApis(workspace);
    await editor.createBlankApi(apiName);

    await expect(
      page.locator('[data-role="llm-not-configured-banner"]'),
    ).toHaveCount(0);

    await editor.sendAgentMessage(`
Create a POST computation API for factorial.

Exact contract:
- Request body is a JSON object with integer field "n".
- For {"n": 5}, return a JSON object containing "factorial": 120.
- Every successful response must also include "marker": "${marker}".
- Validate that n is present and is a non-negative integer.
- Keep the implementation deterministic and pure Elixir.
`);

    await waitForAgentProposalOrFailure({
      chatPanel: editor.chatPanel,
      failureLabel: 'API Agent',
      page,
      proposalReadyText: 'API proposal ready',
      reviewBar: editor.reviewBar,
      timeout: 240_000,
    });

    await expect(editor.editorRegion).toContainText('factorial', {
      timeout: 30_000,
    });
    await expect(editor.editorRegion).toContainText(marker);
    await expect(editor.reviewBar).toContainText('REVIEW');

    await editor.acceptAgentProposal();

    await page.reload();
    await editor.waitForChatEditor();
    await expect(editor.editorRegion).toContainText('factorial');
    await expect(editor.editorRegion).toContainText(marker);
    await expect(editor.reviewBar).toHaveCount(0);

    await editor.openRunTab();
    await editor.setRequestBody(JSON.stringify({ n: 5 }, null, 2));
    await editor.sendRequest();

    await expect(editor.responseViewer).toContainText('factorial');
    await expect(editor.responseViewer).toContainText('120');
    await expect(editor.responseViewer).toContainText(marker);
  });
});
