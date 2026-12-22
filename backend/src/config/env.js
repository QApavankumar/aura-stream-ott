require('dotenv').config();

const env = {
  port: parseInt(process.env.PORT || '4000', 10),
  nodeEnv: process.env.NODE_ENV || 'development',
  appName: process.env.APP_NAME || 'Aura Stream',
  corsOrigin: process.env.CORS_ORIGIN || '*',

  databaseUrl: process.env.DATABASE_URL || '',
  databaseSsl: process.env.DATABASE_SSL !== 'false',

  jwtAccessSecret:
    process.env.JWT_ACCESS_SECRET || 'dev-only-jwt-access-secret-change-in-prod',
  jwtResetSecret:
    process.env.JWT_RESET_SECRET || 'dev-only-jwt-reset-secret-change-in-prod',
  otpHmacSecret:
    process.env.OTP_HMAC_SECRET || 'dev-only-otp-hmac-secret-change-in-prod',
  refreshTokenHmacSecret:
    process.env.REFRESH_TOKEN_HMAC_SECRET ||
    'dev-only-refresh-hmac-secret-change-in-prod',

  accessTokenExpiresIn: process.env.ACCESS_TOKEN_EXPIRES_IN || '15m',
  refreshTokenDays: parseInt(process.env.REFRESH_TOKEN_DAYS || '30', 10),
  otpExpiryMinutes: parseInt(process.env.OTP_EXPIRY_MINUTES || '5', 10),
  otpResendCooldownSeconds: parseInt(
    process.env.OTP_RESEND_COOLDOWN_SECONDS || '60',
    10
  ),
  otpMaxAttempts: parseInt(process.env.OTP_MAX_ATTEMPTS || '5', 10),

  smtpHost: process.env.SMTP_HOST || 'smtp.gmail.com',
  smtpPort: parseInt(process.env.SMTP_PORT || '465', 10),
  smtpSecure: process.env.SMTP_SECURE !== 'false',
  smtpUser: process.env.SMTP_USER || '',
  smtpPass: process.env.SMTP_PASS || '',
  smtpFrom: process.env.SMTP_FROM || process.env.SMTP_USER || 'no-reply@aurastream.tv',

  // Optional HTTPS email APIs (recommended for cloud hosts like Render Free that block/throttle SMTP ports)
  resendApiKey: process.env.RESEND_API_KEY || '',
  brevoApiKey: process.env.BREVO_API_KEY || '',

  // Razorpay Payment Gateway (server-side only — secret must NEVER reach Flutter/web client)
  razorpayKeyId: process.env.RAZORPAY_KEY_ID || '',
  razorpayKeySecret: process.env.RAZORPAY_KEY_SECRET || '',
  razorpayWebhookSecret: process.env.RAZORPAY_WEBHOOK_SECRET || '',

  // Mux Video Cloud (Direct Upload & Auto HLS — server-side only!)
  muxTokenId: process.env.MUX_TOKEN_ID || '',
  muxTokenSecret: process.env.MUX_TOKEN_SECRET || '',
  muxWebhookSecret: process.env.MUX_WEBHOOK_SECRET || '',

  // Public Supabase Auth verification settings (used only to verify Admin Portal bearer tokens)
  supabaseUrl:
    process.env.SUPABASE_URL || 'https://dpivpsnsumkzddhstvfm.supabase.co',
  supabaseAnonKey:
    process.env.SUPABASE_ANON_KEY ||
    'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImRwaXZwc25zdW1remRkaHN0dmZtIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTQ5ODYyMzAsImV4cCI6MjExMDU2MjIzMH0.cZhZff-N0nTujYga8AWaq4hj7RfZRvyKQdsunkWD4Ac',
};

module.exports = env;
