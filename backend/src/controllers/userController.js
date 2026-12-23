const { query, withTransaction } = require('../config/db');
const { hashPassword, verifyPassword } = require('../utils/crypto');
const {
  validateFullName,
  validateUsername,
  validatePasswordStrength,
} = require('../utils/validators');

async function getProfile(req, res, next) {
  try {
    return res.status(200).json({
      success: true,
      data: {
        user: {
          id: req.user.id,
          fullName: req.user.full_name,
          username: req.user.username,
          email: req.user.email,
          isEmailVerified: req.user.is_email_verified,
          accountStatus: req.user.account_status,
          createdAt: req.user.created_at,
          updatedAt: req.user.updated_at,
        },
      },
    });
  } catch (err) {
    next(err);
  }
}

async function updateProfile(req, res, next) {
  try {
    const fullNameCheck = validateFullName(req.body?.fullName);
    if (!fullNameCheck.valid) {
      return res.status(400).json({ success: false, message: fullNameCheck.message });
    }

    const usernameCheck = validateUsername(req.body?.username);
    if (!usernameCheck.valid) {
      return res.status(400).json({ success: false, message: usernameCheck.message });
    }

    const conflict = await query(
      `SELECT id FROM public.users WHERE LOWER(username) = LOWER($1) AND id <> $2`,
      [usernameCheck.value, req.user.id]
    );
    if (conflict.rowCount > 0) {
      return res.status(409).json({
        success: false,
        message: 'This username is already taken.',
      });
    }

    const updated = await query(
      `UPDATE public.users
       SET full_name = $1, username = $2
       WHERE id = $3
       RETURNING id, full_name, username, email, is_email_verified, account_status, created_at, updated_at`,
      [fullNameCheck.value, usernameCheck.value, req.user.id]
    );

    const row = updated.rows[0];
    return res.status(200).json({
      success: true,
      message: 'Profile updated successfully.',
      data: {
        user: {
          id: row.id,
          fullName: row.full_name,
          username: row.username,
          email: row.email,
          isEmailVerified: row.is_email_verified,
          accountStatus: row.account_status,
          createdAt: row.created_at,
          updatedAt: row.updated_at,
        },
      },
    });
  } catch (err) {
    next(err);
  }
}

async function changePassword(req, res, next) {
  try {
    const currentPassword = String(req.body?.currentPassword || '');
    const newPasswordCheck = validatePasswordStrength(req.body?.newPassword);

    if (!currentPassword) {
      return res.status(400).json({
        success: false,
        message: 'Current password is required.',
      });
    }

    if (!newPasswordCheck.valid) {
      return res.status(400).json({
        success: false,
        message: newPasswordCheck.message,
      });
    }

    if (
      String(req.body?.newPassword) !== String(req.body?.confirmPassword || '')
    ) {
      return res.status(400).json({
        success: false,
        message: 'New password and confirm password do not match.',
      });
    }

    const userRow = await query(
      `SELECT password_hash FROM public.users WHERE id = $1`,
      [req.user.id]
    );

    const valid = await verifyPassword(
      currentPassword,
      userRow.rows[0]?.password_hash
    );
    if (!valid) {
      return res.status(401).json({
        success: false,
        message: 'Current password is incorrect.',
      });
    }

    const newHash = await hashPassword(newPasswordCheck.value);
    await query(`UPDATE public.users SET password_hash = $1 WHERE id = $2`, [
      newHash,
      req.user.id,
    ]);

    return res.status(200).json({
      success: true,
      message: 'Password changed successfully.',
    });
  } catch (err) {
    next(err);
  }
}

async function deleteAccount(req, res, next) {
  try {
    const password = String(req.body?.password || '');
    if (!password) {
      return res.status(400).json({
        success: false,
        message: 'Please enter your current password to delete your account.',
      });
    }

    const result = await withTransaction(async (client) => {
      const userRes = await client.query(
        `SELECT id, email, password_hash FROM public.users WHERE id = $1 FOR UPDATE`,
        [req.user.id]
      );
      if (userRes.rowCount === 0) {
        return { status: 404, message: 'Account not found.' };
      }

      const user = userRes.rows[0];
      const valid = await verifyPassword(password, user.password_hash);
      if (!valid) {
        return { status: 401, message: 'Incorrect password. Account was not deleted.' };
      }

      await client.query(
        `DELETE FROM public.email_otps WHERE LOWER(email) = LOWER($1)`,
        [user.email]
      );
      await client.query(
        `DELETE FROM public.pending_signups WHERE LOWER(email) = LOWER($1)`,
        [user.email]
      );
      await client.query(
        `DELETE FROM public.user_sessions WHERE user_id = $1`,
        [user.id]
      );
      await client.query(`DELETE FROM public.users WHERE id = $1`, [user.id]);

      return { status: 200 };
    });

    if (result.status !== 200) {
      return res.status(result.status).json({
        success: false,
        message: result.message,
      });
    }

    return res.status(200).json({
      success: true,
      message: 'Your account has been permanently deleted.',
    });
  } catch (err) {
    next(err);
  }
}

module.exports = {
  getProfile,
  updateProfile,
  changePassword,
  deleteAccount,
};
