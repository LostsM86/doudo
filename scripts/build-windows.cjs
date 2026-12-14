const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs/promises');
const path = require('node:path');
const project = require('../package.json');

const root = path.resolve(__dirname, '..');
const dist = path.join(root, 'dist');
const machine = { x64: 0x8664, arm64: 0xaa64 };

async function build() {
  const arch = process.argv[2] || 'x64';
  if (!Object.hasOwn(machine, arch) || process.argv.length > 3) {
    throw new Error('Usage: npm run build:windows -- [x64|arm64]');
  }
  const { packager } = await import('@electron/packager');
  const name = project.productName;
  await fs.mkdir(dist, { recursive: true });
  const stage = await fs.mkdtemp(path.join(dist, '.win-build-'));
  try {
    const source = path.join(stage, 'source');
    await fs.cp(path.join(root, 'apps/windows'), source, { recursive: true });
    await fs.cp(path.join(root, 'apps/shared/web'), path.join(source, 'web'), { recursive: true });
    await fs.copyFile(path.join(root, 'design/app-icon.png'), path.join(source, 'app-icon.png'));
    await fs.writeFile(path.join(source, 'package.json'), JSON.stringify({
      name: project.name, productName: name, version: project.version, main: 'main.cjs',
    }));

    const [packaged] = await packager({
      dir: source, out: path.join(stage, 'package'), name, platform: 'win32', arch,
      electronVersion: project.devDependencies.electron, asar: true, prune: false,
      win32metadata: { ProductName: '任务喵', FileDescription: project.description },
    });
    const executable = await fs.readFile(path.join(packaged, `${name}.exe`));
    const peOffset = executable.readUInt32LE(0x3c);
    assert.equal(executable.toString('ascii', peOffset, peOffset + 4), 'PE\0\0');
    assert.equal(executable.readUInt16LE(peOffset + 4), machine[arch]);
    assert.ok((await fs.stat(path.join(packaged, 'resources/app.asar'))).size > 0);

    const zipName = `${name}-windows-${arch}.zip`;
    const zip = path.join(stage, zipName);
    if (process.platform === 'win32') {
      execFileSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command',
        "Compress-Archive -LiteralPath $env:DOUDO_PACKAGE_DIR -DestinationPath $env:DOUDO_PACKAGE_ZIP -ErrorAction Stop"], {
        env: { ...process.env, DOUDO_PACKAGE_DIR: packaged, DOUDO_PACKAGE_ZIP: zip }, stdio: 'inherit',
      });
    } else {
      execFileSync('zip', ['-q', '-r', zip, path.basename(packaged)], { cwd: path.dirname(packaged), stdio: 'inherit' });
    }
    const output = path.join(dist, zipName);
    await fs.rename(zip, output);
    console.log(`PASS: ${arch} PE + app.asar; built ${output}`);
  } finally {
    await fs.rm(stage, { recursive: true, force: true });
  }
}

build().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
