const env = require('../config/env');
const { query } = require('../config/db');

/**
 * Verifies a Supabase Auth access token directly against Supabase `/auth/v1/user`
 * AND confirms `role = 'admin'` in `public.user_roles`.
 */
async function requireSupabaseAdmin(req, res, next) {
  try {
    const authHeader = req.get('authorization') || '';
    if (!authHeader.startsWith('Bearer ')) {
      return res.status(401).json({
        success: false,
        message: 'Admin authentication token required.',
      });
    }

    const accessToken = authHeader.slice(7).trim();
    if (!accessToken) {
      return res.status(401).json({
        success: false,
        message: 'Empty admin authentication token.',
      });
    }

    const supaRes = await fetch(
      `${env.supabaseUrl.replace(/\/$/, '')}/auth/v1/user`,
      {
        method: 'GET',
        headers: {
          Authorization: `Bearer ${accessToken}`,
          apikey: env.supabaseAnonKey,
        },
      }
    );

    if (!supaRes.ok) {
      return res.status(401).json({
        success: false,
        message: 'Invalid or expired admin session. Please sign in again.',
      });
    }

    const userData = await supaRes.json().catch(() => ({}));
    if (!userData || !userData.id) {
      return res.status(401).json({
        success: false,
        message: 'Could not verify admin identity.',
      });
    }

    const roleRes = await query(
      `SELECT role FROM public.user_roles WHERE user_id = $1 AND role = 'admin' LIMIT 1`,
      [userData.id]
    );

    if (roleRes.rowCount === 0) {
      return res.status(403).json({
        success: false,
        message: 'Forbidden: Admin access required.',
      });
    }

    req.adminUser = {
      id: userData.id,
      email: userData.email || null,
    };
    return next();
  } catch (err) {
    return next(err);
  }
}

module.exports = { requireSupabaseAdmin };
