const env = require('./config/env');
const app = require('./app');

app.listen(env.port, () => {
  console.log(`[aura-auth] Server running on port ${env.port} (${env.nodeEnv})`);
});
