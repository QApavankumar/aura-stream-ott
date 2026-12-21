const crypto = require('crypto');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const env = require('../config/env');

const BCRYPT_ROUNDS = 12;

async function hashPassword(plainPassword) {
  return bcrypt.hash(plainPassword, BCRYPT_ROUNDS);
}

async function verifyPassword(plainPassword, passwordHash) {
  if (!plainPassword || !passwordHash) return false;
  return bcrypt.compare(plainPassword, passwordHash);
}

/**
 * Cryptographically secure 6-digit OTP generator (100000 - 999999).
 */
function generateNumericOtp() {
  return String(crypto.randomInt(100000, 1000000));
}

function hashOtp(email, purpose, otp) {
  const normalized = `${String(email).trim().toLowerCase()}:${purpose}:${String(otp).trim()}`;
  return crypto
    .createHmac('sha256', env.otpHmacSecret)
    .update(normalized)
    .digest('hex');
}

function verifyOtpHash(email, purpose, otp, storedHash) {
  const candidate = hashOtp(email, purpose, otp);
  const a = Buffer.from(candidate, 'hex');
  const b = Buffer.from(String(storedHash || ''), 'hex');
  if (a.length !== b.length) return false;
  return crypto.timingSafeEqual(a, b);
}

function generateRefreshToken() {
  return crypto.randomBytes(48).toString('base64url');
}

function hashRefreshToken(token) {
  return crypto
    .createHmac('sha256', env.refreshTokenHmacSecret)
    .update(String(token))
    .digest('hex');
}

function signAccessToken(user) {
  return jwt.sign(
    {
      sub: user.id,
      email: user.email,
      username: user.username,
      sv: Number(user.session_version || 0),
      type: 'access',
    },
    env.jwtAccessSecret,
    { expiresIn: env.accessTokenExpiresIn }
  );
}

function verifyAccessToken(token) {
  const payload = jwt.verify(token, env.jwtAccessSecret);
  if (payload.type !== 'access') {
    throw new Error('Invalid access token type');
  }
  return payload;
}

function signPasswordResetToken({ email, otpId }) {
  return jwt.sign(
    {
      email: email.trim().toLowerCase(),
      otpId,
      type: 'password_reset',
    },
    env.jwtResetSecret,
    { expiresIn: '5m' }
  );
}

function verifyPasswordResetToken(token) {
  const payload = jwt.verify(token, env.jwtResetSecret);
  if (payload.type !== 'password_reset') {
    throw new Error('Invalid reset token type');
  }
  return payload;
}

module.exports = {
  hashPassword,
  verifyPassword,
  generateNumericOtp,
  hashOtp,
  verifyOtpHash,
  generateRefreshToken,
  hashRefreshToken,
  signAccessToken,
  verifyAccessToken,
  signPasswordResetToken,
  verifyPasswordResetToken,
};
