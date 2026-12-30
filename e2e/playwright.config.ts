import { defineConfig, devices } from '@playwright/test';

// Local browser regression suite. The server runs at MIX_ENV=e2e on port 4003
// with a dedicated blackboex_e2e database configured in config/e2e.exs.
export default defineConfig({
  testDir: './tests',
  fullyParallel: false,
  // Each file makes its own organization, so they do not see each other
  workers: process.env.CI ? 2 : 4,
  forbidOnly: !!process.env.CI,
  retries: 0,
  reporter: [['list'], ['html', { open: 'never' }]],
  use: {
    baseURL: 'http://localhost:4003',
    trace: 'retain-on-failure',
    screenshot: 'only-on-failure',
    video: 'retain-on-failure',
    actionTimeout: 10_000,
    navigationTimeout: 30_000,
  },
  projects: [
    {
      name: 'chromium',
      use: {
        ...devices['Desktop Chrome'],
        launchOptions: {
          slowMo: Number(process.env.SLOW_MO) || 0,
        },
      },
    },
  ],
  webServer: {
    command: 'cd .. && PORT=4003 MIX_ENV=e2e mix phx.server',
    url: 'http://localhost:4003/health/startup',
    reuseExistingServer: false,
    timeout: 180_000,
    stdout: 'pipe',
    stderr: 'pipe',
  },
});
