// Run the Windows shell against disposable data and a real Electron renderer.
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const userData = fs.mkdtempSync(path.join(os.tmpdir(), 'pettodo-check-'));
try {
  const result = spawnSync(require('electron'), [path.join(__dirname, 'desktop-smoke.cjs'), userData], {
    stdio: 'inherit', timeout: 60_000,
  });
  if (result.error) throw result.error;
  process.exitCode = result.status ?? 1;
} finally {
  fs.rmSync(userData, { recursive: true, force: true, maxRetries: 3 });
}
