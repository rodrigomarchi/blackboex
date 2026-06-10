import { test, expect } from '@playwright/test';
import { waitForAgentProposalOrFailure } from '../../helpers/agentProposal';
import { seedWorkspace } from '../../helpers/workspace';
import { IntegrationsPage } from '../../pages/IntegrationsPage';
import { LoginPage } from '../../pages/LoginPage';
import { PlaygroundEditorPage } from '../../pages/PlaygroundEditorPage';

const realAgentEnabled = process.env.E2E_RUN_REAL_AGENTS === '1';
const anthropicKey = process.env.E2E_ANTHROPIC_API_KEY;

test.describe('@feature:agent-playgrounds Real Playground Agent', () => {
  test.skip(
    !realAgentEnabled || !anthropicKey,
    'Set E2E_RUN_REAL_AGENTS=1 and E2E_ANTHROPIC_API_KEY to run costly real-agent E2E.',
  );

  test('runs the Playground Agent, reviews the draft in the editor, accepts it, executes it, and persists code', async ({
    page,
  }) => {
    test.setTimeout(240_000);

    const workspace = seedWorkspace();
    const marker = `E2E_PLAYGROUND_AGENT_${Date.now()}`;

    await new LoginPage(page).loginWithPassword(
      workspace.email,
      workspace.password,
    );

    const integrations = new IntegrationsPage(page);
    await integrations.open(workspace);
    await integrations.saveKey(anthropicKey!);

    const editor = new PlaygroundEditorPage(page);
    await editor.openProjectPlaygrounds(workspace);
    await editor.replaceCode('IO.puts("baseline playground code")');
    await editor.saveCode();

    await expect(
      page.locator('[data-role="llm-not-configured-banner"]'),
    ).toHaveCount(0);

    await editor.sendAgentMessage(`
Replace the entire playground with exactly this Elixir code:

marker = "${marker}"
IO.puts(marker)
Enum.sum([10, 20, 30])

Return the complete code in the required fenced Elixir code block.
`);

    await waitForAgentProposalOrFailure({
      chatPanel: editor.chatPanel,
      failureLabel: 'Playground Agent',
      page,
      proposalReadyText: 'Playground proposal ready',
      reviewBar: editor.reviewBar,
    });

    await expect(editor.codeContent).toContainText(marker, { timeout: 30_000 });
    await expect(editor.codeContent).toContainText('Enum.sum([10, 20, 30])');
    await expect(editor.reviewBar).toContainText('REVIEW');

    await editor.acceptAgentProposal();

    await page.reload();
    await editor.waitForEditor();
    await expect(editor.codeContent).toContainText(marker);
    await expect(editor.codeContent).toContainText('Enum.sum([10, 20, 30])');
    await expect(editor.reviewBar).toHaveCount(0);

    await editor.runCode();
    await editor.openOutputTab();
    await expect(editor.outputPanel).toContainText('Done');
    await expect(editor.outputPanel).toContainText(marker);
    await expect(editor.outputPanel).toContainText('60');
  });
});
