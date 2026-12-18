const env = require('./config/env');
const { ensureViewerSyncSchema } = require('./config/ensureSchema');
const app = require('./app');

ensureViewerSyncSchema().finally(() => {
  app.listen(env.port, () => {
    console.log(`[aura-auth] Server running on port ${env.port} (${env.nodeEnv})`);
  });
});
