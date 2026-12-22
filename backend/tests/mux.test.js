const { describe, it, beforeEach, afterEach } = require('node:test');
const assert = require('node:assert/strict');
const request = require('supertest');

const env = require('../src/config/env');
const db = require('../src/config/db');
const app = require('../src/app');
const { computeMuxSignature } = require('../src/controllers/muxController');

function createMuxMockPool() {
  const store = {
    user_roles: [{ user_id: 'admin-mux-1', role: 'admin' }],
    movies: [
      {
        id: 'mov_mux_1',
        title: 'Test Sci-Fi',
        video_url: '',
        mux_upload_id: null,
        mux_asset_id: null,
        mux_playback_id: null,
        mux_status: 'ready',
      },
    ],
  };

  async function query(sql, params = []) {
    const q = sql.replace(/\s+/g, ' ').trim();
    if (q.includes('FROM public.user_roles WHERE user_id = $1')) {
      const match = store.user_roles.filter(
        (r) => r.user_id === params[0] && r.role === 'admin'
      );
      return { rows: match, rowCount: match.length };
    }
    if (q.startsWith('UPDATE public.movies SET mux_upload_id =')) {
      const m = store.movies.find((x) => x.id === params[0]);
      if (m) {
        if (params[1]) m.mux_upload_id = params[1];
        if (params[2]) m.mux_asset_id = params[2];
        if (q.includes("mux_status = 'ready'")) {
          if (params[3]) m.mux_playback_id = params[3];
          m.mux_status = 'ready';
          m.video_url = params[4];
        } else {
          m.mux_status = params[3];
        }
      }
      return { rows: m ? [m] : [], rowCount: m ? 1 : 0 };
    }
    throw new Error(`Unhandled SQL in mux test mock: ${q}`);
  }

  return { store, query, connect: async () => ({ query, release: () => {} }) };
}

describe('Aura Stream Mux Video Cloud APIs (/api/video/mux)', () => {
  let mockPool;
  let origFetch;
  let origId;
  let origSecret;
  let origWebhook;

  beforeEach(() => {
    origFetch = global.fetch;
    origId = env.muxTokenId;
    origSecret = env.muxTokenSecret;
    origWebhook = env.muxWebhookSecret;

    env.muxTokenId = 'mux_test_id';
    env.muxTokenSecret = 'mux_test_secret';
    env.muxWebhookSecret = 'mux_wh_secret';

    mockPool = createMuxMockPool();
    db.setPool(mockPool);

    global.fetch = async (url, opts = {}) => {
      const u = String(url);
      if (u.includes('/auth/v1/user')) {
        if (opts.headers?.Authorization === 'Bearer valid-admin') {
          return {
            ok: true,
            status: 200,
            json: async () => ({ id: 'admin-mux-1', email: 'admin@aura.tv' }),
          };
        }
        return { ok: false, status: 401, json: async () => ({}) };
      }
      if (u === 'https://api.mux.com/video/v1/uploads' && opts.method === 'POST') {
        return {
          ok: true,
          status: 201,
          json: async () => ({
            data: {
              id: 'upload_123',
              url: 'https://storage.googleapis.com/mux-direct-upload/upload_123',
            },
          }),
        };
      }
      if (u.endsWith('/video/v1/uploads/upload_123')) {
        return {
          ok: true,
          status: 200,
          json: async () => ({
            data: { id: 'upload_123', asset_id: 'asset_456', status: 'asset_created' },
          }),
        };
      }
      if (u.endsWith('/video/v1/assets/asset_456') && opts.method === 'GET') {
        return {
          ok: true,
          status: 200,
          json: async () => ({
            data: {
              id: 'asset_456',
              status: 'ready',
              duration: 120.5,
              playback_ids: [{ id: 'pb_789', policy: 'public' }],
              passthrough: JSON.stringify({ targetType: 'movie', targetId: 'mov_mux_1' }),
            },
          }),
        };
      }
      if (u.endsWith('/video/v1/assets/asset_456') && opts.method === 'DELETE') {
        return { ok: true, status: 204, json: async () => ({}) };
      }
      throw new Error(`Unexpected fetch in mux test: ${u}`);
    };
  });

  afterEach(() => {
    global.fetch = origFetch;
    env.muxTokenId = origId;
    env.muxTokenSecret = origSecret;
    env.muxWebhookSecret = origWebhook;
  });

  it('rejects unauthenticated requests and never leaks Mux secret', async () => {
    const unauth = await request(app).get('/api/video/mux/config');
    assert.equal(unauth.status, 401);

    const cfg = await request(app)
      .get('/api/video/mux/config')
      .set('Authorization', 'Bearer valid-admin');
    assert.equal(cfg.status, 200);
    assert.equal(cfg.body.data.configured, true);
    assert.equal(JSON.stringify(cfg.body).includes('mux_test_secret'), false);
  });

  it('creates direct upload, polls ready status, persists HLS .m3u8 URL, and deletes asset', async () => {
    const up = await request(app)
      .post('/api/video/mux/direct-upload')
      .set('Authorization', 'Bearer valid-admin')
      .send({ targetType: 'movie', targetId: 'mov_mux_1' });
    assert.equal(up.status, 201);
    assert.equal(up.body.data.uploadId, 'upload_123');
    assert.equal(mockPool.store.movies[0].mux_status, 'uploading');

    const status = await request(app)
      .get('/api/video/mux/status/upload_123')
      .set('Authorization', 'Bearer valid-admin');
    assert.equal(status.status, 200);
    assert.equal(status.body.data.status, 'ready');
    assert.equal(
      status.body.data.playbackUrl,
      'https://stream.mux.com/pb_789.m3u8'
    );
    assert.equal(
      mockPool.store.movies[0].video_url,
      'https://stream.mux.com/pb_789.m3u8'
    );

    const del = await request(app)
      .delete('/api/video/mux/asset/asset_456')
      .set('Authorization', 'Bearer valid-admin');
    assert.equal(del.status, 200);
  });

  it('verifies Mux webhook HMAC signature and updates movie video_url on video.asset.ready', async () => {
    const body = JSON.stringify({
      type: 'video.asset.ready',
      data: {
        id: 'asset_wh_1',
        upload_id: 'upload_wh_1',
        playback_ids: [{ id: 'pb_wh_999', policy: 'public' }],
        passthrough: JSON.stringify({ targetType: 'movie', targetId: 'mov_mux_1' }),
      },
    });

    const bad = await request(app)
      .post('/api/video/mux/webhook')
      .set('Content-Type', 'application/json')
      .set('Mux-Signature', 't=123,v1=invalid')
      .send(body);
    assert.equal(bad.status, 400);

    const sig = computeMuxSignature(body, '1700000000', env.muxWebhookSecret);
    const ok = await request(app)
      .post('/api/video/mux/webhook')
      .set('Content-Type', 'application/json')
      .set('Mux-Signature', sig)
      .send(body);
    assert.equal(ok.status, 200);
    assert.equal(
      mockPool.store.movies[0].video_url,
      'https://stream.mux.com/pb_wh_999.m3u8'
    );
    assert.equal(mockPool.store.movies[0].mux_playback_id, 'pb_wh_999');
  });
});
