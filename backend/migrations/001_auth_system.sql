-- ============================================================================
-- AURA STREAM OTT — PRODUCTION AUTHENTICATION DATABASE MIGRATION (ADDITIVE)
-- Safe to run against existing PostgreSQL / Supabase database.
-- Uses TIMESTAMPTZ, case-insensitive uniqueness, FKs, and indexes.
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- 1. USERS TABLE (Application Authentication Users)
CREATE TABLE IF NOT EXISTS public.users (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    full_name TEXT NOT NULL,
    username TEXT NOT NULL,
    email TEXT NOT NULL,
    password_hash TEXT NOT NULL,
    is_email_verified BOOLEAN NOT NULL DEFAULT FALSE,
    account_status TEXT NOT NULL DEFAULT 'active'
        CHECK (account_status IN ('active', 'blocked', 'deactivated')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_users_email_lower_unique
    ON public.users (LOWER(email));

CREATE UNIQUE INDEX IF NOT EXISTS idx_users_username_lower_unique
    ON public.users (LOWER(username));

-- Auto-update updated_at trigger
CREATE OR REPLACE FUNCTION public.set_auth_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_users_updated_at ON public.users;
CREATE TRIGGER trg_users_updated_at
    BEFORE UPDATE ON public.users
    FOR EACH ROW
    EXECUTE FUNCTION public.set_auth_updated_at();

-- 2. PENDING SIGNUPS TABLE (Pre-OTP verification staging)
CREATE TABLE IF NOT EXISTS public.pending_signups (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    full_name TEXT NOT NULL,
    username TEXT NOT NULL,
    email TEXT NOT NULL,
    password_hash TEXT NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_pending_signups_email_lower_unique
    ON public.pending_signups (LOWER(email));

CREATE UNIQUE INDEX IF NOT EXISTS idx_pending_signups_username_lower_unique
    ON public.pending_signups (LOWER(username));

CREATE INDEX IF NOT EXISTS idx_pending_signups_expires_at
    ON public.pending_signups (expires_at);

-- 3. EMAIL OTPS TABLE (Hashed OTPs for signup_verification & password_reset)
CREATE TABLE IF NOT EXISTS public.email_otps (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    email TEXT NOT NULL,
    otp_hash TEXT NOT NULL,
    purpose TEXT NOT NULL
        CHECK (purpose IN ('signup_verification', 'password_reset')),
    expires_at TIMESTAMPTZ NOT NULL,
    attempts INTEGER NOT NULL DEFAULT 0,
    used_at TIMESTAMPTZ DEFAULT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_email_otps_lookup
    ON public.email_otps (LOWER(email), purpose, used_at, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_email_otps_expires_at
    ON public.email_otps (expires_at);

-- 4. USER SESSIONS TABLE (Hashed Refresh Tokens & Revocation Tracking)
CREATE TABLE IF NOT EXISTS public.user_sessions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    refresh_token_hash TEXT NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    revoked_at TIMESTAMPTZ DEFAULT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_user_sessions_token_hash_unique
    ON public.user_sessions (refresh_token_hash);

CREATE INDEX IF NOT EXISTS idx_user_sessions_user_id_active
    ON public.user_sessions (user_id, revoked_at, expires_at);

-- 5. LOCK DOWN PUBLIC API ACCESS (Enable RLS with no client policies)
-- Your Node.js backend connects as `postgres` (bypasses RLS), while Supabase's
-- public `anon`/`authenticated` Data API keys cannot read password or OTP hashes.
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pending_signups ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.email_otps ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_sessions ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.users, public.pending_signups, public.email_otps, public.user_sessions
    FROM anon, authenticated;
