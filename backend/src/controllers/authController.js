const env = require('../config/env');
const { query, withTransaction } = require('../config/db');
const {
  hashPassword,
  verifyPassword,
  generateNumericOtp,
  hashOtp,
  verifyOtpHash,
  generateRefreshToken,
  hashRefreshToken,
  signAccessToken,
  signPasswordResetToken,
  verifyPasswordResetToken,
} = require('../utils/crypto');
const {
  validateEmail,
  validateUsername,
  validateFullName,
  validatePasswordStrength,
  validateOtpCode,
} = require('../utils/validators');
const {
  sendSignupVerificationEmail,
  sendPasswordResetEmail,
} = require('../services/emailService');

function sanitizeUser(row) {
  return {
    id: row.id,
    fullName: row.full_name,
    username: row.username,
    email: row.email,
    isEmailVerified: Boolean(row.is_email_verified),
    accountStatus: row.account_status,
    createdAt: row.created_at,
  };
}

function addMinutes(date, minutes) {
  return new Date(date.getTime() + minutes * 60 * 1000);
}

function addDays(date, days) {
  return new Date(date.getTime() + days * 24 * 60 * 60 * 1000);
}

async function signup(req, res, next) {
  try {
    const fullNameCheck = validateFullName(req.body?.fullName);
    if (!fullNameCheck.valid) {
      return res.status(400).json({ success: false, message: fullNameCheck.message });
    }

    const usernameCheck = validateUsername(req.body?.username);
    if (!usernameCheck.valid) {
      return res.status(400).json({ success: false, message: usernameCheck.message });
    }

    const emailCheck = validateEmail(req.body?.email);
    if (!emailCheck.valid) {
      return res.status(400).json({ success: false, message: emailCheck.message });
    }

    const passwordCheck = validatePasswordStrength(req.body?.password);
    if (!passwordCheck.valid) {
      return res.status(400).json({ success: false, message: passwordCheck.message });
    }

    if (String(req.body?.password) !== String(req.body?.confirmPassword || '')) {
      return res.status(400).json({
        success: false,
        message: 'Password and confirm password do not match.',
      });
    }

    const fullName = fullNameCheck.value;
    const username = usernameCheck.value;
    const email = emailCheck.value;
    const passwordHash = await hashPassword(passwordCheck.value);
    const otp = generateNumericOtp();
    const otpHash = hashOtp(email, 'signup_verification', otp);

    const outcome = await withTransaction(async (client) => {
      // Remove stale expired pending registrations
      await client.query(
        `DELETE FROM public.pending_signups WHERE expires_at <= NOW()`
      );

      // Check existing verified/registered users
      const existingUsers = await client.query(
        `SELECT email, username FROM public.users
         WHERE LOWER(email) = LOWER($1) OR LOWER(username) = LOWER($2)`,
        [email, username]
      );

      if (existingUsers.rowCount > 0) {
        const match = existingUsers.rows[0];
        if (match.email.toLowerCase() === email.toLowerCase()) {
          return { conflict: 'An account with this email address already exists.' };
        }
        return { conflict: 'This username is already taken.' };
      }

      // Check active pending signups to prevent duplicate concurrent registrations
      const existingPending = await client.query(
        `SELECT email, username FROM public.pending_signups
         WHERE (LOWER(email) = LOWER($1) OR LOWER(username) = LOWER($2))
           AND expires_at > NOW()`,
        [email, username]
      );

      if (existingPending.rowCount > 0) {
        const match = existingPending.rows[0];
        if (match.email.toLowerCase() === email.toLowerCase()) {
          return {
            conflict:
              'A signup verification is already pending for this email. Please verify or resend the OTP.',
          };
        }
        return {
          conflict: 'This username is reserved by a pending registration.',
        };
      }

      const now = new Date();
      const pendingExpiresAt = addMinutes(now, 30);
      const otpExpiresAt = addMinutes(now, env.otpExpiryMinutes);

      const pendingInsert = await client.query(
        `INSERT INTO public.pending_signups (full_name, username, email, password_hash, expires_at)
         VALUES ($1, $2, $3, $4, $5)
         RETURNING id`,
        [fullName, username, email, passwordHash, pendingExpiresAt]
      );

      // Invalidate any previous unused signup OTPs for this email
      await client.query(
        `UPDATE public.email_otps
         SET used_at = NOW()
         WHERE LOWER(email) = LOWER($1) AND purpose = 'signup_verification' AND used_at IS NULL`,
        [email]
      );

      const otpInsert = await client.query(
        `INSERT INTO public.email_otps (email, otp_hash, purpose, expires_at)
         VALUES ($1, $2, 'signup_verification', $3)
         RETURNING id`,
        [email, otpHash, otpExpiresAt]
      );

      return {
        pendingId: pendingInsert.rows[0].id,
        otpId: otpInsert.rows[0].id,
      };
    });

    if (outcome.conflict) {
      return res.status(409).json({ success: false, message: outcome.conflict });
    }

    try {
      await sendSignupVerificationEmail({ to: email, fullName, otp });
    } catch (mailErr) {
      // Roll back pending record so the user can retry cleanly
      await query(`DELETE FROM public.pending_signups WHERE id = $1`, [outcome.pendingId]);
      await query(`DELETE FROM public.email_otps WHERE id = $1`, [outcome.otpId]);
      console.error('[auth.signup] Email delivery failed:', mailErr.message);
      return res.status(502).json({
        success: false,
        message: 'Failed to deliver verification email. Please check email configuration and retry.',
      });
    }

    return res.status(201).json({
      success: true,
      message: `Verification code sent to ${email}. It expires in ${env.otpExpiryMinutes} minutes.`,
      data: {
        email,
        otpExpiresInSeconds: env.otpExpiryMinutes * 60,
        resendCooldownSeconds: env.otpResendCooldownSeconds,
      },
    });
  } catch (err) {
    if (err.code === '23505') {
      return res.status(409).json({
        success: false,
        message: 'Email or username is already registered.',
      });
    }
    next(err);
  }
}

