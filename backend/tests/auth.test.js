/**
 * Comprehensive Authentication Integration Tests (node:test + supertest)
 * Covers Signup, Email OTP Verification, Login, Token Rotation,
 * Forgot/Reset Password, Session Revocation, and User Profile APIs.
 *
 * Run with: npm test
 */
const { describe, it, beforeEach } = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const request = require('supertest');
const jwt = require('jsonwebtoken');

const app = require('../src/app');
const env = require('../src/config/env');
const db = require('../src/config/db');
const emailService = require('../src/services/emailService');

function createInMemoryPgPool() {
  const store = {
    users: [],
    pending_signups: [],
    email_otps: [],
    user_sessions: [],
  };

  async function executeQuery(sql, params = []) {
    const q = sql.replace(/\s+/g, ' ').trim();

    if (q === 'BEGIN' || q === 'COMMIT' || q === 'ROLLBACK') {
      return { rows: [], rowCount: 0 };
    }

    // 1. Delete expired pending signups
    if (q.startsWith('DELETE FROM public.pending_signups WHERE expires_at <= NOW()')) {
      const before = store.pending_signups.length;
      store.pending_signups = store.pending_signups.filter(
        (r) => new Date(r.expires_at) > new Date()
      );
      return { rows: [], rowCount: before - store.pending_signups.length };
    }

    // 2. Delete pending signup by id
    if (q.startsWith('DELETE FROM public.pending_signups WHERE id = $1')) {
      const before = store.pending_signups.length;
      store.pending_signups = store.pending_signups.filter((r) => r.id !== params[0]);
      return { rows: [], rowCount: before - store.pending_signups.length };
    }

    // 3. Delete email_otps by id
    if (q.startsWith('DELETE FROM public.email_otps WHERE id = $1')) {
      const before = store.email_otps.length;
      store.email_otps = store.email_otps.filter((r) => r.id !== params[0]);
      return { rows: [], rowCount: before - store.email_otps.length };
    }

    // 3b. Delete records for permanent account removal
    if (q.startsWith('DELETE FROM public.email_otps WHERE LOWER(email) = LOWER($1)')) {
      const before = store.email_otps.length;
      store.email_otps = store.email_otps.filter(
        (r) => r.email.toLowerCase() !== String(params[0]).toLowerCase()
      );
      return { rows: [], rowCount: before - store.email_otps.length };
    }

    if (q.startsWith('DELETE FROM public.pending_signups WHERE LOWER(email) = LOWER($1)')) {
      const before = store.pending_signups.length;
      store.pending_signups = store.pending_signups.filter(
        (r) => r.email.toLowerCase() !== String(params[0]).toLowerCase()
      );
      return { rows: [], rowCount: before - store.pending_signups.length };
    }

    if (q.startsWith('DELETE FROM public.user_sessions WHERE user_id = $1')) {
      const before = store.user_sessions.length;
      store.user_sessions = store.user_sessions.filter((r) => r.user_id !== params[0]);
      return { rows: [], rowCount: before - store.user_sessions.length };
    }

    if (q.startsWith('DELETE FROM public.users WHERE id = $1')) {
      const before = store.users.length;
      store.users = store.users.filter((r) => r.id !== params[0]);
      return { rows: [], rowCount: before - store.users.length };
    }

    // 4. Select users by email or username
    if (q.includes('FROM public.users WHERE LOWER(email) = LOWER($1) OR LOWER(username) = LOWER($2)')) {
      const [e, u] = params;
      const rows = store.users.filter(
        (r) => r.email.toLowerCase() === e.toLowerCase() || r.username.toLowerCase() === u.toLowerCase()
      );
      return { rows, rowCount: rows.length };
    }

    // 5. Select users by login identifier
    if (q.includes('FROM public.users WHERE LOWER(email) = LOWER($1) OR LOWER(username) = LOWER($1)')) {
      const [id] = params;
      const rows = store.users.filter(
        (r) => r.email.toLowerCase() === id.toLowerCase() || r.username.toLowerCase() === id.toLowerCase()
      );
      return { rows, rowCount: rows.length };
    }

    // 6. Select users by email only
    if (q.includes('FROM public.users WHERE LOWER(email) = LOWER($1) LIMIT 1')) {
      const rows = store.users.filter(
        (r) => r.email.toLowerCase() === String(params[0]).toLowerCase()
      );
      return { rows: rows.slice(0, 1), rowCount: Math.min(1, rows.length) };
    }

    // 7. Select users by id
    if (q.includes('FROM public.users WHERE id = $1')) {
      const rows = store.users.filter((r) => r.id === params[0]);
      return { rows, rowCount: rows.length };
    }

    // 8. Check username conflict excluding id
    if (q.includes('FROM public.users WHERE LOWER(username) = LOWER($1) AND id <> $2')) {
      const rows = store.users.filter(
        (r) => r.username.toLowerCase() === params[0].toLowerCase() && r.id !== params[1]
      );
      return { rows, rowCount: rows.length };
    }

    // 9. Select active pending signups (email OR username)
    if (q.includes('FROM public.pending_signups WHERE (LOWER(email) = LOWER($1) OR LOWER(username) = LOWER($2))')) {
      const now = new Date();
      const rows = store.pending_signups.filter(
        (r) =>
          (r.email.toLowerCase() === params[0].toLowerCase() ||
            r.username.toLowerCase() === params[1].toLowerCase()) &&
          new Date(r.expires_at) > now
      );
      return { rows, rowCount: rows.length };
    }

    // 10. Select active pending signup by email
    if (q.includes('FROM public.pending_signups WHERE LOWER(email) = LOWER($1) AND expires_at > NOW()')) {
      const now = new Date();
      const rows = store.pending_signups.filter(
        (r) => r.email.toLowerCase() === params[0].toLowerCase() && new Date(r.expires_at) > now
      );
      return { rows, rowCount: rows.length };
    }

    // 11. Insert pending_signup
    if (q.startsWith('INSERT INTO public.pending_signups')) {
      const [full_name, username, email, password_hash, expires_at] = params;
      if (store.pending_signups.some((p) => p.email.toLowerCase() === email.toLowerCase() || p.username.toLowerCase() === username.toLowerCase())) {
        const err = new Error('duplicate key');
        err.code = '23505';
        throw err;
      }
      const row = {
        id: crypto.randomUUID(),
        full_name,
        username,
        email,
        password_hash,
        expires_at,
        created_at: new Date(),
      };
      store.pending_signups.push(row);
      return { rows: [row], rowCount: 1 };
    }

    // 12. Update pending_signup expires_at
    if (q.startsWith('UPDATE public.pending_signups SET expires_at = $1 WHERE id = $2')) {
      const row = store.pending_signups.find((r) => r.id === params[1]);
      if (row) row.expires_at = params[0];
      return { rows: [], rowCount: row ? 1 : 0 };
    }

    // 13. Invalidate unused OTPs by email + purpose
    if (q.startsWith('UPDATE public.email_otps SET used_at = NOW() WHERE LOWER(email) = LOWER($1) AND purpose =')) {
      const purpose = q.includes("'signup_verification'") ? 'signup_verification' : 'password_reset';
      let count = 0;
      for (const r of store.email_otps) {
        if (r.email.toLowerCase() === params[0].toLowerCase() && r.purpose === purpose && r.used_at === null) {
          r.used_at = new Date();
          count++;
        }
      }
      return { rows: [], rowCount: count };
    }

    // 14. Insert OTP
    if (q.startsWith('INSERT INTO public.email_otps')) {
      const purpose = q.includes("'signup_verification'") ? 'signup_verification' : 'password_reset';
      const [email, otp_hash, expires_at] = params;
      const row = {
        id: crypto.randomUUID(),
        email,
        otp_hash,
        purpose,
        expires_at,
        attempts: 0,
        used_at: null,
        created_at: new Date(),
      };
      store.email_otps.push(row);
      return { rows: [row], rowCount: 1 };
    }

    // 15. Latest OTP created_at (cooldown check)
    if (q.startsWith('SELECT created_at FROM public.email_otps')) {
      const purpose = q.includes("'signup_verification'") ? 'signup_verification' : 'password_reset';
      const rows = store.email_otps
        .filter((r) => r.email.toLowerCase() === params[0].toLowerCase() && r.purpose === purpose)
        .sort((a, b) => new Date(b.created_at) - new Date(a.created_at));
      return { rows: rows.slice(0, 1), rowCount: Math.min(1, rows.length) };
    }

    // 16. Lookup unused OTP by id + email + purpose
    if (q.includes('FROM public.email_otps WHERE id = $1 AND LOWER(email) = LOWER($2)')) {
      const [id, email] = params;
      const rows = store.email_otps.filter(
        (r) =>
          r.id === id &&
          r.email.toLowerCase() === email.toLowerCase() &&
          r.purpose === 'password_reset' &&
          r.used_at === null
      );
      return { rows, rowCount: rows.length };
    }

    // 17. Lookup latest unused OTP by email + purpose
    if (q.includes('FROM public.email_otps WHERE LOWER(email) = LOWER($1) AND purpose =')) {
      const purpose = q.includes("'signup_verification'") ? 'signup_verification' : 'password_reset';
      const rows = store.email_otps
        .filter(
          (r) =>
            r.email.toLowerCase() === params[0].toLowerCase() &&
            r.purpose === purpose &&
            r.used_at === null
        )
        .sort((a, b) => new Date(b.created_at) - new Date(a.created_at));
      return { rows: rows.slice(0, 1), rowCount: Math.min(1, rows.length) };
    }

    // 18. Update email_otps used_at by id
    if (q.startsWith('UPDATE public.email_otps SET used_at = NOW() WHERE id = $1')) {
      const row = store.email_otps.find((r) => r.id === params[0]);
      if (row) row.used_at = new Date();
      return { rows: [], rowCount: row ? 1 : 0 };
    }

    // 19. Update email_otps attempts = $1 WHERE id = $2
    if (q.startsWith('UPDATE public.email_otps SET attempts = $1 WHERE id = $2')) {
      const row = store.email_otps.find((r) => r.id === params[1]);
      if (row) row.attempts = params[0];
      return { rows: [], rowCount: row ? 1 : 0 };
    }

    // 20. Update email_otps attempts = attempts + 1
    if (q.startsWith('UPDATE public.email_otps SET attempts = attempts + 1 WHERE id = $1')) {
      const row = store.email_otps.find((r) => r.id === params[0]);
      if (row) row.attempts += 1;
      return { rows: [], rowCount: row ? 1 : 0 };
    }

    // 21. Insert user
    if (q.startsWith('INSERT INTO public.users')) {
      const [full_name, username, email, password_hash] = params;
      if (store.users.some((u) => u.email.toLowerCase() === email.toLowerCase() || u.username.toLowerCase() === username.toLowerCase())) {
        const err = new Error('duplicate key');
        err.code = '23505';
        throw err;
      }
      const row = {
        id: crypto.randomUUID(),
        full_name,
        username,
        email,
        password_hash,
        is_email_verified: true,
        account_status: 'active',
        created_at: new Date(),
        updated_at: new Date(),
      };
      store.users.push(row);
      return { rows: [row], rowCount: 1 };
    }

    // 22. Update user password by email
    if (q.startsWith('UPDATE public.users SET password_hash = $1 WHERE LOWER(email) = LOWER($2)')) {
      const row = store.users.find((r) => r.email.toLowerCase() === params[1].toLowerCase());
      if (!row) return { rows: [], rowCount: 0 };
      row.password_hash = params[0];
      row.updated_at = new Date();
      return { rows: [{ id: row.id }], rowCount: 1 };
    }

    // 23. Update user password by id
    if (q.startsWith('UPDATE public.users SET password_hash = $1 WHERE id = $2')) {
      const row = store.users.find((r) => r.id === params[1]);
      if (row) {
        row.password_hash = params[0];
        row.updated_at = new Date();
      }
      return { rows: [], rowCount: row ? 1 : 0 };
    }

    // 24. Update profile
    if (q.startsWith('UPDATE public.users SET full_name = $1, username = $2 WHERE id = $3')) {
      const row = store.users.find((r) => r.id === params[2]);
      if (!row) return { rows: [], rowCount: 0 };
      row.full_name = params[0];
      row.username = params[1];
      row.updated_at = new Date();
      return { rows: [row], rowCount: 1 };
    }

    // 24b. Increment session_version (instant logout-all / password reset invalidation)
    if (q.startsWith('UPDATE public.users SET session_version =')) {
      const row = store.users.find((r) => r.id === params[0]);
      if (row) {
        row.session_version = Number(row.session_version || 0) + 1;
        row.updated_at = new Date();
      }
      return { rows: [], rowCount: row ? 1 : 0 };
    }

    // 25. Insert user_session
    if (q.startsWith('INSERT INTO public.user_sessions')) {
      const [user_id, refresh_token_hash, expires_at] = params;
      const row = {
        id: crypto.randomUUID(),
        user_id,
        refresh_token_hash,
        expires_at,
        revoked_at: null,
        created_at: new Date(),
      };
      store.user_sessions.push(row);
      return { rows: [row], rowCount: 1 };
    }

    // 26. Lookup session by refresh_token_hash
    if (q.includes('FROM public.user_sessions WHERE refresh_token_hash = $1')) {
      const rows = store.user_sessions.filter((r) => r.refresh_token_hash === params[0]);
      return { rows, rowCount: rows.length };
    }

    // 27. Revoke session by hash
    if (q.startsWith('UPDATE public.user_sessions SET revoked_at = NOW() WHERE refresh_token_hash = $1')) {
      const row = store.user_sessions.find(
        (r) => r.refresh_token_hash === params[0] && r.revoked_at === null
      );
      if (row) row.revoked_at = new Date();
      return { rows: [], rowCount: row ? 1 : 0 };
    }

    // 28. Revoke session by id
    if (q.startsWith('UPDATE public.user_sessions SET revoked_at = NOW() WHERE id = $1')) {
      const row = store.user_sessions.find((r) => r.id === params[0]);
      if (row) row.revoked_at = new Date();
      return { rows: [], rowCount: row ? 1 : 0 };
    }

    // 29. Revoke all sessions by user_id
    if (q.startsWith('UPDATE public.user_sessions SET revoked_at = NOW() WHERE user_id = $1')) {
      let count = 0;
      for (const r of store.user_sessions) {
        if (r.user_id === params[0] && r.revoked_at === null) {
          r.revoked_at = new Date();
          count++;
        }
      }
      return { rows: [], rowCount: count };
    }

    throw new Error(`Unhandled SQL in test adapter: ${q}`);
  }

  return {
    store,
    query: executeQuery,
    connect: async () => ({
      query: executeQuery,
      release: () => {},
    }),
  };
}

