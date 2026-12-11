const rateLimit = require('express-rate-limit');

function makeLimiter({ windowMs, max, message, keyExtractor }) {
  return rateLimit({
    windowMs,
    max,
    standardHeaders: true,
    legacyHeaders: false,
    keyGenerator: (req) => {
      const ip = req.ip || 'unknown';
      const accountKey = keyExtractor ? keyExtractor(req) : '';
      return accountKey ? `${ip}:${String(accountKey).toLowerCase()}` : ip;
    },
    message: {
      success: false,
      code: 'RATE_LIMIT_EXCEEDED',
      message,
    },
  });
}

const loginLimiter = makeLimiter({
  windowMs: 15 * 60 * 1000,
  max: 15,
  keyExtractor: (req) => req.body?.identifier || req.body?.email || '',
  message: 'Too many login attempts. Please try again in 15 minutes.',
});

const signupLimiter = makeLimiter({
  windowMs: 15 * 60 * 1000,
  max: 10,
  keyExtractor: (req) => req.body?.email || '',
  message: 'Too many signup requests. Please try again later.',
});

const otpVerifyLimiter = makeLimiter({
  windowMs: 15 * 60 * 1000,
  max: 15,
  keyExtractor: (req) => req.body?.email || '',
  message: 'Too many OTP verification attempts. Please wait before retrying.',
});

const forgotPasswordLimiter = makeLimiter({
  windowMs: 15 * 60 * 1000,
  max: 10,
  keyExtractor: (req) => req.body?.email || '',
  message: 'Too many password reset requests. Please try again later.',
});

module.exports = {
  loginLimiter,
  signupLimiter,
  otpVerifyLimiter,
  forgotPasswordLimiter,
};
