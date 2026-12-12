const path = require('node:path');

const root = process.env.CRM_ROOT || '/opt/correm/crm';

module.exports = {
  apps: [{
    name: 'correm-crm',
    script: path.join(root, 'ops', 'start-release.cjs'),
    cwd: root,
    exec_mode: 'cluster',
    instances: 2,
    wait_ready: true,
    listen_timeout: 15000,
    kill_timeout: 10000,
    max_memory_restart: '384M',
    env: { CRM_ROOT: root, NODE_ENV: 'production' },
  }],
};