describe('Aura Stream Authentication System API Tests', () => {
  let mockPool;
  let sentEmails;

  beforeEach(() => {
    mockPool = createInMemoryPgPool();
    db.setPool(mockPool);
    sentEmails = [];
    emailService.setEmailTransport({
      sendMail: async (mail) => {
        const otpMatch = String(mail.text || '').match(/\b(\d{6})\b/);
        sentEmails.push({
          to: mail.to,
          subject: mail.subject,
          otp: otpMatch ? otpMatch[1] : null,
        });
        return { messageId: 'test-msg-id' };
      },
    });
  });

  const validSignupPayload = {
    fullName: 'Pavan Kumar',
    username: 'pavan_stream',
    email: 'pavan@aurastream.tv',
    password: 'CinemaUser@2026',
    confirmPassword: 'CinemaUser@2026',
  };

  async function createVerifiedUser(tag = 'default') {
    const payload = {
      fullName: 'Pavan Kumar',
      username: `pavan_${tag}`,
      email: `pavan_${tag}@aurastream.tv`,
      password: 'CinemaUser@2026',
      confirmPassword: 'CinemaUser@2026',
    };
    await request(app).post('/api/auth/signup').send(payload);
    const otp = sentEmails[sentEmails.length - 1].otp;
    const verifyRes = await request(app).post('/api/auth/verify-signup-otp').send({
      email: payload.email,
      otp,
    });
    return { ...verifyRes.body.data, payload };
  }

  it('Signup: succeeds with valid details & email OTP verification creates verified user + tokens', async () => {
    const res = await request(app).post('/api/auth/signup').send(validSignupPayload);
    assert.equal(res.status, 201);
    assert.equal(res.body.success, true);
    assert.equal(mockPool.store.pending_signups.length, 1);
    assert.equal(mockPool.store.users.length, 0);
    assert.equal(sentEmails.length, 1);
    assert.match(sentEmails[0].otp, /^\d{6}$/);

    const verifyRes = await request(app).post('/api/auth/verify-signup-otp').send({
      email: validSignupPayload.email,
      otp: sentEmails[0].otp,
    });
    assert.equal(verifyRes.status, 201);
    assert.ok(verifyRes.body.data.accessToken);
    assert.ok(verifyRes.body.data.refreshToken);
    assert.equal(mockPool.store.users.length, 1);
    assert.equal(mockPool.store.pending_signups.length, 0);
  });

  it('Signup: rejects invalid email, weak password, mismatch, duplicate email/username & concurrent signup', async () => {
    const badEmail = await request(app)
      .post('/api/auth/signup')
      .send({ ...validSignupPayload, email: 'not-an-email' });
    assert.equal(badEmail.status, 400);

    const weakPw = await request(app)
      .post('/api/auth/signup')
      .send({ ...validSignupPayload, password: 'weak', confirmPassword: 'weak' });
    assert.equal(weakPw.status, 400);

    const mismatch = await request(app)
      .post('/api/auth/signup')
      .send({ ...validSignupPayload, confirmPassword: 'Different@2026' });
    assert.equal(mismatch.status, 400);

    // Concurrent signup for same email/username
    const [r1, r2] = await Promise.all([
      request(app).post('/api/auth/signup').send(validSignupPayload),
      request(app).post('/api/auth/signup').send(validSignupPayload),
    ]);
    assert.deepEqual([r1.status, r2.status].sort(), [201, 409]);

    // Verify user then check duplicate email & username against users table
    await request(app).post('/api/auth/verify-signup-otp').send({
      email: validSignupPayload.email,
      otp: sentEmails[0].otp,
    });

    const dupEmail = await request(app)
      .post('/api/auth/signup')
      .send({ ...validSignupPayload, username: 'another_user' });
    assert.equal(dupEmail.status, 409);

    const dupUsername = await request(app)
      .post('/api/auth/signup')
      .send({ ...validSignupPayload, email: 'other@aurastream.tv' });
    assert.equal(dupUsername.status, 409);
  });

  it('OTP Verification: handles incorrect, expired, reused OTP and resend cooldown + invalidation', async () => {
    await request(app).post('/api/auth/signup').send(validSignupPayload);
    const firstOtp = sentEmails[0].otp;

    // Incorrect OTP
    const wrongOtp = firstOtp === '111111' ? '222222' : '111111';
    const wrongRes = await request(app)
      .post('/api/auth/verify-signup-otp')
      .send({ email: validSignupPayload.email, otp: wrongOtp });
    assert.equal(wrongRes.status, 400);
    assert.match(wrongRes.body.message, /4 attempt/i);

    // Resend cooldown active within 60s
    const tooSoon = await request(app)
      .post('/api/auth/resend-signup-otp')
      .send({ email: validSignupPayload.email });
    assert.equal(tooSoon.status, 429);

    // Simulate > 60s elapsed & resend -> invalidates first OTP
    mockPool.store.email_otps[0].created_at = new Date(Date.now() - 65 * 1000);
    const resendOk = await request(app)
      .post('/api/auth/resend-signup-otp')
      .send({ email: validSignupPayload.email });
    assert.equal(resendOk.status, 200);
    assert.equal(sentEmails.length, 2);

    // Old OTP no longer works
    const staleRes = await request(app)
      .post('/api/auth/verify-signup-otp')
      .send({ email: validSignupPayload.email, otp: firstOtp });
    assert.equal(staleRes.status, 400);

    // Simulate expiry on second OTP
    const latestOtpRow = mockPool.store.email_otps[mockPool.store.email_otps.length - 1];
    latestOtpRow.expires_at = new Date(Date.now() - 1000);
    const expiredRes = await request(app)
      .post('/api/auth/verify-signup-otp')
      .send({ email: validSignupPayload.email, otp: sentEmails[1].otp });
    assert.equal(expiredRes.status, 400);
    assert.equal(expiredRes.body.code, 'OTP_EXPIRED');

    // Fresh resend -> verify -> reuse should fail
    latestOtpRow.created_at = new Date(Date.now() - 65 * 1000);
    await request(app)
      .post('/api/auth/resend-signup-otp')
      .send({ email: validSignupPayload.email });
    const thirdOtp = sentEmails[2].otp;

    const okVerify = await request(app)
      .post('/api/auth/verify-signup-otp')
      .send({ email: validSignupPayload.email, otp: thirdOtp });
    assert.equal(okVerify.status, 201);

    const reuseRes = await request(app)
      .post('/api/auth/verify-signup-otp')
      .send({ email: validSignupPayload.email, otp: thirdOtp });
    assert.equal(reuseRes.status, 400);
  });

  it('Login & Sessions: supports email/username login, rejects bad/unverified/blocked, rotates refresh tokens & checks protected routes', async () => {
    const tokens = await createVerifiedUser('login');
    const userPayload = tokens.payload;

    // Email login
    const emailLogin = await request(app).post('/api/auth/login').send({
      identifier: userPayload.email,
      password: userPayload.password,
    });
    assert.equal(emailLogin.status, 200);

    // Username login
    const usernameLogin = await request(app).post('/api/auth/login').send({
      identifier: userPayload.username,
      password: userPayload.password,
    });
    assert.equal(usernameLogin.status, 200);

    // Wrong password & unknown user
    const wrongPass = await request(app).post('/api/auth/login').send({
      identifier: userPayload.email,
      password: 'WrongPassword@1',
    });
    assert.equal(wrongPass.status, 401);

    const unknownUser = await request(app).post('/api/auth/login').send({
      identifier: 'nobody@aurastream.tv',
      password: userPayload.password,
    });
    assert.equal(unknownUser.status, 401);

    // Expired access token rejected on profile
    const expiredJwt = jwt.sign(
      { sub: tokens.user.id, email: tokens.user.email, type: 'access' },
      env.jwtAccessSecret,
      { expiresIn: -10 }
    );
    const expiredProfile = await request(app)
      .get('/api/users/profile')
      .set('Authorization', `Bearer ${expiredJwt}`);
    assert.equal(expiredProfile.status, 401);

    // Valid access token succeeds on profile
    const profileOk = await request(app)
      .get('/api/users/profile')
      .set('Authorization', `Bearer ${tokens.accessToken}`);
    assert.equal(profileOk.status, 200);
    assert.equal(profileOk.body.data.user.username, userPayload.username);

    // Refresh token rotation
    const refreshRes = await request(app)
      .post('/api/auth/refresh-token')
      .send({ refreshToken: tokens.refreshToken });
    assert.equal(refreshRes.status, 200);
    const rotatedRefresh = refreshRes.body.data.refreshToken;
    assert.notEqual(rotatedRefresh, tokens.refreshToken);

    // Reusing old refresh token fails (revoked after rotation)
    const oldRefreshReuse = await request(app)
      .post('/api/auth/refresh-token')
      .send({ refreshToken: tokens.refreshToken });
    assert.equal(oldRefreshReuse.status, 401);

    // Invalid refresh token fails
    const badRefresh = await request(app)
      .post('/api/auth/refresh-token')
      .send({ refreshToken: 'completely-fake-refresh-token' });
    assert.equal(badRefresh.status, 401);

    // Logout revokes current rotated session
    await request(app)
      .post('/api/auth/logout')
      .send({ refreshToken: rotatedRefresh });
    const revokedRes = await request(app)
      .post('/api/auth/refresh-token')
      .send({ refreshToken: rotatedRefresh });
    assert.equal(revokedRes.status, 401);

    // Sign in again and verify /api/auth/logout-all immediately invalidates the access JWT too
    const loginAgain = await request(app)
      .post('/api/auth/login')
      .send({ identifier: userPayload.email, password: userPayload.password });
    assert.equal(loginAgain.status, 200);
    const activeToken = loginAgain.body.data.accessToken;

    const logoutAllRes = await request(app)
      .post('/api/auth/logout-all')
      .set('Authorization', `Bearer ${activeToken}`);
    assert.equal(logoutAllRes.status, 200);
    assert.equal(logoutAllRes.body.success, true);

    const afterLogoutAll = await request(app)
      .get('/api/users/profile')
      .set('Authorization', `Bearer ${activeToken}`);
    assert.equal(afterLogoutAll.status, 401);
    assert.equal(afterLogoutAll.body.code, 'SESSION_REVOKED');

    // Blocked & unverified user rejections
    mockPool.store.users[0].account_status = 'blocked';
    const blockedLogin = await request(app).post('/api/auth/login').send({
      identifier: userPayload.email,
      password: userPayload.password,
    });
    assert.equal(blockedLogin.status, 403);

    mockPool.store.users[0].account_status = 'active';
    mockPool.store.users[0].is_email_verified = false;
    const unverifiedLogin = await request(app).post('/api/auth/login').send({
      identifier: userPayload.email,
      password: userPayload.password,
    });
    assert.equal(unverifiedLogin.status, 403);
  });

  it('Forgot & Reset Password: generic unknown email, reset OTP flow, revokes all sessions & invalidates old password', async () => {
    const tokens = await createVerifiedUser('reset');
    const userPayload = tokens.payload;

    // Unknown email still returns generic 200
    const unknownReset = await request(app)
      .post('/api/auth/forgot-password')
      .send({ email: 'doesnotexist@aurastream.tv' });
    assert.equal(unknownReset.status, 200);
    assert.equal(sentEmails.length, 1); // no extra mail sent

    // Registered email sends reset OTP
    const forgotRes = await request(app)
      .post('/api/auth/forgot-password')
      .send({ email: userPayload.email });
    assert.equal(forgotRes.status, 200);
    assert.equal(sentEmails.length, 2);
    const resetOtp = sentEmails[1].otp;

    // Incorrect reset OTP rejected
    const wrongOtp = resetOtp === '000000' ? '999999' : '000000';
    const wrongResetVerify = await request(app)
      .post('/api/auth/verify-reset-otp')
      .send({ email: userPayload.email, otp: wrongOtp });
    assert.equal(wrongResetVerify.status, 400);

    // Valid reset OTP returns resetToken
    const okResetVerify = await request(app)
      .post('/api/auth/verify-reset-otp')
      .send({ email: userPayload.email, otp: resetOtp });
    assert.equal(okResetVerify.status, 200);
    const resetToken = okResetVerify.body.data.resetToken;
    assert.ok(resetToken);

    // Complete password reset
    const resetDone = await request(app).post('/api/auth/reset-password').send({
      email: userPayload.email,
      resetToken,
      newPassword: 'NewCinemaUser@2027',
      confirmPassword: 'NewCinemaUser@2027',
    });
    assert.equal(resetDone.status, 200);

    // Reusing reset OTP / resetToken must fail
    const reuseReset = await request(app).post('/api/auth/reset-password').send({
      email: userPayload.email,
      resetToken,
      newPassword: 'AnotherPassword@2027',
      confirmPassword: 'AnotherPassword@2027',
    });
    assert.equal(reuseReset.status, 400);

    // Existing refresh sessions must be revoked
    const revokedAfterReset = await request(app)
      .post('/api/auth/refresh-token')
      .send({ refreshToken: tokens.refreshToken });
    assert.equal(revokedAfterReset.status, 401);

    // Old password no longer works; new password works
    const oldPwLogin = await request(app).post('/api/auth/login').send({
      identifier: userPayload.email,
      password: userPayload.password,
    });
    assert.equal(oldPwLogin.status, 401);

    const newPwLogin = await request(app).post('/api/auth/login').send({
      identifier: userPayload.email,
      password: 'NewCinemaUser@2027',
    });
    assert.equal(newPwLogin.status, 200);
  });

  it('Delete Account requires password, wipes user & sessions, and blocks re-auth', async () => {
    const tokens = await createVerifiedUser('delete');
    const userPayload = tokens.payload;

    // Missing password -> 400
    const missingPw = await request(app)
      .delete('/api/users/account')
      .set('Authorization', `Bearer ${tokens.accessToken}`)
      .send({});
    assert.equal(missingPw.status, 400);

    // Wrong password -> 401 and account remains intact
    const wrongPw = await request(app)
      .delete('/api/users/account')
      .set('Authorization', `Bearer ${tokens.accessToken}`)
      .send({ password: 'WrongPassword@123' });
    assert.equal(wrongPw.status, 401);
    assert.equal(mockPool.store.users.length, 1);

    // Correct password -> 200 and wipes user + sessions
    const okRes = await request(app)
      .delete('/api/users/account')
      .set('Authorization', `Bearer ${tokens.accessToken}`)
      .send({ password: userPayload.password });
    assert.equal(okRes.status, 200);
    assert.equal(okRes.body.success, true);
    assert.equal(mockPool.store.users.length, 0);
    assert.equal(mockPool.store.user_sessions.length, 0);

    // Existing token can no longer access profile
    const afterDeleteProfile = await request(app)
      .get('/api/users/profile')
      .set('Authorization', `Bearer ${tokens.accessToken}`);
    assert.equal(afterDeleteProfile.status, 401);

    // Login with deleted credentials fails
    const afterDeleteLogin = await request(app).post('/api/auth/login').send({
      identifier: userPayload.email,
      password: userPayload.password,
    });
    assert.equal(afterDeleteLogin.status, 401);
  });
});