async function verifySignupOtp(req, res, next) {
  try {
    const emailCheck = validateEmail(req.body?.email);
    if (!emailCheck.valid) {
      return res.status(400).json({ success: false, message: emailCheck.message });
    }
    const otpCheck = validateOtpCode(req.body?.otp);
    if (!otpCheck.valid) {
      return res.status(400).json({ success: false, message: otpCheck.message });
    }

    const email = emailCheck.value;
    const otp = otpCheck.value;

    const result = await withTransaction(async (client) => {
      const pendingRes = await client.query(
        `SELECT * FROM public.pending_signups
         WHERE LOWER(email) = LOWER($1) AND expires_at > NOW()
         FOR UPDATE`,
        [email]
      );

      if (pendingRes.rowCount === 0) {
        return {
          status: 400,
          message: 'No active pending signup found or registration expired. Please sign up again.',
        };
      }
      const pending = pendingRes.rows[0];

      const otpRes = await client.query(
        `SELECT * FROM public.email_otps
         WHERE LOWER(email) = LOWER($1)
           AND purpose = 'signup_verification'
           AND used_at IS NULL
         ORDER BY created_at DESC
         LIMIT 1
         FOR UPDATE`,
        [email]
      );

      if (otpRes.rowCount === 0) {
        return {
          status: 400,
          message: 'Verification code is invalid or has already been used.',
        };
      }

      const otpRow = otpRes.rows[0];

      if (new Date(otpRow.expires_at) <= new Date()) {
        await client.query(
          `UPDATE public.email_otps SET used_at = NOW() WHERE id = $1`,
          [otpRow.id]
        );
        return {
          status: 400,
          code: 'OTP_EXPIRED',
          message: 'Verification code has expired. Please request a new code.',
        };
      }

      if (otpRow.attempts >= env.otpMaxAttempts) {
        return {
          status: 429,
          code: 'OTP_MAX_ATTEMPTS',
          message: 'Maximum verification attempts reached. Please request a new code.',
        };
      }

      const matches = verifyOtpHash(email, 'signup_verification', otp, otpRow.otp_hash);
      if (!matches) {
        const nextAttempts = otpRow.attempts + 1;
        await client.query(
          `UPDATE public.email_otps SET attempts = $1 WHERE id = $2`,
          [nextAttempts, otpRow.id]
        );
        const remaining = Math.max(0, env.otpMaxAttempts - nextAttempts);
        return {
          status: 400,
          code: 'OTP_INVALID',
          message:
            remaining > 0
              ? `Incorrect verification code. ${remaining} attempt(s) remaining.`
              : 'Maximum verification attempts exceeded. Please request a new code.',
        };
      }

      // Consume OTP atomically
      await client.query(
        `UPDATE public.email_otps SET used_at = NOW() WHERE id = $1`,
        [otpRow.id]
      );

      // Invalidate any other signup OTPs for this email
      await client.query(
        `UPDATE public.email_otps
         SET used_at = NOW()
         WHERE LOWER(email) = LOWER($1) AND purpose = 'signup_verification' AND used_at IS NULL`,
        [email]
      );

      // Create verified user account
      const userInsert = await client.query(
        `INSERT INTO public.users (full_name, username, email, password_hash, is_email_verified, account_status)
         VALUES ($1, $2, $3, $4, TRUE, 'active')
         RETURNING id, full_name, username, email, is_email_verified, account_status, created_at`,
        [pending.full_name, pending.username, pending.email, pending.password_hash]
      );
      const createdUser = userInsert.rows[0];

      // Clean up pending signup
      await client.query(`DELETE FROM public.pending_signups WHERE id = $1`, [
        pending.id,
      ]);

      // Issue access & refresh tokens
      const rawRefreshToken = generateRefreshToken();
      const refreshHash = hashRefreshToken(rawRefreshToken);
      const refreshExpiresAt = addDays(new Date(), env.refreshTokenDays);

      await client.query(
        `INSERT INTO public.user_sessions (user_id, refresh_token_hash, expires_at)
         VALUES ($1, $2, $3)`,
        [createdUser.id, refreshHash, refreshExpiresAt]
      );

      const accessToken = signAccessToken(createdUser);

      return {
        status: 201,
        data: {
          accessToken,
          refreshToken: rawRefreshToken,
          expiresIn: env.accessTokenExpiresIn,
          user: sanitizeUser(createdUser),
        },
      };
    });

    if (result.status !== 201) {
      return res.status(result.status).json({
        success: false,
        code: result.code,
        message: result.message,
      });
    }

    return res.status(201).json({
      success: true,
      message: 'Email verified successfully. Welcome to Aura Stream!',
      data: result.data,
    });
  } catch (err) {
    if (err.code === '23505') {
      return res.status(409).json({
        success: false,
        message: 'Account has already been verified.',
      });
    }
    next(err);
  }
}

