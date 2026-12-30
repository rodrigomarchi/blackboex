import { spawnSync } from "node:child_process";
import { basename, resolve } from "node:path";

export type Webhook = { path: string; secret: string };

export type SeededFlow = {
  id: string;
  name: string;
  slug: string;
  description: string | null;
  status: string;
  webhook: Webhook;
};

export type SeededProject = {
  key: string | null;
  id: string;
  name: string;
  slug: string;
  description: string | null;
  pages: [];
  playgrounds: [];
  flows: SeededFlow[];
  envVars: [];
};

export type SeededWorkspace = {
  email: string;
  password: string;
  org: { id: string; name: string; slug: string };
  project: SeededProject;
};

const repoRoot =
  basename(process.cwd()) === "e2e"
    ? resolve(process.cwd(), "..")
    : process.cwd();

/** With `samples`, the project has the guide and all the examples, as in a new installation. */
export function seedWorkspace({ samples = false } = {}): SeededWorkspace {
  const runId = `${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
  const password = "test-password-123";

  const result = spawnSync(
    "mix",
    ["run", "--no-start", "e2e/support/seed_workspace.exs"],
    {
      cwd: repoRoot,
      encoding: "utf8",
      env: {
        ...process.env,
        LOG_LEVEL: "warning",
        MIX_ENV: "e2e",
        E2E_USER_EMAIL: `pages-${runId}@example.com`,
        E2E_USER_PASSWORD: password,
        E2E_SAMPLES: String(samples),
        E2E_ORG_NAME: `Pages Org ${runId}`,
        E2E_PROJECT_NAME: `Pages Project ${runId}`,
      },
    },
  );

  if (result.error) {
    throw result.error;
  }

  if (result.status !== 0) {
    throw new Error(
      ["Failed to seed e2e workspace.", result.stdout, result.stderr]
        .filter(Boolean)
        .join("\n"),
    );
  }

  const jsonLine = result.stdout.trim().split("\n").at(-1);
  if (!jsonLine) {
    throw new Error("Seed script did not emit workspace JSON.");
  }

  return JSON.parse(jsonLine) as SeededWorkspace;
}
