-- ============================================================================
-- AURA STREAM OTT — ADMIN PORTAL & COMPLETE BACKEND MIGRATION (IDEMPOTENT)
-- Run in Supabase Dashboard -> SQL Editor -> New Query -> Run
-- ============================================================================

-- 1. Ensure schema & table privileges are granted properly
GRANT USAGE ON SCHEMA public TO anon, authenticated;

GRANT SELECT ON
  public.movies,
  public.seasons,
  public.episodes,
  public.live_channels,
  public.live_programs
TO anon, authenticated;

GRANT ALL ON
  public.profiles,
  public.watchlist,
  public.watch_history,
  public.subscriptions,
  public.transactions,
  public.user_roles
TO authenticated;

GRANT INSERT, UPDATE, DELETE ON
  public.movies,
  public.seasons,
  public.episodes,
  public.live_channels,
  public.live_programs
TO authenticated;

GRANT SELECT, INSERT, UPDATE, DELETE ON
  public.watchlist,
  public.watch_history
TO anon;

-- 2. Admin helper check (ensures SECURITY DEFINER + search_path safety)
CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
STABLE
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = auth.uid() AND role = 'admin'
  );
$$;

GRANT EXECUTE ON FUNCTION public.is_admin() TO authenticated;

-- 3. Admin Dashboard Overview & Analytics RPC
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
    'hero_slides', (SELECT count(*) FROM public.movies WHERE is_hero = true),
    'popular_4k', (SELECT count(*) FROM public.movies WHERE is_popular_4k = true),
    'vip_titles', (SELECT count(*) FROM public.movies WHERE COALESCE(is_vip, false) = true),
    'total_seasons', (SELECT count(*) FROM public.seasons),
    'total_episodes', (SELECT count(*) FROM public.episodes),
    'live_channels', (SELECT count(*) FROM public.live_channels),
    'live_programs', (SELECT count(*) FROM public.live_programs),
    'total_users', (SELECT count(*) FROM auth.users),
    'total_profiles', (SELECT count(*) FROM public.profiles),
    'watchlist_saves', (SELECT count(*) FROM public.watchlist),
    'watch_events', (SELECT count(*) FROM public.watch_history),
    'active_vip_subs', (
      SELECT count(*) FROM public.subscriptions
      WHERE status = 'active' AND plan <> 'free'
    ),
    'total_revenue', COALESCE((
      SELECT sum(amount) FROM public.transactions WHERE status = 'succeeded'
    ), 0),
    'top_engaged', COALESCE((
      SELECT jsonb_agg(t) FROM (
        SELECT
          m.id,
          m.title,
          m.poster_url,
          count(DISTINCT w.id) AS watchlist_count,
          count(DISTINCT h.id) AS play_count
        FROM public.movies m
        LEFT JOIN public.watchlist w ON w.movie_id = m.id
        LEFT JOIN public.watch_history h ON h.movie_id = m.id
        GROUP BY m.id, m.title, m.poster_url
        ORDER BY (count(DISTINCT w.id) + count(DISTINCT h.id)) DESC, m.title ASC
        LIMIT 6
      ) t
    ), '[]'::jsonb)
  ) INTO res;

  RETURN res;
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_get_overview() TO authenticated;

-- 4. Admin Users, Roles & Subscriptions List RPC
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
      COALESCE(s.plan, 'free') AS plan,
      COALESCE(s.status, 'inactive') AS subscription_status,
      s.expires_at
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

-- 5. Admin Recent Watch Activity RPC
CREATE OR REPLACE FUNCTION public.admin_get_recent_activity()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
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
      h.movie_id,
      m.title AS movie_title,
      h.progress,
      h.remaining_time,
      h.updated_at
    FROM public.watch_history h
    LEFT JOIN public.movies m ON m.id = h.movie_id
    ORDER BY h.updated_at DESC
    LIMIT 20
  ) a_row;

  RETURN res;
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_get_recent_activity() TO authenticated;

-- 6. Admin Manage User Role & VIP Subscription RPCs
CREATE OR REPLACE FUNCTION public.admin_set_user_role(
  target_user_id uuid,
  new_role text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Forbidden: Admin access required' USING ERRCODE = '42501';
  END IF;

  IF new_role NOT IN ('user', 'admin') THEN
    RAISE EXCEPTION 'Invalid role: %', new_role;
  END IF;

  INSERT INTO public.user_roles (user_id, role)
  VALUES (target_user_id, new_role)
  ON CONFLICT (user_id) DO UPDATE SET role = EXCLUDED.role;
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_set_user_role(uuid, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_set_user_subscription(
  target_user_id uuid,
  new_plan text,
  new_status text,
  days_valid integer DEFAULT 30
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Forbidden: Admin access required' USING ERRCODE = '42501';
  END IF;

  DELETE FROM public.subscriptions WHERE user_id = target_user_id;

  INSERT INTO public.subscriptions (user_id, plan, status, provider, expires_at)
  VALUES (
    target_user_id,
    new_plan,
    new_status,
    'admin_manual',
    now() + make_interval(days => GREATEST(days_valid, 1))
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_set_user_subscription(uuid, text, text, integer) TO authenticated;

-- 7. Ensure Storage `media` Bucket Exists with Admin Write & Public Read
INSERT INTO storage.buckets (id, name, public)
VALUES ('media', 'media', true)
ON CONFLICT (id) DO UPDATE SET public = true;

DROP POLICY IF EXISTS "Public Read Media Bucket" ON storage.objects;
CREATE POLICY "Public Read Media Bucket"
ON storage.objects FOR SELECT
USING (bucket_id = 'media');

DROP POLICY IF EXISTS "Admin Write Media Bucket" ON storage.objects;
CREATE POLICY "Admin Write Media Bucket"
ON storage.objects FOR ALL
USING (bucket_id = 'media' AND public.is_admin())
WITH CHECK (bucket_id = 'media' AND public.is_admin());