async function resendSignupOtp(req, res, next) {
  try {
    const emailCheck = validateEmail(req.body?.email);
    if (!emailCheck.valid) {
      return res.status(400).json({ success: false, message: emailCheck.message });
    }
    const email = emailCheck.value;
    const otp = generateNumericOtp();
    const otpHash = hashOtp(email, 'signup_verification', otp);

    const outcome = await withTransaction(async (client) => {
      const pendingRes = await client.query(
        `SELECT * FROM public.pending_signups
         WHERE LOWER(email) = LOWER($1) AND expires_at > NOW()
         FOR UPDATE`,
        [email]
      );
      if (pendingRes.rowCount === 0) {
        return {
          status: 404,
          message: 'No active pending signup found. Please register again.',
        };
      }
      const pending = pendingRes.rows[0];

      const latestOtp = await client.query(
        `SELECT created_at FROM public.email_otps
         WHERE LOWER(email) = LOWER($1) AND purpose = 'signup_verification'
         ORDER BY created_at DESC
         LIMIT 1`,
        [email]
      );

      if (latestOtp.rowCount > 0) {
        const elapsedSeconds = Math.floor(
          (Date.now() - new Date(latestOtp.rows[0].created_at).getTime()) / 1000
        );
        if (elapsedSeconds < env.otpResendCooldownSeconds) {
          return {
            status: 429,
            message: `Please wait ${env.otpResendCooldownSeconds - elapsedSeconds}s before requesting another code.`,
            retryAfterSeconds: env.otpResendCooldownSeconds - elapsedSeconds,
          };
        }
      }

      // Invalidate all previous signup OTPs
      await client.query(
        `UPDATE public.email_otps
         SET used_at = NOW()
         WHERE LOWER(email) = LOWER($1) AND purpose = 'signup_verification' AND used_at IS NULL`,
        [email]
      );

      const now = new Date();
      await client.query(
        `UPDATE public.pending_signups SET expires_at = $1 WHERE id = $2`,
        [addMinutes(now, 30), pending.id]
      );

      const otpInsert = await client.query(
        `INSERT INTO public.email_otps (email, otp_hash, purpose, expires_at)
         VALUES ($1, $2, 'signup_verification', $3)
         RETURNING id`,
        [email, otpHash, addMinutes(now, env.otpExpiryMinutes)]
      );

      return {
        status: 200,
        fullName: pending.full_name,
        otpId: otpInsert.rows[0].id,
      };
    });

    if (outcome.status !== 200) {
      return res.status(outcome.status).json({
        success: false,
        message: outcome.message,
        retryAfterSeconds: outcome.retryAfterSeconds,
      });
    }

    try {
      await sendSignupVerificationEmail({
        to: email,
        fullName: outcome.fullName,
        otp,
      });
    } catch (mailErr) {
      await query(`DELETE FROM public.email_otps WHERE id = $1`, [outcome.otpId]);
      console.error('[auth.resendSignupOtp] Email delivery failed:', mailErr.message);
      return res.status(502).json({
        success: false,
        message:
          'Unable to deliver verification email from server. Please try again shortly or configure an HTTPS email provider (Resend/Brevo) on the backend.',
      });
    }

    return res.status(200).json({
      success: true,
      message: 'A new verification code has been sent to your email.',
      data: {
        resendCooldownSeconds: env.otpResendCooldownSeconds,
        otpExpiresInSeconds: env.otpExpiryMinutes * 60,
      },
    });
  } catch (err) {
    next(err);
  }
}

