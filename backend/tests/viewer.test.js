/**
 * Integration tests for /api/viewer/* authenticated endpoints
 * (Profiles, Kids PIN, Settings, Active Sessions, Subscriptions, Watchlist, Watch History)
 */
const { describe, it, beforeEach } = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const request = require('supertest');

const app = require('../src/app');
const db = require('../src/config/db');
const { signAccessToken, hashRefreshToken } = require('../src/utils/crypto');

function createViewerMockPool() {
  const userId = crypto.randomUUID();
  const store = {
    users: [
      {
        id: userId,
        full_name: 'Viewer Test',
        username: 'viewer_one',
        email: 'viewer@aurastream.tv',
        is_email_verified: true,
        account_status: 'active',
        created_at: new Date(),
        updated_at: new Date(),
      },
    ],
    profiles: [],
    watchlist: [],
    watch_history: [],
    movies: [
      { id: 'mov_1', title: 'Sita Ramam', year: '2022', rating: '8.6' },
    ],
    app_user_settings: [],
    user_sessions: [
      {
        id: crypto.randomUUID(),
        user_id: userId,
        refresh_token_hash: hashRefreshToken('tok_1'),
        device_name: 'Chrome on Windows',
        expires_at: new Date(Date.now() + 86400000),
        revoked_at: null,
        created_at: new Date(),
      },
    ],
    subscriptions: [],
  };

  async function query(sql, params = []) {
    const q = sql.replace(/\s+/g, ' ').trim();

    if (q.includes('FROM public.users WHERE id = $1')) {
      const rows = store.users.filter((u) => u.id === params[0]);
      return { rows, rowCount: rows.length };
    }

    if (q.includes('FROM public.profiles WHERE app_user_id = $1')) {
      const rows = store.profiles.filter((p) => p.app_user_id === params[0]);
      return { rows, rowCount: rows.length };
    }

    if (q.startsWith('SELECT count(*)::int AS total FROM public.profiles')) {
      const total = store.profiles.filter((p) => p.app_user_id === params[0]).length;
      return { rows: [{ total }], rowCount: 1 };
    }

    if (q.startsWith('INSERT INTO public.profiles')) {
      const isPrimary = q.includes('TRUE');
      const row = isPrimary
        ? {
            id: crypto.randomUUID(),
            app_user_id: params[0],
            name: params[1],
            avatar_icon: 'person',
            theme_color_hex: '#FFFFFF',
            is_kids: false,
            is_primary: true,
            content_rating: '4K Ultra HD • All Access',
            kids_pin: null,
            created_at: new Date(),
          }
        : {
            id: crypto.randomUUID(),
            app_user_id: params[0],
            name: params[1],
            avatar_icon: params[2],
            theme_color_hex: params[3],
            is_kids: params[4],
            is_primary: false,
            content_rating: params[5],
            kids_pin: params[6],
            created_at: new Date(),
          };
      store.profiles.push(row);
      return { rows: [row], rowCount: 1 };
    }

    if (q.startsWith('SELECT id, is_primary FROM public.profiles WHERE id = $1 AND app_user_id = $2')) {
      const rows = store.profiles.filter(
        (p) => p.id === params[0] && p.app_user_id === params[1]
      );
      return { rows, rowCount: rows.length };
    }

    if (q.startsWith('UPDATE public.profiles SET name = $1')) {
      const row = store.profiles.find(
        (p) => p.id === params[6] && p.app_user_id === params[7]
      );
      if (!row) return { rows: [], rowCount: 0 };
      row.name = params[0];
      row.avatar_icon = params[1];
      row.theme_color_hex = params[2];
      row.is_kids = params[3];
      row.content_rating = params[4];
      row.kids_pin = params[5];
      return { rows: [row], rowCount: 1 };
    }

    if (q.startsWith('UPDATE public.profiles SET kids_pin = $1')) {
      const row = store.profiles.find(
        (p) => p.id === params[1] && p.app_user_id === params[2]
      );
      if (!row) return { rows: [], rowCount: 0 };
      row.kids_pin = params[0];
      return { rows: [{ id: row.id }], rowCount: 1 };
    }

    if (q.startsWith('DELETE FROM public.profiles')) {
      const before = store.profiles.length;
      store.profiles = store.profiles.filter(
        (p) => !(p.id === params[0] && p.app_user_id === params[1] && !p.is_primary)
      );
      return { rows: [], rowCount: before - store.profiles.length };
    }

    if (q.includes('FROM public.app_user_settings WHERE user_id = $1')) {
      const rows = store.app_user_settings.filter((s) => s.user_id === params[0]);
      return { rows, rowCount: rows.length };
    }

    if (q.startsWith('INSERT INTO public.app_user_settings')) {
      const idx = store.app_user_settings.findIndex((s) => s.user_id === params[0]);
      const row = {
        user_id: params[0],
        streaming_quality: params.length > 1 ? params[1] : 'Auto 4K HDR',
        subtitle_language: params.length > 2 ? params[2] : 'Off',
        spatial_audio: params.length > 3 ? params[3] : true,
        hardware_acceleration: params.length > 4 ? params[4] : true,
        auto_play_next: params.length > 5 ? params[5] : true,
        auto_play_previews: params.length > 6 ? params[6] : false,
        maturity_rating: params.length > 7 ? params[7] : '18+ (TV-MA)',
      };
      if (idx >= 0) store.app_user_settings[idx] = row;
      else store.app_user_settings.push(row);
      return { rows: [row], rowCount: 1 };
    }

    if (q.includes('FROM public.user_sessions WHERE user_id = $1')) {
      const rows = store.user_sessions.filter(
        (s) => s.user_id === params[0] && s.revoked_at === null && new Date(s.expires_at) > new Date()
      );
      return { rows, rowCount: rows.length };
    }

    if (q.startsWith('UPDATE public.user_sessions SET revoked_at = NOW() WHERE id = $1')) {
      const row = store.user_sessions.find((s) => s.id === params[0] && s.user_id === params[1]);
      if (row) row.revoked_at = new Date();
      return { rows: [], rowCount: row ? 1 : 0 };
    }

    if (q.includes('FROM public.subscriptions WHERE app_user_id = $1')) {
      const rows = store.subscriptions.filter((s) => s.app_user_id === params[0]);
      return { rows, rowCount: rows.length };
    }

    if (q.startsWith('DELETE FROM public.subscriptions WHERE app_user_id = $1')) {
      store.subscriptions = store.subscriptions.filter((s) => s.app_user_id !== params[0]);
      return { rows: [], rowCount: 1 };
    }

    if (q.startsWith('INSERT INTO public.subscriptions')) {
      const row = {
        id: crypto.randomUUID(),
        app_user_id: params[0],
        plan: params[1],
        status: params[2],
        expires_at: params[3],
        created_at: new Date(),
      };
      store.subscriptions.push(row);
      return { rows: [row], rowCount: 1 };
    }

    if (q.includes('FROM public.watch_history h JOIN public.movies m')) {
      const rows = store.watch_history
        .filter((h) => h.app_user_id === params[0] && h.profile_id === params[1])
        .map((h) => {
          const movie = store.movies.find((m) => m.id === h.movie_id) || {
            id: h.movie_id,
            title: 'Series',
          };
          return {
            ...movie,
            progress: h.progress,
            remaining_time: h.remaining_time,
            season_number: h.season_number,
            episode_number: h.episode_number,
            updated_at: h.updated_at,
          };
        });
      return { rows, rowCount: rows.length };
    }

    if (q.startsWith('INSERT INTO public.watch_history')) {
      const idx = store.watch_history.findIndex(
        (h) => h.profile_id === params[1] && h.movie_id === params[2]
      );
      const prev = idx >= 0 ? store.watch_history[idx] : null;
      const row = {
        app_user_id: params[0],
        profile_id: params[1],
        movie_id: params[2],
        progress: params[3],
        remaining_time: params[4],
        season_number: params[5] != null ? params[5] : prev ? prev.season_number : null,
        episode_number: params[6] != null ? params[6] : prev ? prev.episode_number : null,
        updated_at: new Date(),
      };
      if (idx >= 0) store.watch_history[idx] = row;
      else store.watch_history.push(row);
      return { rows: [], rowCount: 1 };
    }

    throw new Error(`Unhandled SQL in viewer test mock: ${q}`);
  }

  return { store, query, connect: async () => ({ query, release: () => {} }) };
}

