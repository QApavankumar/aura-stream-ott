-- ============================================================================
-- AURA STREAM OTT — RAZORPAY SUBSCRIPTIONS & TRANSACTIONS MIGRATION
-- Safe & Idempotent: Run in Supabase Dashboard -> SQL Editor -> New Query
-- Supports Mobile Free, Super, and Premium 4K across Monthly / Quarterly / Annual
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- 1. Ensure public.subscriptions exists with full tier & Razorpay columns
CREATE TABLE IF NOT EXISTS public.subscriptions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    app_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE,
    plan TEXT NOT NULL DEFAULT 'mobile_free',
    billing_cycle TEXT NOT NULL DEFAULT 'quarterly',
    status TEXT NOT NULL DEFAULT 'inactive',
    provider TEXT NOT NULL DEFAULT 'razorpay',
    amount NUMERIC(10,2) NOT NULL DEFAULT 0,
    currency TEXT NOT NULL DEFAULT 'INR',
    max_quality TEXT NOT NULL DEFAULT '720p HD',
    max_screens INTEGER NOT NULL DEFAULT 1,
    is_ad_free BOOLEAN NOT NULL DEFAULT FALSE,
    order_id TEXT,
    payment_id TEXT,
    expires_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.subscriptions
    ALTER COLUMN user_id DROP NOT NULL;

ALTER TABLE public.subscriptions
    DROP CONSTRAINT IF EXISTS subscriptions_plan_check,
    DROP CONSTRAINT IF EXISTS subscriptions_status_check;

ALTER TABLE public.subscriptions
    ADD CONSTRAINT subscriptions_status_check
    CHECK (status IN ('active', 'inactive', 'cancelled', 'expired', 'trialing'));

ALTER TABLE public.subscriptions
    ADD COLUMN IF NOT EXISTS app_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE,
    ADD COLUMN IF NOT EXISTS billing_cycle TEXT NOT NULL DEFAULT 'quarterly',
    ADD COLUMN IF NOT EXISTS amount NUMERIC(10,2) NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS currency TEXT NOT NULL DEFAULT 'INR',
    ADD COLUMN IF NOT EXISTS max_quality TEXT NOT NULL DEFAULT '720p HD',
    ADD COLUMN IF NOT EXISTS max_screens INTEGER NOT NULL DEFAULT 1,
    ADD COLUMN IF NOT EXISTS is_ad_free BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS order_id TEXT,
    ADD COLUMN IF NOT EXISTS payment_id TEXT,
    ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

CREATE INDEX IF NOT EXISTS idx_subscriptions_app_user_id ON public.subscriptions(app_user_id);
CREATE INDEX IF NOT EXISTS idx_subscriptions_user_id ON public.subscriptions(user_id);
CREATE INDEX IF NOT EXISTS idx_subscriptions_status_expires ON public.subscriptions(status, expires_at);

-- 2. Ensure public.transactions exists for Razorpay orders, verification, and invoices
CREATE TABLE IF NOT EXISTS public.transactions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    app_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE,
    order_id TEXT,
    payment_id TEXT,
    signature TEXT,
    plan TEXT NOT NULL,
    billing_cycle TEXT NOT NULL DEFAULT 'quarterly',
    amount NUMERIC(10,2) NOT NULL DEFAULT 0,
    currency TEXT NOT NULL DEFAULT 'INR',
    status TEXT NOT NULL DEFAULT 'created',
    provider TEXT NOT NULL DEFAULT 'razorpay',
    receipt TEXT,
    error_message TEXT,
    paid_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.transactions
    ALTER COLUMN user_id DROP NOT NULL;

ALTER TABLE public.transactions
    DROP CONSTRAINT IF EXISTS transactions_status_check;

ALTER TABLE public.transactions
    ADD CONSTRAINT transactions_status_check
    CHECK (status IN ('created', 'pending', 'succeeded', 'failed', 'refunded'));

ALTER TABLE public.transactions
    ADD COLUMN IF NOT EXISTS app_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE,
    ADD COLUMN IF NOT EXISTS order_id TEXT,
    ADD COLUMN IF NOT EXISTS payment_id TEXT,
    ADD COLUMN IF NOT EXISTS signature TEXT,
    ADD COLUMN IF NOT EXISTS plan TEXT NOT NULL DEFAULT 'super',
    ADD COLUMN IF NOT EXISTS billing_cycle TEXT NOT NULL DEFAULT 'quarterly',
    ADD COLUMN IF NOT EXISTS amount NUMERIC(10,2) NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS currency TEXT NOT NULL DEFAULT 'INR',
    ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'created',
    ADD COLUMN IF NOT EXISTS provider TEXT NOT NULL DEFAULT 'razorpay',
    ADD COLUMN IF NOT EXISTS receipt TEXT,
    ADD COLUMN IF NOT EXISTS error_message TEXT,
    ADD COLUMN IF NOT EXISTS paid_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS refund_id TEXT,
    ADD COLUMN IF NOT EXISTS refund_amount NUMERIC(10,2) DEFAULT 0,
    ADD COLUMN IF NOT EXISTS refund_reason TEXT,
    ADD COLUMN IF NOT EXISTS refunded_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS refunded_by UUID,
    ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

CREATE INDEX IF NOT EXISTS idx_transactions_app_user_id ON public.transactions(app_user_id);
CREATE INDEX IF NOT EXISTS idx_transactions_user_id ON public.transactions(user_id);
CREATE UNIQUE INDEX IF NOT EXISTS uq_transactions_order_id
    ON public.transactions(order_id) WHERE order_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_transactions_status ON public.transactions(status);

-- 3. Lock down direct client writes; backend (postgres role) & admin RPCs manage payments
ALTER TABLE public.transactions ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Users can view own transactions" ON public.transactions;
CREATE POLICY "Users can view own transactions"
    ON public.transactions
    FOR SELECT
    TO authenticated
    USING (auth.uid() = user_id);
REVOKE INSERT, UPDATE, DELETE ON public.transactions FROM anon, authenticated;