async function login(req, res, next) {
  try {
    const identifier = String(req.body?.identifier || '').trim();
    const password = String(req.body?.password || '');

    if (!identifier || !password) {
      return res.status(400).json({
        success: false,
        message: 'Email or username and password are required.',
      });
    }

    const userRes = await query(
      `SELECT id, full_name, username, email, password_hash, is_email_verified, account_status,
              COALESCE(session_version, 0) AS session_version, created_at
       FROM public.users
       WHERE LOWER(email) = LOWER($1) OR LOWER(username) = LOWER($1)
       LIMIT 1`,
      [identifier]
    );

    if (userRes.rowCount === 0) {
      return res.status(401).json({
        success: false,
        message: 'Invalid email/username or password.',
      });
    }

    const user = userRes.rows[0];
    const passwordValid = await verifyPassword(password, user.password_hash);
    if (!passwordValid) {
      return res.status(401).json({
        success: false,
        message: 'Invalid email/username or password.',
      });
    }

    if (!user.is_email_verified) {
      return res.status(403).json({
        success: false,
        code: 'EMAIL_NOT_VERIFIED',
        message: 'Please verify your email address before signing in.',
      });
    }

    if (user.account_status !== 'active') {
      return res.status(403).json({
        success: false,
        code: 'ACCOUNT_DISABLED',
        message: 'Your account has been blocked or deactivated.',
      });
    }

    const rawRefreshToken = generateRefreshToken();
    const refreshHash = hashRefreshToken(rawRefreshToken);
    const refreshExpiresAt = addDays(new Date(), env.refreshTokenDays);

    await query(
      `INSERT INTO public.user_sessions (user_id, refresh_token_hash, expires_at)
       VALUES ($1, $2, $3)`,
      [user.id, refreshHash, refreshExpiresAt]
    );

    const accessToken = signAccessToken(user);

    return res.status(200).json({
      success: true,
      message: 'Signed in successfully.',
      data: {
        accessToken,
        refreshToken: rawRefreshToken,
        expiresIn: env.accessTokenExpiresIn,
        user: sanitizeUser(user),
      },
    });
  } catch (err) {
    next(err);
  }
}

