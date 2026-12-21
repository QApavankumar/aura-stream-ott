const { query } = require('../config/db');

// ============================================================================
// 1. VIEWER PROFILES (Multi-profile + Kids PIN per public.users account)
// ============================================================================

async function listProfiles(req, res, next) {
  try {
    const existing = await query(
      `SELECT id, name, avatar_icon, theme_color_hex, is_kids, is_primary, content_rating, kids_pin, created_at
       FROM public.profiles
       WHERE app_user_id = $1
       ORDER BY created_at ASC`,
      [req.user.id]
    );

    if (existing.rowCount === 0) {
      const displayName =
        String(req.user.full_name || req.user.username || 'Viewer')
          .trim()
          .slice(0, 40) || 'Viewer';
      const inserted = await query(
        `INSERT INTO public.profiles
         (app_user_id, name, avatar_icon, theme_color_hex, is_kids, is_primary, content_rating)
         VALUES ($1, $2, 'person', '#FFFFFF', FALSE, TRUE, '4K Ultra HD • All Access')
         RETURNING id, name, avatar_icon, theme_color_hex, is_kids, is_primary, content_rating, kids_pin, created_at`,
        [req.user.id, displayName]
      );
      return res.status(200).json({
        success: true,
        data: { profiles: inserted.rows },
      });
    }

    return res.status(200).json({
      success: true,
      data: { profiles: existing.rows },
    });
  } catch (err) {
    next(err);
  }
}

async function createProfile(req, res, next) {
  try {
    const name = String(req.body?.name || '').trim();
    if (!name || name.length > 40) {
      return res.status(400).json({
        success: false,
        message: 'Profile name must be 1–40 characters.',
      });
    }

    const countRes = await query(
      `SELECT count(*)::int AS total FROM public.profiles WHERE app_user_id = $1`,
      [req.user.id]
    );
    if ((countRes.rows[0]?.total || 0) >= 5) {
      return res.status(400).json({
        success: false,
        message: 'Maximum of 5 profiles allowed per account.',
      });
    }

    const avatarIcon = String(req.body?.avatarIcon || 'person').trim();
    const themeColorHex = String(req.body?.themeColorHex || '#00F2FE').trim();
    const isKids = Boolean(req.body?.isKids);
    const contentRating = String(
      req.body?.contentRating ||
        (isKids ? 'All (G) • Kids Safe' : '4K Ultra HD • All Access')
    );
    const kidsPin = req.body?.kidsPin ? String(req.body.kidsPin).trim() : null;

    const inserted = await query(
      `INSERT INTO public.profiles
       (app_user_id, name, avatar_icon, theme_color_hex, is_kids, is_primary, content_rating, kids_pin)
       VALUES ($1, $2, $3, $4, $5, FALSE, $6, $7)
       RETURNING id, name, avatar_icon, theme_color_hex, is_kids, is_primary, content_rating, kids_pin, created_at`,
      [
        req.user.id,
        name,
        avatarIcon,
        themeColorHex,
        isKids,
        contentRating,
        kidsPin,
      ]
    );

    return res.status(201).json({
      success: true,
      data: { profile: inserted.rows[0] },
    });
  } catch (err) {
    next(err);
  }
}

async function updateProfile(req, res, next) {
  try {
    const profileId = req.params.id;
    const name = String(req.body?.name || '').trim();
    if (!name || name.length > 40) {
      return res.status(400).json({
        success: false,
        message: 'Profile name must be 1–40 characters.',
      });
    }

    const rawPin = req.body?.kidsPin;
    const kidsPin =
      rawPin === undefined || rawPin === null || String(rawPin).trim() === ''
        ? null
        : String(rawPin).trim();
    if (kidsPin !== null && !/^\d{4}$/.test(kidsPin)) {
      return res.status(400).json({
        success: false,
        message: 'Profile PIN must be a 4-digit number.',
      });
    }

    const existing = await query(
      `SELECT id, is_primary FROM public.profiles WHERE id = $1 AND app_user_id = $2`,
      [profileId, req.user.id]
    );
    if (existing.rowCount === 0) {
      return res.status(404).json({ success: false, message: 'Profile not found.' });
    }

    const isPrimary = Boolean(existing.rows[0].is_primary);
    const isKids = isPrimary ? false : Boolean(req.body?.isKids);
    const avatarIcon = String(req.body?.avatarIcon || 'person').trim();
    const themeColorHex = String(req.body?.themeColorHex || '#2563EB').trim();
    const contentRating = String(
      req.body?.contentRating ||
        (isKids ? 'PG • Kids Hub Animated' : '4K Ultra HD • All Access')
    ).trim();

    const updated = await query(
      `UPDATE public.profiles
       SET name = $1,
           avatar_icon = $2,
           theme_color_hex = $3,
           is_kids = $4,
           content_rating = $5,
           kids_pin = $6
       WHERE id = $7 AND app_user_id = $8
       RETURNING id, name, avatar_icon, theme_color_hex, is_kids, is_primary, content_rating, kids_pin, created_at`,
      [
        name,
        avatarIcon,
        themeColorHex,
        isKids,
        contentRating,
        kidsPin,
        profileId,
        req.user.id,
      ]
    );

    return res.status(200).json({
      success: true,
      data: { profile: updated.rows[0] },
    });
  } catch (err) {
    next(err);
  }
}

