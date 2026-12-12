const { createApp } = require('./app');

const host = process.env.HOST || '127.0.0.1';
const port = Number(process.env.PORT || 4000);
const release = process.env.RELEASE_SHA || 'local';

const server = createApp(release).listen(port, host, () => {
  console.log('CRM demo listening on %s:%d', host, server.address().port);
  process.send?.('ready');
});

function shutdown() {
  server.close(error => {
    if (error) {
      console.error('HTTP shutdown failed:', error.message);
      process.exitCode = 1;
    }
    if (process.connected) {
      process.disconnect();
    }
  });
}

process.once('SIGINT', shutdown);
process.once('SIGTERM', shutdown);