async function refreshToken(req, res, next) {
  try {
    const incomingToken = String(req.body?.refreshToken || '').trim();
    if (!incomingToken) {
      return res.status(400).json({
        success: false,
        message: 'Refresh token is required.',
      });
    }

    const incomingHash = hashRefreshToken(incomingToken);

    const result = await withTransaction(async (client) => {
      const sessionRes = await client.query(
        `SELECT * FROM public.user_sessions
         WHERE refresh_token_hash = $1
         FOR UPDATE`,
        [incomingHash]
      );

      if (sessionRes.rowCount === 0) {
        return { status: 401, message: 'Invalid refresh token.' };
      }

      const session = sessionRes.rows[0];
      if (session.revoked_at !== null) {
        return { status: 401, message: 'Session has been revoked. Please sign in again.' };
      }

      if (new Date(session.expires_at) <= new Date()) {
        await client.query(
          `UPDATE public.user_sessions SET revoked_at = NOW() WHERE id = $1`,
          [session.id]
        );
        return { status: 401, message: 'Session expired. Please sign in again.' };
      }

      const userRes = await client.query(
        `SELECT id, full_name, username, email, is_email_verified, account_status,
                COALESCE(session_version, 0) AS session_version, created_at
         FROM public.users WHERE id = $1`,
        [session.user_id]
      );

      if (userRes.rowCount === 0) {
        return { status: 401, message: 'Account no longer exists.' };
      }

      const user = userRes.rows[0];
      if (!user.is_email_verified || user.account_status !== 'active') {
        return { status: 403, message: 'Account is inactive or unverified.' };
      }

      // Rotate refresh token: revoke old session and insert replacement
      await client.query(
        `UPDATE public.user_sessions SET revoked_at = NOW() WHERE id = $1`,
        [session.id]
      );

      const newRawRefresh = generateRefreshToken();
      const newRefreshHash = hashRefreshToken(newRawRefresh);
      const nextExpiresAt = addDays(new Date(), env.refreshTokenDays);

      await client.query(
        `INSERT INTO public.user_sessions (user_id, refresh_token_hash, expires_at)
         VALUES ($1, $2, $3)`,
        [user.id, newRefreshHash, nextExpiresAt]
      );

      return {
        status: 200,
        data: {
          accessToken: signAccessToken(user),
          refreshToken: newRawRefresh,
          expiresIn: env.accessTokenExpiresIn,
          user: sanitizeUser(user),
        },
      };
    });

    if (result.status !== 200) {
      return res.status(result.status).json({
        success: false,
        message: result.message,
      });
    }

    return res.status(200).json({
      success: true,
      data: result.data,
    });
  } catch (err) {
    next(err);
  }
}

async function logout(req, res, next) {
  try {
    const incomingToken = String(req.body?.refreshToken || '').trim();
    if (incomingToken) {
      const tokenHash = hashRefreshToken(incomingToken);
      await query(
        `UPDATE public.user_sessions
         SET revoked_at = NOW()
         WHERE refresh_token_hash = $1 AND revoked_at IS NULL`,
        [tokenHash]
      );
    }

    return res.status(200).json({
      success: true,
      message: 'Logged out successfully.',
    });
  } catch (err) {
    next(err);
  }
}

