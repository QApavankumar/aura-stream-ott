const { query } = require('./db');
const env = require('./env');

const VIEWER_SYNC_STATEMENTS = [
  `ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS app_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE`,
  `ALTER TABLE public.watchlist ADD COLUMN IF NOT EXISTS app_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE`,
  `ALTER TABLE public.watch_history ADD COLUMN IF NOT EXISTS app_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE`,
  `ALTER TABLE public.watch_history ADD COLUMN IF NOT EXISTS season_number INTEGER DEFAULT NULL`,
  `ALTER TABLE public.watch_history ADD COLUMN IF NOT EXISTS episode_number INTEGER DEFAULT NULL`,
  `ALTER TABLE public.subscriptions ADD COLUMN IF NOT EXISTS app_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE`,
  `CREATE INDEX IF NOT EXISTS idx_profiles_app_user_id ON public.profiles(app_user_id)`,
  `CREATE INDEX IF NOT EXISTS idx_watchlist_app_user_id ON public.watchlist(app_user_id)`,
  `CREATE INDEX IF NOT EXISTS idx_watch_history_app_user_id ON public.watch_history(app_user_id)`,
  `CREATE INDEX IF NOT EXISTS idx_subscriptions_app_user_id ON public.subscriptions(app_user_id)`,
  `ALTER TABLE public.user_sessions ADD COLUMN IF NOT EXISTS device_name TEXT NOT NULL DEFAULT 'Web / Desktop Browser'`,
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
