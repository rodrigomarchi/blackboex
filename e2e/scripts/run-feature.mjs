import { spawnSync } from 'node:child_process';
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

const featureTagPattern = /@feature:([a-z0-9-]+)/g;
const scriptDir = dirname(fileURLToPath(import.meta.url));
const e2eRoot = dirname(scriptDir);
const testsDir = join(e2eRoot, 'tests');

const { feature, headed, ui, list, passthrough } = parseArgs(process.argv.slice(2));
const features = discoverFeatures(testsDir);

if (list) {
  printFeatures(features, (message) => console.log(message));
  process.exit(0);
}

if (!feature) {
  printUsage(features);
  process.exit(1);
}

const normalizedFeature = normalizeFeature(feature);

if (!features.has(normalizedFeature)) {
  console.error(`Unknown E2E feature: ${feature}`);
  printFeatures(features);
  process.exit(1);
}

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

const args = ['test'];

if (ui) args.push('--ui');
if (headed) args.push('--headed');

args.push('--grep', `@feature:${normalizedFeature}`, ...passthrough);

const result = spawnSync(playwrightBin, args, {
  cwd: e2eRoot,
  env: process.env,
  stdio: 'inherit',
});

process.exit(result.status ?? 1);

function parseArgs(argv) {
  const separatorIndex = argv.indexOf('--');
  const ownArgs = separatorIndex === -1 ? argv : argv.slice(0, separatorIndex);
  const passthrough = separatorIndex === -1 ? [] : argv.slice(separatorIndex + 1);

  let feature = null;
  let headed = false;
  let ui = false;
  let list = false;

  for (const arg of ownArgs) {
    if (arg === '--headed') {
      headed = true;
    } else if (arg === '--ui') {
      ui = true;
    } else if (arg === '--list') {
      list = true;
    } else if (!feature) {
      feature = arg;
    } else {
      passthrough.push(arg);
    }
  }

  return { feature, headed, ui, list, passthrough };
}

function normalizeFeature(value) {
  return value.replace(/^@feature:/, '').trim();
}

function discoverFeatures(path) {
  const features = new Set();

  for (const file of listSpecFiles(path)) {
    const content = readFileSync(file, 'utf8');

    for (const match of content.matchAll(featureTagPattern)) {
      features.add(match[1]);
    }
  }

  return features;
}

function listSpecFiles(path) {
  const entries = readdirSync(path, { withFileTypes: true });
  const files = [];

  for (const entry of entries) {
    const fullPath = join(path, entry.name);

    if (entry.isDirectory()) {
      files.push(...listSpecFiles(fullPath));
    } else if (entry.isFile() && entry.name.endsWith('.spec.ts')) {
      files.push(fullPath);
    }
  }

  return files;
}

function printUsage(features) {
  console.error('Usage: npm run test:feature -- <feature>');
  console.error('       npm run test:feature:headed -- <feature>');
  console.error('       npm run test:feature -- --list');
  printFeatures(features);
}

function printFeatures(features, write = console.error) {
  const names = [...features].sort();

  if (names.length === 0) {
    write(`No @feature tags found under ${relative(process.cwd(), testsDir)}.`);
    return;
  }

  write(`Available E2E features: ${names.join(', ')}`);
}