async function logoutAll(req, res, next) {
  try {
    const revokedCount = await withTransaction(async (client) => {
      const sessRes = await client.query(
        `UPDATE public.user_sessions
         SET revoked_at = NOW()
         WHERE user_id = $1 AND revoked_at IS NULL`,
        [req.user.id]
      );
      await client.query(
        `UPDATE public.users
         SET session_version = COALESCE(session_version, 0) + 1
         WHERE id = $1`,
        [req.user.id]
      );
      return sessRes.rowCount || 0;
    });

    return res.status(200).json({
      success: true,
      message: 'All active sessions have been signed out.',
      data: { revokedCount },
    });
  } catch (err) {
    next(err);
  }
}

async function forgotPassword(req, res, next) {
  try {
    const emailCheck = validateEmail(req.body?.email);
    if (!emailCheck.valid) {
      return res.status(400).json({ success: false, message: emailCheck.message });
    }
    const email = emailCheck.value;
    const genericMessage =
      'If an account with that email exists, a password reset code has been sent.';

    const outcome = await withTransaction(async (client) => {
      const userRes = await client.query(
        `SELECT id, full_name, email, is_email_verified, account_status
         FROM public.users
         WHERE LOWER(email) = LOWER($1)
         LIMIT 1`,
        [email]
      );

      if (userRes.rowCount === 0) {
        return { send: false };
      }

      const user = userRes.rows[0];
      if (!user.is_email_verified || user.account_status !== 'active') {
        return { send: false };
      }

      const latestOtp = await client.query(
        `SELECT created_at FROM public.email_otps
         WHERE LOWER(email) = LOWER($1) AND purpose = 'password_reset'
         ORDER BY created_at DESC
         LIMIT 1`,
        [email]
      );

      if (latestOtp.rowCount > 0) {
        const elapsedSeconds = Math.floor(
          (Date.now() - new Date(latestOtp.rows[0].created_at).getTime()) / 1000
        );
        if (elapsedSeconds < env.otpResendCooldownSeconds) {
          return {
            cooldown: true,
            retryAfterSeconds: env.otpResendCooldownSeconds - elapsedSeconds,
          };
        }
      }

      // Invalidate any previous unused password_reset OTPs
      await client.query(
        `UPDATE public.email_otps
         SET used_at = NOW()
         WHERE LOWER(email) = LOWER($1) AND purpose = 'password_reset' AND used_at IS NULL`,
        [email]
      );

      const otp = generateNumericOtp();
      const otpHash = hashOtp(email, 'password_reset', otp);
      const expiresAt = addMinutes(new Date(), env.otpExpiryMinutes);

      const otpInsert = await client.query(
        `INSERT INTO public.email_otps (email, otp_hash, purpose, expires_at)
         VALUES ($1, $2, 'password_reset', $3)
         RETURNING id`,
        [email, otpHash, expiresAt]
      );

      return {
        send: true,
        otp,
        fullName: user.full_name,
        otpId: otpInsert.rows[0].id,
      };
    });

    if (outcome.cooldown) {
      return res.status(429).json({
        success: false,
        message: `Please wait ${outcome.retryAfterSeconds}s before requesting another reset code.`,
        retryAfterSeconds: outcome.retryAfterSeconds,
      });
    }

    if (outcome.send) {
      try {
        await sendPasswordResetEmail({
          to: email,
          fullName: outcome.fullName,
          otp: outcome.otp,
        });
      } catch (mailErr) {
        await query(`DELETE FROM public.email_otps WHERE id = $1`, [outcome.otpId]);
        console.error('[auth.forgotPassword] Email delivery failed:', mailErr.message);
        return res.status(502).json({
          success: false,
          message:
            'Unable to deliver password reset email from server. Please check backend email configuration and try again.',
        });
      }
    }

    return res.status(200).json({
      success: true,
      message: genericMessage,
      data: {
        resendCooldownSeconds: env.otpResendCooldownSeconds,
        otpExpiresInSeconds: env.otpExpiryMinutes * 60,
      },
    });
  } catch (err) {
    next(err);
  }
}

