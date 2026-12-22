const { query } = require('./db');
const env = require('./env');

const VIEWER_SYNC_STATEMENTS = [
  `ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS app_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE`,
  `ALTER TABLE public.watchlist ADD COLUMN IF NOT EXISTS app_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE`,
  `ALTER TABLE public.watch_history ADD COLUMN IF NOT EXISTS app_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE`,
  `ALTER TABLE public.watch_history ADD COLUMN IF NOT EXISTS season_number INTEGER DEFAULT NULL`,
  `ALTER TABLE public.watch_history ADD COLUMN IF NOT EXISTS episode_number INTEGER DEFAULT NULL`,
  `ALTER TABLE public.subscriptions ADD COLUMN IF NOT EXISTS app_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE`,
  `ALTER TABLE public.subscriptions ALTER COLUMN user_id DROP NOT NULL`,
  `ALTER TABLE public.subscriptions DROP CONSTRAINT IF EXISTS subscriptions_plan_check`,
  `ALTER TABLE public.subscriptions DROP CONSTRAINT IF EXISTS subscriptions_status_check`,
  `ALTER TABLE public.subscriptions ADD CONSTRAINT subscriptions_status_check CHECK (status IN ('active', 'inactive', 'cancelled', 'expired', 'trialing'))`,
  `CREATE INDEX IF NOT EXISTS idx_profiles_app_user_id ON public.profiles(app_user_id)`,
  `CREATE INDEX IF NOT EXISTS idx_watchlist_app_user_id ON public.watchlist(app_user_id)`,
  `CREATE INDEX IF NOT EXISTS idx_watch_history_app_user_id ON public.watch_history(app_user_id)`,
  `CREATE INDEX IF NOT EXISTS idx_subscriptions_app_user_id ON public.subscriptions(app_user_id)`,
  `ALTER TABLE public.subscriptions ADD COLUMN IF NOT EXISTS billing_cycle TEXT NOT NULL DEFAULT 'quarterly'`,
  `ALTER TABLE public.subscriptions ADD COLUMN IF NOT EXISTS amount NUMERIC(10,2) NOT NULL DEFAULT 0`,
  `ALTER TABLE public.subscriptions ADD COLUMN IF NOT EXISTS currency TEXT NOT NULL DEFAULT 'INR'`,
  `ALTER TABLE public.subscriptions ADD COLUMN IF NOT EXISTS max_quality TEXT NOT NULL DEFAULT '720p HD'`,
  `ALTER TABLE public.subscriptions ADD COLUMN IF NOT EXISTS max_screens INTEGER NOT NULL DEFAULT 1`,
  `ALTER TABLE public.subscriptions ADD COLUMN IF NOT EXISTS is_ad_free BOOLEAN NOT NULL DEFAULT FALSE`,
  `ALTER TABLE public.subscriptions ADD COLUMN IF NOT EXISTS order_id TEXT`,
  `ALTER TABLE public.subscriptions ADD COLUMN IF NOT EXISTS payment_id TEXT`,
  `ALTER TABLE public.subscriptions ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()`,
  `CREATE TABLE IF NOT EXISTS public.transactions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID,
    app_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE,
    order_id TEXT,
    payment_id TEXT,
    signature TEXT,
    plan TEXT NOT NULL DEFAULT 'super',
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
  )`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS app_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE`,
  `ALTER TABLE public.transactions ALTER COLUMN user_id DROP NOT NULL`,
  `ALTER TABLE public.transactions DROP CONSTRAINT IF EXISTS transactions_status_check`,
  `ALTER TABLE public.transactions ADD CONSTRAINT transactions_status_check CHECK (status IN ('created', 'pending', 'succeeded', 'failed', 'refunded'))`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS order_id TEXT`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS payment_id TEXT`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS signature TEXT`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS plan TEXT NOT NULL DEFAULT 'super'`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS billing_cycle TEXT NOT NULL DEFAULT 'quarterly'`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS amount NUMERIC(10,2) NOT NULL DEFAULT 0`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS currency TEXT NOT NULL DEFAULT 'INR'`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'created'`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS provider TEXT NOT NULL DEFAULT 'razorpay'`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS receipt TEXT`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS error_message TEXT`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS paid_at TIMESTAMPTZ`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS refund_id TEXT`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS refund_amount NUMERIC(10,2) DEFAULT 0`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS refund_reason TEXT`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS refunded_at TIMESTAMPTZ`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS refunded_by UUID`,
  `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()`,
  `CREATE INDEX IF NOT EXISTS idx_transactions_app_user_id ON public.transactions(app_user_id)`,
  `CREATE UNIQUE INDEX IF NOT EXISTS uq_transactions_order_id ON public.transactions(order_id) WHERE order_id IS NOT NULL`,
  `ALTER TABLE public.user_sessions ADD COLUMN IF NOT EXISTS device_name TEXT NOT NULL DEFAULT 'Web / Desktop Browser'`,
  `ALTER TABLE public.users ADD COLUMN IF NOT EXISTS session_version INTEGER NOT NULL DEFAULT 0`,
  `ALTER TABLE public.movies ADD COLUMN IF NOT EXISTS mux_asset_id TEXT`,
  `ALTER TABLE public.movies ADD COLUMN IF NOT EXISTS mux_playback_id TEXT`,
  `ALTER TABLE public.movies ADD COLUMN IF NOT EXISTS mux_upload_id TEXT`,
  `ALTER TABLE public.movies ADD COLUMN IF NOT EXISTS mux_status TEXT DEFAULT 'ready'`,
  `ALTER TABLE public.episodes ADD COLUMN IF NOT EXISTS mux_asset_id TEXT`,
  `ALTER TABLE public.episodes ADD COLUMN IF NOT EXISTS mux_playback_id TEXT`,
  `ALTER TABLE public.episodes ADD COLUMN IF NOT EXISTS mux_upload_id TEXT`,
  `ALTER TABLE public.episodes ADD COLUMN IF NOT EXISTS mux_status TEXT DEFAULT 'ready'`,
  `CREATE TABLE IF NOT EXISTS public.app_user_settings (
    user_id UUID PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
    streaming_quality TEXT NOT NULL DEFAULT 'Auto 4K HDR',
    subtitle_language TEXT NOT NULL DEFAULT 'Off',
    spatial_audio BOOLEAN NOT NULL DEFAULT TRUE,
    hardware_acceleration BOOLEAN NOT NULL DEFAULT TRUE,
    auto_play_next BOOLEAN NOT NULL DEFAULT TRUE,
    auto_play_previews BOOLEAN NOT NULL DEFAULT FALSE,
    maturity_rating TEXT NOT NULL DEFAULT '18+ (TV-MA)',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
  )`,
];

async function ensureViewerSyncSchema() {
  if (!env.databaseUrl) return;
  for (const sql of VIEWER_SYNC_STATEMENTS) {
    try {
      await query(sql);
    } catch (err) {
      console.warn('[schema-sync] Warning running migration step:', err.message);
    }
  }
}

module.exports = { ensureViewerSyncSchema };
