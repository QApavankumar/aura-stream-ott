const { query } = require('../config/db');
const { verifyAccessToken } = require('../utils/crypto');

async function requireAuth(req, res, next) {
  try {
    const authHeader = req.headers.authorization || '';
    const match = authHeader.match(/^Bearer\s+(.+)$/i);
    if (!match) {
      return res.status(401).json({
        success: false,
        message: 'Authentication required.',
      });
    }

    let payload;
    try {
      payload = verifyAccessToken(match[1]);
    } catch {
      return res.status(401).json({
        success: false,
        code: 'TOKEN_EXPIRED_OR_INVALID',
        message: 'Access token is invalid or expired.',
      });
    }

    const userRes = await query(
      `SELECT id, full_name, username, email, is_email_verified, account_status,
              COALESCE(session_version, 0) AS session_version, created_at, updated_at
       FROM public.users
       WHERE id = $1`,
      [payload.sub]
    );

    if (userRes.rowCount === 0) {
      return res.status(401).json({
        success: false,
        message: 'User account not found.',
      });
    }

    const user = userRes.rows[0];
    if (Number(payload.sv || 0) !== Number(user.session_version || 0)) {
      return res.status(401).json({
        success: false,
        code: 'SESSION_REVOKED',
        message: 'Your session was signed out from another device. Please sign in again.',
      });
    }
    if (!user.is_email_verified) {
      return res.status(403).json({
        success: false,
        code: 'EMAIL_NOT_VERIFIED',
        message: 'Email address must be verified before accessing this resource.',
      });
    }

    if (user.account_status !== 'active') {
      return res.status(403).json({
        success: false,
        code: 'ACCOUNT_DISABLED',
        message: 'This account has been blocked or deactivated.',
      });
    }

    req.user = user;
    next();
  } catch (err) {
    next(err);
  }
}

module.exports = { requireAuth };