async function verifyResetOtp(req, res, next) {
  try {
    const emailCheck = validateEmail(req.body?.email);
    if (!emailCheck.valid) {
      return res.status(400).json({ success: false, message: emailCheck.message });
    }
    const otpCheck = validateOtpCode(req.body?.otp);
    if (!otpCheck.valid) {
      return res.status(400).json({ success: false, message: otpCheck.message });
    }

    const email = emailCheck.value;
    const otp = otpCheck.value;

    const result = await withTransaction(async (client) => {
      const otpRes = await client.query(
        `SELECT * FROM public.email_otps
         WHERE LOWER(email) = LOWER($1)
           AND purpose = 'password_reset'
           AND used_at IS NULL
         ORDER BY created_at DESC
         LIMIT 1
         FOR UPDATE`,
        [email]
      );

      if (otpRes.rowCount === 0) {
        return { status: 400, message: 'Invalid or already used reset code.' };
      }

      const otpRow = otpRes.rows[0];
      if (new Date(otpRow.expires_at) <= new Date()) {
        await client.query(
          `UPDATE public.email_otps SET used_at = NOW() WHERE id = $1`,
          [otpRow.id]
        );
        return {
          status: 400,
          code: 'OTP_EXPIRED',
          message: 'Reset code has expired. Please request a new code.',
        };
      }

      if (otpRow.attempts >= env.otpMaxAttempts) {
        return {
          status: 429,
          code: 'OTP_MAX_ATTEMPTS',
          message: 'Maximum verification attempts exceeded. Please request a new code.',
        };
      }

      const matches = verifyOtpHash(email, 'password_reset', otp, otpRow.otp_hash);
      if (!matches) {
        const nextAttempts = otpRow.attempts + 1;
        await client.query(
          `UPDATE public.email_otps SET attempts = $1 WHERE id = $2`,
          [nextAttempts, otpRow.id]
        );
        const remaining = Math.max(0, env.otpMaxAttempts - nextAttempts);
        return {
          status: 400,
          code: 'OTP_INVALID',
          message:
            remaining > 0
              ? `Incorrect reset code. ${remaining} attempt(s) remaining.`
              : 'Maximum verification attempts exceeded. Please request a new code.',
        };
      }

      const resetToken = signPasswordResetToken({
        email,
        otpId: otpRow.id,
      });

      return { status: 200, resetToken };
    });

    if (result.status !== 200) {
      return res.status(result.status).json({
        success: false,
        code: result.code,
        message: result.message,
      });
    }

    return res.status(200).json({
      success: true,
      message: 'Reset code verified. You may now set a new password.',
      data: {
        resetToken: result.resetToken,
      },
    });
  } catch (err) {
    next(err);
  }
}

