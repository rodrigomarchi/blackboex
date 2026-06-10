import { expect, Locator, Page } from '@playwright/test';

type AgentProposalWaiter = {
  chatPanel: Locator;
  failureLabel: string;
  page: Page;
  proposalReadyText: string;
  reviewBar: Locator;
  timeout?: number;
};

export async function waitForAgentProposalOrFailure({
  chatPanel,
  failureLabel,
  page,
  proposalReadyText,
  reviewBar,
  timeout = 180_000,
}: AgentProposalWaiter) {
  const failure = chatPanel
    .getByText(/Agent failed/i)
    .or(page.getByRole('alert').filter({ hasText: /Agent failed/i }))
    .first();

  const outcome = await Promise.race([
    reviewBar
      .waitFor({ state: 'visible', timeout })
      .then(() => 'proposal' as const),
    failure
      .waitFor({ state: 'visible', timeout })
      .then(() => 'failure' as const),
  ]);

  if (outcome === 'failure') {
    const failureText = (await failure.textContent().catch(() => null))?.trim();

    throw new Error(
      [
        `${failureLabel} failed before producing a proposal.`,
        failureText ? `Visible failure: ${failureText}` : null,
        'Check E2E_ANTHROPIC_API_KEY, provider configuration, and server logs.',
      ]
        .filter(Boolean)
        .join(' '),
    );
  }

  await expect(reviewBar).toContainText(proposalReadyText, { timeout: 1_000 });
}
