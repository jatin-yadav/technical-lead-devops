const express = require('express');

function createApp(release = 'local') {
  const app = express();
  app.disable('x-powered-by');

  app.get('/', (_request, response) => {
    response.type('text/plain').send('CRM deployment demo');
  });

  app.get('/health', (_request, response) => {
    response.set('Cache-Control', 'no-store');
    response.json({ status: 'ok', release });
  });

  return app;
}

module.exports = { createApp };