async function updateProfilePin(req, res, next) {
  try {
    const profileId = req.params.id;
    const rawPin = req.body?.kidsPin;
    const pin = rawPin === null || rawPin === '' ? null : String(rawPin).trim();
    if (pin !== null && !/^\d{4}$/.test(pin)) {
      return res.status(400).json({
        success: false,
        message: 'Kids PIN must be a 4-digit number.',
      });
    }

    const updated = await query(
      `UPDATE public.profiles
       SET kids_pin = $1
       WHERE id = $2 AND app_user_id = $3
       RETURNING id`,
      [pin, profileId, req.user.id]
    );
    if (updated.rowCount === 0) {
      return res.status(404).json({ success: false, message: 'Profile not found.' });
    }
    return res.status(200).json({ success: true });
  } catch (err) {
    next(err);
  }
}

async function deleteProfile(req, res, next) {
  try {
    await query(
      `DELETE FROM public.profiles
       WHERE id = $1 AND app_user_id = $2 AND is_primary = FALSE`,
      [req.params.id, req.user.id]
    );
    return res.status(200).json({ success: true });
  } catch (err) {
    next(err);
  }
}

// ============================================================================
// 2. WATCHLIST
// ============================================================================

async function getWatchlist(req, res, next) {
  try {
    const profileId = String(req.query?.profileId || '').trim();
    if (!profileId) {
      return res.status(400).json({
        success: false,
        message: 'profileId query parameter is required.',
      });
    }

    const rows = await query(
      `SELECT m.*, w.added_at
       FROM public.watchlist w
       JOIN public.movies m ON m.id = w.movie_id
       WHERE w.app_user_id = $1 AND w.profile_id = $2
       ORDER BY w.added_at DESC`,
      [req.user.id, profileId]
    );
    return res.status(200).json({
      success: true,
      data: { items: rows.rows },
    });
  } catch (err) {
    next(err);
  }
}

async function toggleWatchlist(req, res, next) {
  try {
    const profileId = String(req.body?.profileId || '').trim();
    const movieId = String(req.body?.movieId || '').trim();
    if (!profileId || !movieId) {
      return res.status(400).json({
        success: false,
        message: 'profileId and movieId are required.',
      });
    }

    const existing = await query(
      `SELECT id FROM public.watchlist
       WHERE profile_id = $1 AND movie_id = $2 AND app_user_id = $3`,
      [profileId, movieId, req.user.id]
    );

    if (existing.rowCount > 0) {
      await query(
        `DELETE FROM public.watchlist WHERE id = $1 AND app_user_id = $2`,
        [existing.rows[0].id, req.user.id]
      );
      return res.status(200).json({
        success: true,
        data: { isInWatchlist: false },
      });
    }

    await query(
      `INSERT INTO public.watchlist (app_user_id, profile_id, movie_id)
       VALUES ($1, $2, $3)`,
      [req.user.id, profileId, movieId]
    );
    return res.status(200).json({
      success: true,
      data: { isInWatchlist: true },
    });
  } catch (err) {
    next(err);
  }
}

// ============================================================================
// 3. WATCH HISTORY / CONTINUE WATCHING
// ============================================================================

async function getWatchHistory(req, res, next) {
  try {
    const profileId = String(req.query?.profileId || '').trim();
    if (!profileId) {
      return res.status(400).json({
        success: false,
        message: 'profileId query parameter is required.',
      });
    }

    const rows = await query(
      `SELECT h.progress, h.remaining_time, h.season_number, h.episode_number, h.updated_at, m.*
       FROM public.watch_history h
       JOIN public.movies m ON m.id = h.movie_id
       WHERE h.app_user_id = $1 AND h.profile_id = $2
       ORDER BY h.updated_at DESC`,
      [req.user.id, profileId]
    );

    return res.status(200).json({
      success: true,
      data: { items: rows.rows },
    });
  } catch (err) {
    next(err);
  }
}

