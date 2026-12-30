// Frontend JS bundle budget guard for Blackboex.
//
// Builds the production (minified, split) bundle the same way `mix esbuild`
// does — using the mix-managed standalone esbuild binary under _build/ — into a
// temp dir, then enforces size budgets on the first load (the entrypoint plus
// every chunk it statically imports) and on every lazily-loaded chunk. Run via `make lint.bundle` / `npm run bundle:budget`.
//
// Budgets are gzip sizes (what the browser actually downloads). They are
// regression guards, set with headroom above current sizes — bump them
// deliberately when a real feature legitimately grows the bundle.

const { execFileSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const zlib = require("node:zlib");

const KIB = 1024;
const ASSETS_ROOT = path.resolve(__dirname, "..");
const REPO_ROOT = path.resolve(ASSETS_ROOT, "../../..");
const OUTDIR = fs.mkdtempSync(
  path.join(os.tmpdir(), "blackboex-bundle-budget-"),
);
const METAFILE = path.join(OUTDIR, "meta.json");

// Entrypoints built by `config :esbuild`.
const ENTRYPOINTS = ["js/app.js", "js/api_docs.js", "js/embed.js"];

const BUDGETS = {
  // Critical path: each entrypoint + its static imports, must stay lean.
  firstLoadGzip: {
    "app.js": 80 * KIB,
    // Swagger UI, only in the public API documentation page
    "api_docs.js": 480 * KIB,
    // Runs in the sites of other people
    "embed.js": 2 * KIB,
  },
  // Any single lazily-loaded chunk (editors, katex, mermaid diagrams, ...).
  chunkGzip: 320 * KIB,
};

function kib(bytes) {
  return `${(bytes / KIB).toFixed(1)}kb`;
}

function outputLine(message) {
  process.stdout.write(`${message}\n`);
}

function errorLine(message) {
  process.stderr.write(`${message}\n`);
}

function isEntry(filename) {
  return filename in BUDGETS.firstLoadGzip;
}

function gzipSize(file) {
  return zlib.gzipSync(fs.readFileSync(file)).length;
}

// Files the browser must download before the entrypoint can run.
function firstLoadFiles(meta, file, seen = new Set()) {
  if (seen.has(file)) return seen;
  seen.add(file);

  for (const imported of meta.outputs[file].imports) {
    if (imported.kind === "import-statement" && !imported.external) {
      firstLoadFiles(meta, imported.path, seen);
    }
  }

  return seen;
}

// Locate the standalone esbuild binary that `mix esbuild` downloaded, e.g.
// _build/esbuild-darwin-arm64 (local) or _build/esbuild-linux-x64 (CI).
function findEsbuildBinary() {
  if (process.env.ESBUILD_BIN) return process.env.ESBUILD_BIN;

  const buildDir = path.join(REPO_ROOT, "_build");
  const matches = fs
    .readdirSync(buildDir, { withFileTypes: true })
    .filter((entry) => entry.isFile() && entry.name.startsWith("esbuild-"))
    .map((entry) => path.join(buildDir, entry.name));

  if (matches.length === 0) {
    throw new Error(
      "esbuild binary not found under _build/. Run `mix esbuild.install` first.",
    );
  }

  return matches[0];
}

// NODE_PATH must include deps (phoenix js) and the env build dir that holds the
// generated phoenix-colocated/ hooks — mirror `config :esbuild`'s env.
function nodePath() {
  const candidates = ["dev", "test"]
    .map((env) => path.join(REPO_ROOT, "_build", env))
    .filter((dir) => fs.existsSync(path.join(dir, "phoenix-colocated")));

  return [path.join(REPO_ROOT, "deps"), ...candidates].join(path.delimiter);
}

function runEsbuild() {
  execFileSync(
    findEsbuildBinary(),
    [
      ...ENTRYPOINTS,
      "--bundle",
      "--target=es2022",
      "--format=esm",
      "--splitting",
      "--minify",
      "--chunk-names=chunks/[name]-[hash]",
      `--outdir=${OUTDIR}`,
      "--external:/fonts/*",
      "--external:/images/*",
      "--alias:@=.",
      "--log-override:equals-new-object=silent",
      `--metafile=${METAFILE}`,
      "--log-level=warning",
    ],
    {
      cwd: ASSETS_ROOT,
      env: { ...process.env, NODE_PATH: nodePath() },
      stdio: "pipe",
    },
  );
}

function outputRows(meta) {
  return Object.entries(meta.outputs)
    .filter(([file, output]) => output.bytes > 0 && file.endsWith(".js"))
    .map(([file, output]) => {
      const filename = path.basename(file);
      const bytes = output.bytes;
      const entry = isEntry(filename);
      const gzipBytes = entry
        ? [...firstLoadFiles(meta, file)].reduce(
            (total, loaded) => total + gzipSize(loaded),
            0,
          )
        : gzipSize(file);
      const budget = entry
        ? BUDGETS.firstLoadGzip[filename]
        : BUDGETS.chunkGzip;

      return {
        filename,
        bytes,
        gzipBytes,
        budget,
        entry,
        overBudget: gzipBytes > budget,
      };
    })
    .sort((a, b) => b.gzipBytes - a.gzipBytes);
}

function checkBudget(rows) {
  const failures = [];

  for (const entryFile of Object.keys(BUDGETS.firstLoadGzip)) {
    if (!rows.some((row) => row.filename === entryFile)) {
      failures.push(`${entryFile} was not emitted by esbuild`);
    }
  }

  for (const row of rows) {
    if (row.overBudget) {
      const kind = row.entry ? "first load" : "chunk";
      failures.push(
        `${row.filename} (${kind}) gzip is ${kib(row.gzipBytes)} over budget ${kib(row.budget)}`,
      );
    }
  }

  return failures;
}

// Other sites load it with a plain <script>, where an import is a syntax error.
function checkClassicScript(meta) {
  const [, output] = Object.entries(meta.outputs).find(
    ([file]) => path.basename(file) === "embed.js",
  );
  return output.imports.length || output.exports.length
    ? ["embed.js must not import or export anything"]
    : [];
}

function main() {
  try {
    runEsbuild();

    const meta = JSON.parse(fs.readFileSync(METAFILE, "utf8"));
    const rows = outputRows(meta);
    const failures = [...checkBudget(rows), ...checkClassicScript(meta)];

    outputLine("Bundle budget report (gzip):");
    for (const row of rows.slice(0, 12)) {
      const tag = row.entry ? " [first load]" : "";
      outputLine(
        `  ${row.filename}: ${kib(row.gzipBytes)} gzip, ${kib(row.bytes)} raw${tag}`,
      );
    }

    if (failures.length > 0) {
      errorLine("Bundle budget failed:");
      for (const failure of failures) errorLine(`  - ${failure}`);
      process.exitCode = 1;
    } else {
      outputLine("Bundle budget passed.");
    }
  } finally {
    if (!process.env.KEEP_BUNDLE_BUDGET_OUTPUT) {
      fs.rmSync(OUTDIR, { recursive: true, force: true });
    }
  }
}

main();