describe('Aura Stream Viewer Sync APIs (/api/viewer)', () => {
  let mockPool;
  let token;

  beforeEach(() => {
    mockPool = createViewerMockPool();
    db.setPool(mockPool);
    token = signAccessToken(mockPool.store.users[0]);
  });

  it('rejects unauthenticated requests to /api/viewer/profiles', async () => {
    const res = await request(app).get('/api/viewer/profiles');
    assert.equal(res.status, 401);
  });

  it('creates, updates Kids PIN, and deletes viewer profiles', async () => {
    const firstList = await request(app)
      .get('/api/viewer/profiles')
      .set('Authorization', `Bearer ${token}`);
    assert.equal(firstList.status, 200);
    assert.equal(firstList.body.data.profiles.length, 1);

    const created = await request(app)
      .post('/api/viewer/profiles')
      .set('Authorization', `Bearer ${token}`)
      .send({ name: 'Kids Corner', isKids: true, kidsPin: '4321' });
    assert.equal(created.status, 201);
    const kidsId = created.body.data.profile.id;

    const pinRes = await request(app)
      .put(`/api/viewer/profiles/${kidsId}/pin`)
      .set('Authorization', `Bearer ${token}`)
      .send({ kidsPin: '9876' });
    assert.equal(pinRes.status, 200);

    const editRes = await request(app)
      .put(`/api/viewer/profiles/${kidsId}`)
      .set('Authorization', `Bearer ${token}`)
      .send({
        name: 'Junior Studio',
        avatarIcon: 'star',
        themeColorHex: '#7C3AED',
        isKids: false,
        contentRating: '13+ (PG-13)',
        kidsPin: '2468',
      });
    assert.equal(editRes.status, 200);
    assert.equal(editRes.body.data.profile.name, 'Junior Studio');
    assert.equal(editRes.body.data.profile.kids_pin, '2468');
    assert.equal(editRes.body.data.profile.content_rating, '13+ (PG-13)');

    const delRes = await request(app)
      .delete(`/api/viewer/profiles/${kidsId}`)
      .set('Authorization', `Bearer ${token}`);
    assert.equal(delRes.status, 200);
  });

  it('persists streaming settings, lists/revokes sessions, and upgrades VIP subscription', async () => {
    const settingsRes = await request(app)
      .put('/api/viewer/settings')
      .set('Authorization', `Bearer ${token}`)
      .send({
        streaming_quality: '1080p FHD',
        spatial_audio: false,
        auto_play_next: false,
      });
    assert.equal(settingsRes.status, 200);
    assert.equal(settingsRes.body.data.settings.streaming_quality, '1080p FHD');

    const sessList = await request(app)
      .get('/api/viewer/sessions')
      .set('Authorization', `Bearer ${token}`);
    assert.equal(sessList.status, 200);
    assert.equal(sessList.body.data.sessions.length, 1);

    const subFree = await request(app)
      .get('/api/viewer/subscription')
      .set('Authorization', `Bearer ${token}`);
    assert.equal(subFree.body.data.subscription.isVip, false);

    const subVip = await request(app)
      .post('/api/viewer/subscription/upgrade')
      .set('Authorization', `Bearer ${token}`)
      .send({ plan: 'vip_annual' });
    assert.equal(subVip.status, 402);

    const subFreeDowngrade = await request(app)
      .post('/api/viewer/subscription/upgrade')
      .set('Authorization', `Bearer ${token}`)
      .send({ plan: 'mobile_free' });
    assert.equal(subFreeDowngrade.status, 200);
    assert.equal(subFreeDowngrade.body.data.subscription.isVip, false);
  });

  it('persists and returns per-episode watch history resume state (seasonNumber & episodeNumber)', async () => {
    const profileRes = await request(app)
      .get('/api/viewer/profiles')
      .set('Authorization', `Bearer ${token}`);
    const profileId = profileRes.body.data.profiles[0].id;

    const saveRes = await request(app)
      .put('/api/viewer/watch-history')
      .set('Authorization', `Bearer ${token}`)
      .send({
        profileId,
        movieId: 'mov_1',
        progress: 0.42,
        remainingTime: '22m remaining',
        seasonNumber: 2,
        episodeNumber: 5,
      });
    assert.equal(saveRes.status, 200);

    const historyRes = await request(app)
      .get(`/api/viewer/watch-history?profileId=${profileId}`)
      .set('Authorization', `Bearer ${token}`);
    assert.equal(historyRes.status, 200);
    assert.equal(historyRes.body.data.items.length, 1);
    assert.equal(historyRes.body.data.items[0].progress, 0.42);
    assert.equal(historyRes.body.data.items[0].season_number, 2);
    assert.equal(historyRes.body.data.items[0].episode_number, 5);
  });
});