async function upsertWatchHistory(req, res, next) {
  try {
    const profileId = String(req.body?.profileId || '').trim();
    const movieId = String(req.body?.movieId || '').trim();
    const progress = Math.max(0, Math.min(1, Number(req.body?.progress || 0)));
    const remainingTime = String(req.body?.remainingTime || '');
    const seasonNumber =
      req.body?.seasonNumber != null ? parseInt(req.body.seasonNumber, 10) : null;
    const episodeNumber =
      req.body?.episodeNumber != null ? parseInt(req.body.episodeNumber, 10) : null;

    if (!profileId || !movieId) {
      return res.status(400).json({
        success: false,
        message: 'profileId and movieId are required.',
      });
    }

    await query(
      `INSERT INTO public.watch_history
       (app_user_id, profile_id, movie_id, progress, remaining_time, season_number, episode_number, updated_at)
       VALUES ($1, $2, $3, $4, $5, $6, $7, NOW())
       ON CONFLICT (profile_id, movie_id)
       DO UPDATE SET progress = EXCLUDED.progress,
                     remaining_time = EXCLUDED.remaining_time,
                     season_number = COALESCE(EXCLUDED.season_number, public.watch_history.season_number),
                     episode_number = COALESCE(EXCLUDED.episode_number, public.watch_history.episode_number),
                     app_user_id = EXCLUDED.app_user_id,
                     updated_at = NOW()`,
      [req.user.id, profileId, movieId, progress, remainingTime, seasonNumber, episodeNumber]
    );

    return res.status(200).json({ success: true });
  } catch (err) {
    next(err);
  }
}

async function deleteWatchHistoryItem(req, res, next) {
  try {
    const profileId = String(req.query?.profileId || '').trim();
    const movieId = req.params.movieId;
    if (!profileId) {
      return res.status(400).json({
        success: false,
        message: 'profileId query parameter is required.',
      });
    }
    await query(
      `DELETE FROM public.watch_history
       WHERE app_user_id = $1 AND profile_id = $2 AND movie_id = $3`,
      [req.user.id, profileId, movieId]
    );
    return res.status(200).json({ success: true });
  } catch (err) {
    next(err);
  }
}

// ============================================================================
// 4. STREAMING & PARENTAL PREFERENCES
// ============================================================================

async function getSettings(req, res, next) {
  try {
    const existing = await query(
      `SELECT streaming_quality, subtitle_language, spatial_audio,
              hardware_acceleration, auto_play_next, auto_play_previews, maturity_rating
       FROM public.app_user_settings
       WHERE user_id = $1`,
      [req.user.id]
    );

    if (existing.rowCount === 0) {
      const inserted = await query(
        `INSERT INTO public.app_user_settings (user_id)
         VALUES ($1)
         RETURNING streaming_quality, subtitle_language, spatial_audio,
                   hardware_acceleration, auto_play_next, auto_play_previews, maturity_rating`,
        [req.user.id]
      );
      return res.status(200).json({
        success: true,
        data: { settings: inserted.rows[0] },
      });
    }

    return res.status(200).json({
      success: true,
      data: { settings: existing.rows[0] },
    });
  } catch (err) {
    next(err);
  }
}

async function updateSettings(req, res, next) {
  try {
    const s = req.body || {};
    const updated = await query(
      `INSERT INTO public.app_user_settings (
         user_id, streaming_quality, subtitle_language, spatial_audio,
         hardware_acceleration, auto_play_next, auto_play_previews, maturity_rating, updated_at
       )
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, NOW())
       ON CONFLICT (user_id)
       DO UPDATE SET
         streaming_quality = EXCLUDED.streaming_quality,
         subtitle_language = EXCLUDED.subtitle_language,
         spatial_audio = EXCLUDED.spatial_audio,
         hardware_acceleration = EXCLUDED.hardware_acceleration,
         auto_play_next = EXCLUDED.auto_play_next,
         auto_play_previews = EXCLUDED.auto_play_previews,
         maturity_rating = EXCLUDED.maturity_rating,
         updated_at = NOW()
       RETURNING streaming_quality, subtitle_language, spatial_audio,
                 hardware_acceleration, auto_play_next, auto_play_previews, maturity_rating`,
      [
        req.user.id,
        String(s.streaming_quality || 'Auto 4K HDR'),
        String(s.subtitle_language || 'Off'),
        s.spatial_audio !== false,
        s.hardware_acceleration !== false,
        s.auto_play_next !== false,
        Boolean(s.auto_play_previews),
        String(s.maturity_rating || '18+ (TV-MA)'),
      ]
    );

    return res.status(200).json({
      success: true,
      data: { settings: updated.rows[0] },
    });
  } catch (err) {
    next(err);
  }
}

