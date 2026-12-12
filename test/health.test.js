const assert = require('node:assert/strict');
const { once } = require('node:events');
const test = require('node:test');
const { createApp } = require('../app');

test('health returns the expected release and prevents cached responses', async t => {
  const release = 'release-under-test';
  const server = createApp(release).listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => new Promise(resolve => server.close(resolve)));

  const base = 'http://127.0.0.1:' + server.address().port;
  const response = await fetch(base + '/health');
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('cache-control'), 'no-store');
  assert.deepEqual(await response.json(), { status: 'ok', release });

  const home = await fetch(base + '/');
  assert.equal(home.status, 200);
  assert.equal(await home.text(), 'CRM deployment demo');
});
