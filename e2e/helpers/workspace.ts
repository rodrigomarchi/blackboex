import { spawnSync } from 'node:child_process';
import { basename, resolve } from 'node:path';

export type SeedPageInput = {
  title: string;
  content?: string;
  children?: SeedPageInput[];
};

export type SeedPlaygroundInput = {
  name: string;
  description?: string;
  code?: string;
};

export type SeedFlowInput = {
  key?: string;
  name: string;
  description?: string;
  template?: string;
  definition?: Record<string, unknown>;
  activate?: boolean;
};

export type SeededPage = {
  id: string;
  title: string;
  slug: string;
  content: string;
  children: SeededPage[];
};

export type SeededPlayground = {
  id: string;
  name: string;
  slug: string;
  description: string | null;
  code: string;
  lastOutput: string | null;
};

export type SeededFlow = {
  id: string;
  name: string;
  slug: string;
  description: string | null;
  status: string;
  webhookPath: string;
};

export type SeededWorkspace = {
  email: string;
  password: string;
  org: { id: string; name: string; slug: string };
  project: { id: string; name: string; slug: string };
  pages: SeededPage[];
  playgrounds: SeededPlayground[];
  flows: SeededFlow[];
};

const repoRoot =
  basename(process.cwd()) === 'e2e'
    ? resolve(process.cwd(), '..')
    : process.cwd();

export function seedWorkspace({
  pages = [],
  playgrounds = [],
  flows = [],
}: {
  pages?: SeedPageInput[];
  playgrounds?: SeedPlaygroundInput[];
  flows?: SeedFlowInput[];
} = {}): SeededWorkspace {
  const runId = `${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
  const password = 'test-password-123';

  const result = spawnSync(
    'mix',
    ['run', '--no-start', 'e2e/support/seed_workspace.exs'],
    {
      cwd: repoRoot,
      encoding: 'utf8',
      env: {
        ...process.env,
        LOG_LEVEL: 'warning',
        MIX_ENV: 'e2e',
        E2E_USER_EMAIL: `pages-${runId}@example.com`,
        E2E_USER_PASSWORD: password,
        E2E_ORG_NAME: `Pages Org ${runId}`,
        E2E_PROJECT_NAME: `Pages Project ${runId}`,
        E2E_PAGES: JSON.stringify(pages),
        E2E_PLAYGROUNDS: JSON.stringify(playgrounds),
        E2E_FLOWS: JSON.stringify(flows),
      },
    },
  );

  if (result.error) {
    throw result.error;
  }

  if (result.status !== 0) {
    throw new Error(
      ['Failed to seed e2e workspace.', result.stdout, result.stderr]
        .filter(Boolean)
        .join('\n'),
    );
  }

  const jsonLine = result.stdout.trim().split('\n').at(-1);
  if (!jsonLine) {
    throw new Error('Seed script did not emit workspace JSON.');
  }

  return JSON.parse(jsonLine) as SeededWorkspace;
}
