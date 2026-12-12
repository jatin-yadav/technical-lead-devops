const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');

const root = process.env.CRM_ROOT || '/opt/correm/crm';
const release = fs.realpathSync(path.join(root, 'current'));

// Each new PM2 worker opens one concrete release directory for its entire lifetime.
process.loadEnvFile(path.join(root, 'shared', 'app.env'));
process.env.NODE_ENV = 'production';
process.env.HOST = '127.0.0.1';
process.env.PORT = '4000';
process.env.RELEASE_SHA = fs.readFileSync(path.join(release, '.release-sha'), 'utf8').trim();
process.chdir(release);

import(pathToFileURL(path.join(release, 'server.js')).href).catch((error) => {
  console.error('CRM failed to start.', error.code || error.name);
  process.exit(1);
});
