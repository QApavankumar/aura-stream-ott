-- ============================================================================
-- AURA STREAM OTT — VIEWER DATA SYNC, SUBSCRIPTIONS & ADMIN USER MANAGEMENT
-- Safe & Idempotent: Run in Supabase Dashboard -> SQL Editor -> New Query
-- Bridges Node.js auth users (`public.users`) with viewer profiles,
-- watchlist, watch_history, user_settings, sessions, and VIP subscriptions.
-- ============================================================================

-- 1. Link viewer tables to Node.js `public.users(id)` via nullable `app_user_id`
ALTER TABLE public.profiles
    ADD COLUMN IF NOT EXISTS app_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE;

ALTER TABLE public.watchlist
    ADD COLUMN IF NOT EXISTS app_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE;

ALTER TABLE public.watch_history
    ADD COLUMN IF NOT EXISTS app_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE,
    ADD COLUMN IF NOT EXISTS season_number INTEGER DEFAULT NULL,
    ADD COLUMN IF NOT EXISTS episode_number INTEGER DEFAULT NULL;

ALTER TABLE public.subscriptions
    ADD COLUMN IF NOT EXISTS app_user_id UUID REFERENCES public.users(id) ON DELETE CASCADE;

CREATE INDEX IF NOT EXISTS idx_profiles_app_user_id ON public.profiles(app_user_id);
CREATE INDEX IF NOT EXISTS idx_watchlist_app_user_id ON public.watchlist(app_user_id);
CREATE INDEX IF NOT EXISTS idx_watch_history_app_user_id ON public.watch_history(app_user_id);
CREATE INDEX IF NOT EXISTS idx_subscriptions_app_user_id ON public.subscriptions(app_user_id);

-- 2. Track human-readable device name on user_sessions
ALTER TABLE public.user_sessions
    ADD COLUMN IF NOT EXISTS device_name TEXT NOT NULL DEFAULT 'Web / Desktop Browser';

-- 3. Extend user_settings & create app_user_settings for Node.js users
ALTER TABLE public.user_settings
    ADD COLUMN IF NOT EXISTS subtitle_language TEXT DEFAULT 'Off',
    ADD COLUMN IF NOT EXISTS auto_play_next BOOLEAN DEFAULT TRUE,
    ADD COLUMN IF NOT EXISTS auto_play_previews BOOLEAN DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS maturity_rating TEXT DEFAULT '18+ (TV-MA)';

