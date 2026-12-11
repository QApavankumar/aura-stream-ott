-- ============================================================================
-- AURA STREAM OTT — ADDITIVE REDESIGN MIGRATION & RPC ALIGNMENT
-- Safe & Idempotent: Run in Supabase Dashboard -> SQL Editor -> New Query
-- Preserves all existing tables, rows, auth tables, and RLS policies.
-- ============================================================================

-- 1. Additive columns on public.movies for responsive hero & curation
ALTER TABLE public.movies
    ADD COLUMN IF NOT EXISTS mobile_poster_url TEXT DEFAULT NULL,
    ADD COLUMN IF NOT EXISTS tablet_hero_url TEXT DEFAULT NULL,
    ADD COLUMN IF NOT EXISTS mobile_hero_url TEXT DEFAULT NULL,
    ADD COLUMN IF NOT EXISTS trailer_thumbnail_url TEXT DEFAULT NULL,
    ADD COLUMN IF NOT EXISTS video_url TEXT DEFAULT NULL,
    ADD COLUMN IF NOT EXISTS trailer_url TEXT DEFAULT NULL,
    ADD COLUMN IF NOT EXISTS is_vip BOOLEAN DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS is_featured BOOLEAN DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS display_priority INTEGER DEFAULT 100,
    ADD COLUMN IF NOT EXISTS is_published BOOLEAN DEFAULT TRUE,
    ADD COLUMN IF NOT EXISTS cast_crew JSONB DEFAULT '[]'::jsonb;

-- 2. Additive active toggle on public.live_channels
ALTER TABLE public.live_channels
    ADD COLUMN IF NOT EXISTS is_active BOOLEAN DEFAULT TRUE;

