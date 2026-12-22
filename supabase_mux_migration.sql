-- ============================================================================
-- AURA STREAM OTT — MUX VIDEO CLOUD & ADAPTIVE HLS MIGRATION
-- Safe & Idempotent: Run in Supabase Dashboard -> SQL Editor -> New Query
-- Adds optional Mux tracking columns while keeping `video_url` for playback.
-- ============================================================================

ALTER TABLE public.movies
    ADD COLUMN IF NOT EXISTS mux_asset_id TEXT,
    ADD COLUMN IF NOT EXISTS mux_playback_id TEXT,
    ADD COLUMN IF NOT EXISTS mux_upload_id TEXT,
    ADD COLUMN IF NOT EXISTS mux_status TEXT DEFAULT 'ready';

ALTER TABLE public.episodes
    ADD COLUMN IF NOT EXISTS mux_asset_id TEXT,
    ADD COLUMN IF NOT EXISTS mux_playback_id TEXT,
    ADD COLUMN IF NOT EXISTS mux_upload_id TEXT,
    ADD COLUMN IF NOT EXISTS mux_status TEXT DEFAULT 'ready';

CREATE INDEX IF NOT EXISTS idx_movies_mux_upload_id ON public.movies(mux_upload_id) WHERE mux_upload_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_movies_mux_asset_id ON public.movies(mux_asset_id) WHERE mux_asset_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_episodes_mux_upload_id ON public.episodes(mux_upload_id) WHERE mux_upload_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_episodes_mux_asset_id ON public.episodes(mux_asset_id) WHERE mux_asset_id IS NOT NULL;
