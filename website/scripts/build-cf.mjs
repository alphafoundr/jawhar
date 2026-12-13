import { existsSync, renameSync, rmSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const websiteDir = path.resolve(__dirname, '..');
const apiDir = path.join(websiteDir, 'app', 'api');
const backupDir = path.join(websiteDir, '.cf-export-api-backup');
const nextTypesDir = path.join(websiteDir, '.next', 'types');

if (existsSync(backupDir)) {
  if (existsSync(apiDir)) {
    throw new Error(
      `Both ${apiDir} and ${backupDir} exist. Resolve the leftover backup before running build:cf.`
    );
  }
  // Recover from an interrupted prior run before proceeding.
  renameSync(backupDir, apiDir);
}

let movedApi = false;
function restoreApi() {
  if (movedApi && existsSync(backupDir) && !existsSync(apiDir)) {
    renameSync(backupDir, apiDir);
    movedApi = false;
  }
}

for (const signal of ['SIGINT', 'SIGTERM']) {
  process.on(signal, () => {
    restoreApi();
    process.exit(130);
  });
}

let exitCode = 0;
try {
  // Next.js static export (`output: 'export'`) rejects dynamic API route handlers.
  // In production on Cloudflare Workers, /api/proxy is served by worker/index.js.
  // Move app/api aside for the duration of the static export while keeping it in place
  // for `npm run dev` and standalone builds.
  if (existsSync(apiDir)) {
    renameSync(apiDir, backupDir);
    movedApi = true;
  }

  // Clear stale generated Next types that may reference app/api from a prior non-export build.
  if (existsSync(nextTypesDir)) {
    rmSync(nextTypesDir, { recursive: true, force: true });
  }

  const nextBin = path.join(websiteDir, 'node_modules', 'next', 'dist', 'bin', 'next');
  const result = spawnSync(process.execPath, [nextBin, 'build'], {
    cwd: websiteDir,
    stdio: 'inherit',
    env: {
      ...process.env,
      NEXT_EXPORT: '1',
    },
  });

  if (result.error) {
    throw result.error;
  }
  exitCode = result.status ?? 1;
} finally {
  restoreApi();
}

process.exit(exitCode);