// ============================================================================
// 5. REAL ACTIVE SESSIONS (`user_sessions`)
// ============================================================================

async function listActiveSessions(req, res, next) {
  try {
    const rows = await query(
      `SELECT id, COALESCE(device_name, 'Web / Desktop Browser') AS device_name, created_at, expires_at
       FROM public.user_sessions
       WHERE user_id = $1 AND revoked_at IS NULL AND expires_at > NOW()
       ORDER BY created_at DESC`,
      [req.user.id]
    );
    return res.status(200).json({
      success: true,
      data: { sessions: rows.rows },
    });
  } catch (err) {
    next(err);
  }
}

async function revokeSessionById(req, res, next) {
  try {
    await query(
      `UPDATE public.user_sessions
       SET revoked_at = NOW()
       WHERE id = $1 AND user_id = $2 AND revoked_at IS NULL`,
      [req.params.id, req.user.id]
    );
    return res.status(200).json({ success: true });
  } catch (err) {
    next(err);
  }
}

// ============================================================================
// 6. VIP SUBSCRIPTION STATUS & UPGRADE
// ============================================================================

const {
  formatSubscriptionRecord,
  validatePlanTransition,
} = require('../config/plans');

async function getSubscription(req, res, next) {
  try {
    const row = await query(
      `SELECT id, plan, billing_cycle, status, provider, amount, currency,
              max_quality, max_screens, is_ad_free, order_id, payment_id, expires_at, created_at
       FROM public.subscriptions
       WHERE app_user_id = $1
       ORDER BY created_at DESC
       LIMIT 1`,
      [req.user.id]
    );
    return res.status(200).json({
      success: true,
      data: {
        subscription: formatSubscriptionRecord(row.rows[0]),
      },
    });
  } catch (err) {
    next(err);
  }
}

async function upgradeSubscription(req, res, next) {
  try {
    const plan = String(req.body?.plan || '').trim().toLowerCase();
    if (!['free', 'mobile_free', 'super', 'premium_4k', 'vip_monthly', 'vip_annual'].includes(plan)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid subscription plan.',
      });
    }

    // Security: paid tiers MUST go through verified Razorpay checkout, never free self-upgrade.
    if (plan !== 'free' && plan !== 'mobile_free') {
      return res.status(402).json({
        success: false,
        message:
          'Payment required. Complete checkout via /api/payments/razorpay/create-order.',
      });
    }

    // Strict OTT validation: do not allow downgrading to Mobile Free while paid plan is active.
    const existing = await query(
      `SELECT id, plan, billing_cycle, status, expires_at
       FROM public.subscriptions
       WHERE app_user_id = $1
       ORDER BY created_at DESC
       LIMIT 1`,
      [req.user.id]
    );
    const transition = validatePlanTransition(
      existing.rows[0] || null,
      'mobile_free',
      'quarterly'
    );
    if (!transition.allowed) {
      return res.status(409).json({
        success: false,
        code: transition.code,
        message: transition.message,
      });
    }

    await query(`DELETE FROM public.subscriptions WHERE app_user_id = $1`, [
      req.user.id,
    ]);

    const inserted = await query(
      `INSERT INTO public.subscriptions (
         app_user_id, plan, billing_cycle, status, provider, amount, currency,
         max_quality, max_screens, is_ad_free, expires_at, updated_at
       )
       VALUES ($1, 'mobile_free', 'quarterly', 'inactive', 'self_downgrade', 0, 'INR', '720p HD', 1, FALSE, NULL, NOW())
       RETURNING id, plan, billing_cycle, status, provider, amount, currency,
                 max_quality, max_screens, is_ad_free, expires_at, created_at`,
      [req.user.id]
    );

    return res.status(200).json({
      success: true,
      message: 'Switched to Mobile Free tier.',
      data: {
        subscription: formatSubscriptionRecord(inserted.rows[0]),
      },
    });
  } catch (err) {
    next(err);
  }
}

module.exports = {
  listProfiles,
  createProfile,
  updateProfile,
  updateProfilePin,
  deleteProfile,
  getWatchlist,
  toggleWatchlist,
  getWatchHistory,
  upsertWatchHistory,
  deleteWatchHistoryItem,
  getSettings,
  updateSettings,
  listActiveSessions,
  revokeSessionById,
  getSubscription,
  upgradeSubscription,
};