CREATE TABLE IF NOT EXISTS public.app_user_settings (
    user_id UUID PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
    streaming_quality TEXT NOT NULL DEFAULT 'Auto 4K HDR',
    subtitle_language TEXT NOT NULL DEFAULT 'Off',
    spatial_audio BOOLEAN NOT NULL DEFAULT TRUE,
    hardware_acceleration BOOLEAN NOT NULL DEFAULT TRUE,
    auto_play_next BOOLEAN NOT NULL DEFAULT TRUE,
    auto_play_previews BOOLEAN NOT NULL DEFAULT FALSE,
    maturity_rating TEXT NOT NULL DEFAULT '18+ (TV-MA)',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.app_user_settings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.app_user_settings FROM anon, authenticated;

-- 4. Update Admin Overview & Users Overview to include Node.js `public.users`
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

  SELECT COALESCE(jsonb_agg(row_to_json(combined)), '[]'::jsonb)
  INTO res
  FROM (
    SELECT
      u.id,
      COALESCE(u.email, u.phone, 'User') AS identifier,
      u.email,
      u.phone,
      u.created_at,
      'supabase'::text AS source,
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

    UNION ALL

    SELECT
      au.id,
      COALESCE(au.email, au.username, 'User') AS identifier,
      au.email,
      au.username AS phone,
      au.created_at,
      'app'::text AS source,
      COALESCE(r.role, 'user') AS role,
      (SELECT count(*) FROM public.profiles p WHERE p.app_user_id = au.id) AS profile_count,
      (SELECT count(*) FROM public.watch_history h WHERE h.app_user_id = au.id) AS watch_count,
      COALESCE(s.plan, 'free') AS subscription_plan,
      COALESCE(s.status, 'inactive') AS subscription_status,
      s.expires_at,
      au.account_status
    FROM public.users au
    LEFT JOIN public.user_roles r ON r.user_id = au.id
    LEFT JOIN LATERAL (
      SELECT plan, status, expires_at
      FROM public.subscriptions sub
      WHERE sub.app_user_id = au.id
      ORDER BY sub.created_at DESC
      LIMIT 1
    ) s ON true

    ORDER BY created_at DESC
  ) combined;

  RETURN res;
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_get_users_overview() TO authenticated;

-- 5. Update Admin VIP subscription RPC to support both `user_id` and `app_user_id`
CREATE OR REPLACE FUNCTION public.admin_set_user_subscription(
  target_user_id uuid,
  new_plan text,
  new_status text,
  days_valid integer DEFAULT 30
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  is_app_user boolean;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Forbidden: Admin access required' USING ERRCODE = '42501';
  END IF;

  SELECT EXISTS (SELECT 1 FROM public.users WHERE id = target_user_id) INTO is_app_user;

  IF is_app_user THEN
    DELETE FROM public.subscriptions WHERE app_user_id = target_user_id;
    INSERT INTO public.subscriptions (app_user_id, plan, status, provider, expires_at)
    VALUES (
      target_user_id,
      new_plan,
      new_status,
      'admin_manual',
      now() + make_interval(days => GREATEST(days_valid, 1))
    );
  ELSE
    DELETE FROM public.subscriptions WHERE user_id = target_user_id;
    INSERT INTO public.subscriptions (user_id, plan, status, provider, expires_at)
    VALUES (
      target_user_id,
      new_plan,
      new_status,
      'admin_manual',
      now() + make_interval(days => GREATEST(days_valid, 1))
    );
  END IF;
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_set_user_subscription(uuid, text, text, integer) TO authenticated;

-- 6. Admin Block / Unblock Account RPC
CREATE OR REPLACE FUNCTION public.admin_set_user_account_status(
  target_user_id uuid,
  source_type text,
  new_status text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Forbidden: Admin access required' USING ERRCODE = '42501';
  END IF;

  IF new_status NOT IN ('active', 'blocked') THEN
    RAISE EXCEPTION 'Invalid account status: %', new_status;
  END IF;

  IF source_type = 'app' THEN
    UPDATE public.users
    SET account_status = new_status
    WHERE id = target_user_id;

    IF new_status = 'blocked' THEN
      UPDATE public.user_sessions
      SET revoked_at = NOW()
      WHERE user_id = target_user_id AND revoked_at IS NULL;
    END IF;
  ELSE
    UPDATE auth.users
    SET banned_until = CASE
      WHEN new_status = 'blocked' THEN now() + interval '100 years'
      ELSE NULL
    END
    WHERE id = target_user_id;
  END IF;
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_set_user_account_status(uuid, text, text) TO authenticated;

-- 7. Update Admin Overview & Recent Activity RPCs to count both auth.users & public.users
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
    'total_users', (
      (SELECT count(*) FROM auth.users) +
      (SELECT count(*) FROM public.users)
    ),
    'total_profiles', (SELECT count(*) FROM public.profiles),
    'total_watchlist_saves', (SELECT count(*) FROM public.watchlist),
    'total_watch_history', (SELECT count(*) FROM public.watch_history),
    'active_vip_subscriptions', (
      SELECT count(*) FROM public.subscriptions
      WHERE status = 'active'
        AND plan <> 'free'
        AND (expires_at IS NULL OR expires_at > now())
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
      COALESCE(appu.email, appu.username, au.email, au.phone, 'Guest') AS user_email,
      h.movie_id,
      m.title AS movie_title,
      COALESCE(h.progress, 0.0) AS progress_fraction,
      h.remaining_time,
      h.updated_at
    FROM public.watch_history h
    LEFT JOIN public.movies m ON m.id = h.movie_id
    LEFT JOIN public.profiles p ON p.id = h.profile_id
    LEFT JOIN auth.users au ON au.id = h.user_id
    LEFT JOIN public.users appu ON appu.id = h.app_user_id
    ORDER BY h.updated_at DESC
    LIMIT 20
  ) a_row;

  RETURN res;
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_get_recent_activity() TO authenticated;