async function resetPassword(req, res, next) {
  try {
    const emailCheck = validateEmail(req.body?.email);
    if (!emailCheck.valid) {
      return res.status(400).json({ success: false, message: emailCheck.message });
    }

    const passwordCheck = validatePasswordStrength(req.body?.newPassword);
    if (!passwordCheck.valid) {
      return res.status(400).json({ success: false, message: passwordCheck.message });
    }

    if (
      String(req.body?.newPassword) !== String(req.body?.confirmPassword || '')
    ) {
      return res.status(400).json({
        success: false,
        message: 'New password and confirm password do not match.',
      });
    }

    const email = emailCheck.value;
    const resetTokenRaw = req.body?.resetToken ? String(req.body.resetToken).trim() : '';
    const otpRaw = req.body?.otp ? String(req.body.otp).trim() : '';

    if (!resetTokenRaw && !otpRaw) {
      return res.status(400).json({
        success: false,
        message: 'Reset verification token or OTP code is required.',
      });
    }

    let decodedOtpId = null;
    if (resetTokenRaw) {
      try {
        const decoded = verifyPasswordResetToken(resetTokenRaw);
        if (decoded.email !== email) {
          return res.status(400).json({
            success: false,
            message: 'Reset token does not match the provided email.',
          });
        }
        decodedOtpId = decoded.otpId;
      } catch {
        return res.status(400).json({
          success: false,
          message: 'Reset session expired or invalid. Please verify OTP again.',
        });
      }
    }

    const newPasswordHash = await hashPassword(passwordCheck.value);

    const outcome = await withTransaction(async (client) => {
      const otpQuery = decodedOtpId
        ? `SELECT * FROM public.email_otps
           WHERE id = $1 AND LOWER(email) = LOWER($2) AND purpose = 'password_reset' AND used_at IS NULL
           FOR UPDATE`
        : `SELECT * FROM public.email_otps
           WHERE LOWER(email) = LOWER($1) AND purpose = 'password_reset' AND used_at IS NULL
           ORDER BY created_at DESC
           LIMIT 1
           FOR UPDATE`;

      const otpParams = decodedOtpId ? [decodedOtpId, email] : [email];
      const otpRes = await client.query(otpQuery, otpParams);

      if (otpRes.rowCount === 0) {
        return { status: 400, message: 'Reset code is invalid or has already been used.' };
      }

      const otpRow = otpRes.rows[0];
      if (new Date(otpRow.expires_at) <= new Date()) {
        await client.query(
          `UPDATE public.email_otps SET used_at = NOW() WHERE id = $1`,
          [otpRow.id]
        );
        return { status: 400, message: 'Reset code has expired.' };
      }

      if (otpRow.attempts >= env.otpMaxAttempts) {
        return {
          status: 429,
          message: 'Maximum verification attempts exceeded.',
        };
      }

      if (!decodedOtpId) {
        const otpValid = verifyOtpHash(email, 'password_reset', otpRaw, otpRow.otp_hash);
        if (!otpValid) {
          await client.query(
            `UPDATE public.email_otps SET attempts = attempts + 1 WHERE id = $1`,
            [otpRow.id]
          );
          return { status: 400, message: 'Incorrect reset code.' };
        }
      }

      const userRes = await client.query(
        `UPDATE public.users
         SET password_hash = $1
         WHERE LOWER(email) = LOWER($2)
         RETURNING id`,
        [newPasswordHash, email]
      );

      if (userRes.rowCount === 0) {
        return { status: 404, message: 'Account not found.' };
      }

      const userId = userRes.rows[0].id;

      // Consume this OTP and invalidate all remaining password_reset OTPs
      await client.query(
        `UPDATE public.email_otps
         SET used_at = NOW()
         WHERE LOWER(email) = LOWER($1) AND purpose = 'password_reset' AND used_at IS NULL`,
        [email]
      );

      // Revoke ALL active refresh-token sessions and invalidate outstanding JWTs for security
      await client.query(
        `UPDATE public.user_sessions
         SET revoked_at = NOW()
         WHERE user_id = $1 AND revoked_at IS NULL`,
        [userId]
      );
      await client.query(
        `UPDATE public.users
         SET session_version = COALESCE(session_version, 0) + 1
         WHERE id = $1`,
        [userId]
      );

      return { status: 200 };
    });

    if (outcome.status !== 200) {
      return res.status(outcome.status).json({
        success: false,
        message: outcome.message,
      });
    }

    return res.status(200).json({
      success: true,
      message: 'Password reset successful. Please sign in with your new password.',
    });
  } catch (err) {
    next(err);
  }
}

module.exports = {
  signup,
  verifySignupOtp,
  resendSignupOtp,
  login,
  refreshToken,
  logout,
  logoutAll,
  forgotPassword,
  verifyResetOtp,
  resetPassword,
};
