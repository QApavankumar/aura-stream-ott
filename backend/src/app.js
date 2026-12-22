const express = require('express');
const cors = require('cors');
const helmet = require('helmet');
const env = require('./config/env');
const authRoutes = require('./routes/authRoutes');
const userRoutes = require('./routes/userRoutes');
const viewerRoutes = require('./routes/viewerRoutes');
const paymentRoutes = require('./routes/paymentRoutes');
const muxRoutes = require('./routes/muxRoutes');

const app = express();

app.set('trust proxy', 1);
app.use(helmet());

const origins = env.corsOrigin
  .split(',')
  .map((o) => o.trim())
  .filter(Boolean);

app.use(
  cors({
    origin: (requestOrigin, callback) => {
      // Allow requests with no Origin header (mobile apps, curl, server-to-server)
      if (!requestOrigin) return callback(null, true);
      if (origins.includes('*') || origins.includes(requestOrigin)) {
        return callback(null, true);
      }
      // Always allow any localhost / 127.0.0.1 port in development (Flutter Chrome uses random ports)
      if (/^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/i.test(requestOrigin)) {
        return callback(null, true);
      }
      // Allow Vercel HTTPS preview and production deployments
      if (/^https:\/\/[a-z0-9-]+\.vercel\.app$/i.test(requestOrigin)) {
        return callback(null, true);
      }
      return callback(new Error(`CORS blocked origin: ${requestOrigin}`));
    },
    credentials: true,
  })
);
app.use(
  express.json({
    limit: '64kb',
    verify: (req, _res, buf) => {
      if (
        req.originalUrl &&
        (req.originalUrl.startsWith('/api/payments/razorpay/webhook') ||
          req.originalUrl.startsWith('/api/video/mux/webhook'))
      ) {
        req.rawBody = buf.toString('utf8');
      }
    },
  })
);

app.get('/health', (_req, res) => {
  res.status(200).json({ success: true, status: 'ok', service: 'aura-stream-auth' });
});

app.use('/api/auth', authRoutes);
app.use('/api/users', userRoutes);
app.use('/api/viewer', viewerRoutes);
app.use('/api/payments', paymentRoutes);
app.use('/api/video/mux', muxRoutes);

app.use((_req, res) => {
  res.status(404).json({ success: false, message: 'Endpoint not found.' });
});

// Centralized error handler (never leaks secrets or stack traces in prod)
app.use((err, _req, res, _next) => {
  console.error('[api-error]', err.message);
  res.status(err.status || 500).json({
    success: false,
    message:
      env.nodeEnv === 'production'
        ? 'An internal server error occurred.'
        : err.message,
  });
});

module.exports = app;