-- 3. Platform Settings table (for Admin Settings tab)
CREATE TABLE IF NOT EXISTS public.app_settings (
    key TEXT PRIMARY KEY,
    value JSONB NOT NULL DEFAULT '{}'::jsonb,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.app_settings ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Public Read App Settings" ON public.app_settings;
CREATE POLICY "Public Read App Settings" ON public.app_settings
    FOR SELECT USING (true);

DROP POLICY IF EXISTS "Admin Write App Settings" ON public.app_settings;
CREATE POLICY "Admin Write App Settings" ON public.app_settings
    FOR ALL USING (public.is_admin())
    WITH CHECK (public.is_admin());

GRANT SELECT ON public.app_settings TO anon, authenticated;
GRANT ALL ON public.app_settings TO authenticated;

INSERT INTO public.app_settings (key, value)
VALUES (
    'homepage_config',
    '{"max_hero_items": 5, "show_live_tv_rail": true, "show_trending_rail": true, "maintenance_mode": false}'::jsonb
)
ON CONFLICT (key) DO NOTHING;

-- 4. Aligned Admin Overview & Analytics RPC
CREATE OR REPLACE FUNCTION public.admin_get_overview()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  res jsonb;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Forbidden: Admin access required' USING ERRCODE = '42501';
  END IF;

  SELECT jsonb_build_object(
    'total_movies', (SELECT count(*) FROM public.movies),
    'total_series', (SELECT count(DISTINCT movie_id) FROM public.seasons),
    'hero_movies', (SELECT count(*) FROM public.movies WHERE COALESCE(is_hero, false) = true),
    'popular_4k_movies', (SELECT count(*) FROM public.movies WHERE COALESCE(is_popular_4k, false) = true),
    'vip_movies', (SELECT count(*) FROM public.movies WHERE COALESCE(is_vip, false) = true),
    'total_seasons', (SELECT count(*) FROM public.seasons),
    'total_episodes', (SELECT count(*) FROM public.episodes),
    'total_live_channels', (SELECT count(*) FROM public.live_channels),
    'total_live_programs', (SELECT count(*) FROM public.live_programs),
    'total_users', (SELECT count(*) FROM auth.users),
    'total_profiles', (SELECT count(*) FROM public.profiles),
    'total_watchlist_saves', (SELECT count(*) FROM public.watchlist),
    'total_watch_history', (SELECT count(*) FROM public.watch_history),
    'active_vip_subscriptions', (
      SELECT count(*) FROM public.subscriptions
      WHERE status = 'active' AND plan <> 'free'
    ),
    'total_revenue', COALESCE((
      SELECT sum(amount) FROM public.transactions WHERE status = 'succeeded'
    ), 0),
    'top_watched', COALESCE((
      SELECT jsonb_agg(t) FROM (
        SELECT
          m.id,
          m.title,
          m.poster_url,
          count(DISTINCT w.id) AS watchlist_count,
          count(DISTINCT h.id) AS plays
        FROM public.movies m
        LEFT JOIN public.watchlist w ON w.movie_id = m.id
        LEFT JOIN public.watch_history h ON h.movie_id = m.id
        GROUP BY m.id, m.title, m.poster_url
        ORDER BY (count(DISTINCT h.id) + count(DISTINCT w.id)) DESC, m.title ASC
        LIMIT 6
      ) t
    ), '[]'::jsonb),
    'recently_added', COALESCE((
      SELECT jsonb_agg(r) FROM (
        SELECT id, title, poster_url, year, rating, created_at
        FROM public.movies
        ORDER BY created_at DESC
        LIMIT 5
      ) r
    ), '[]'::jsonb)
  ) INTO res;

  RETURN res;
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_get_overview() TO authenticated;

-- 5. Aligned Admin Users, Roles & Subscriptions RPC
CREATE OR REPLACE FUNCTION public.admin_get_users_overview()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  res jsonb;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Forbidden: Admin access required' USING ERRCODE = '42501';
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(u_row)), '[]'::jsonb)
  INTO res
  FROM (
    SELECT
      u.id,
      COALESCE(u.email, u.phone, 'User') AS identifier,
      u.email,
      u.phone,
      u.created_at,
      u.last_sign_in_at,
      COALESCE(r.role, 'user') AS role,
      (SELECT count(*) FROM public.profiles p WHERE p.user_id = u.id) AS profile_count,
      (SELECT count(*) FROM public.watch_history h WHERE h.user_id = u.id) AS watch_count,
      COALESCE(s.plan, 'free') AS subscription_plan,
      COALESCE(s.status, 'inactive') AS subscription_status,
      s.expires_at,
      CASE
        WHEN u.banned_until IS NOT NULL AND u.banned_until > now() THEN 'blocked'
        ELSE 'active'
      END AS account_status
    FROM auth.users u
    LEFT JOIN public.user_roles r ON r.user_id = u.id
    LEFT JOIN LATERAL (
      SELECT plan, status, expires_at
      FROM public.subscriptions sub
      WHERE sub.user_id = u.id
      ORDER BY sub.created_at DESC
      LIMIT 1
    ) s ON true
    ORDER BY u.created_at DESC
  ) u_row;

  RETURN res;
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_get_users_overview() TO authenticated;

-- 6. Aligned Admin Recent Activity RPC
CREATE OR REPLACE FUNCTION public.admin_get_recent_activity()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  res jsonb;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Forbidden: Admin access required' USING ERRCODE = '42501';
  END IF;

  SELECT COALESCE(jsonb_agg(row_to_json(a_row)), '[]'::jsonb)
  INTO res
  FROM (
    SELECT
      h.id,
      h.profile_id,
      COALESCE(p.name, 'Default') AS profile_name,
      COALESCE(au.email, au.phone, 'Guest') AS user_email,
      h.movie_id,
      m.title AS movie_title,
      COALESCE(h.progress, 0.0) AS progress_fraction,
      h.remaining_time,
      h.updated_at
    FROM public.watch_history h
    LEFT JOIN public.movies m ON m.id = h.movie_id
    LEFT JOIN public.profiles p ON p.id = h.profile_id
    LEFT JOIN auth.users au ON au.id = h.user_id
    ORDER BY h.updated_at DESC
    LIMIT 20
  ) a_row;

  RETURN res;
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_get_recent_activity() TO authenticated;
