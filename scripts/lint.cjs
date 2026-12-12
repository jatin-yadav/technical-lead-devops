const { spawnSync } = require('node:child_process');
const { readFileSync } = require('node:fs');

const files = [
  'app.js',
  'server.js',
  'ops/ecosystem.config.cjs',
  'ops/start-release.cjs',
  'scripts/lint.cjs',
  'test/health.test.js',
];

for (const file of files) {
  const syntax = spawnSync(process.execPath, ['--check', file], { stdio: 'inherit' });
  if (syntax.error || syntax.status !== 0) {
    process.exitCode = 1;
  }
  const source = readFileSync(file, 'utf8');
  if (/[ \t]+(?=\r?$)/m.test(source) || !source.endsWith('\n')) {
    console.error('%s has trailing whitespace or a missing final newline.', file);
    process.exitCode = 1;
  }
}
