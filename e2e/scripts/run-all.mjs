import { spawnSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const scriptDir = dirname(fileURLToPath(import.meta.url));
const e2eRoot = dirname(scriptDir);
const { headed, passthrough } = parseArgs(process.argv.slice(2));

const playwrightBin = join(
  e2eRoot,
  'node_modules',
  '.bin',
  process.platform === 'win32' ? 'playwright.cmd' : 'playwright',
);

if (!existsSync(playwrightBin)) {
  console.error('Playwright is not installed. Run `make e2e.browser.install` first.');
  process.exit(1);
}

runPlaywright(['test', ...headedArgs(), '--grep', '@feature:onboarding', ...passthrough]);
runPlaywright([
  'test',
  ...headedArgs(),
  '--grep-invert',
  '@feature:onboarding',
  ...passthrough,
]);

function parseArgs(argv) {
  const separatorIndex = argv.indexOf('--');
  const ownArgs = separatorIndex === -1 ? argv : argv.slice(0, separatorIndex);
  const passthrough = separatorIndex === -1 ? [] : argv.slice(separatorIndex + 1);

  let headed = false;

  for (const arg of ownArgs) {
    if (arg === '--headed') {
      headed = true;
    } else {
      passthrough.push(arg);
    }
  }

  return { headed, passthrough };
}

function headedArgs() {
  return headed ? ['--headed'] : [];
}

function runPlaywright(args) {
  const result = spawnSync(playwrightBin, args, {
    cwd: e2eRoot,
    env: process.env,
    stdio: 'inherit',
  });

  if ((result.status ?? 1) !== 0) {
    process.exit(result.status ?? 1);
  }
}
