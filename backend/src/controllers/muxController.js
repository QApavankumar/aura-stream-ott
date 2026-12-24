const crypto = require('node:crypto');
const env = require('../config/env');
const { query } = require('../config/db');

function muxConfigured() {
  return Boolean(env.muxTokenId && env.muxTokenSecret);
}

function muxAuthHeader() {
  const token = Buffer.from(
    `${env.muxTokenId}:${env.muxTokenSecret}`
  ).toString('base64');
  return `Basic ${token}`;
}

function verifyMuxSignature(rawBody, signatureHeader, webhookSecret) {
  if (!rawBody || !signatureHeader || !webhookSecret) return false;
  const parts = String(signatureHeader)
    .split(',')
    .map((p) => p.trim());
  let timestamp = '';
  let v1 = '';
  for (const part of parts) {
    if (part.startsWith('t=')) timestamp = part.slice(2);
    if (part.startsWith('v1=')) v1 = part.slice(3);
  }
  if (!timestamp || !v1) return false;

  const expected = crypto
    .createHmac('sha256', webhookSecret)
    .update(`${timestamp}.${rawBody}`)
    .digest('hex');

  const a = Buffer.from(v1, 'utf8');
  const b = Buffer.from(expected, 'utf8');
  if (a.length !== b.length) return false;
  return crypto.timingSafeEqual(a, b);
}

function computeMuxSignature(rawBody, timestamp, webhookSecret) {
  const sig = crypto
    .createHmac('sha256', webhookSecret)
    .update(`${timestamp}.${rawBody}`)
    .digest('hex');
  return `t=${timestamp},v1=${sig}`;
}

function targetTableFor(targetType) {
  const t = String(targetType || '').trim().toLowerCase();
  if (t === 'episode') return 'public.episodes';
  if (t === 'movie') return 'public.movies';
  return null;
}

function parsePassthrough(raw) {
  if (!raw || typeof raw !== 'string') return {};
  try {
    const obj = JSON.parse(raw);
    return obj && typeof obj === 'object' ? obj : {};
  } catch {
    return {};
  }
}

async function persistMuxState({
  targetType,
  targetId,
  uploadId,
  assetId,
  playbackId,
  status,
  playbackUrl,
}) {
  const table = targetTableFor(targetType);
  if (!table || !targetId) return;

  if (status === 'ready' && playbackUrl) {
    await query(
      `UPDATE ${table}
       SET mux_upload_id = COALESCE(NULLIF($2, ''), mux_upload_id),
           mux_asset_id = COALESCE(NULLIF($3, ''), mux_asset_id),
           mux_playback_id = COALESCE(NULLIF($4, ''), mux_playback_id),
           mux_status = 'ready',
           video_url = $5
       WHERE id = $1`,
      [targetId, uploadId || '', assetId || '', playbackId || '', playbackUrl]
    );
  } else {
    await query(
      `UPDATE ${table}
       SET mux_upload_id = COALESCE(NULLIF($2, ''), mux_upload_id),
           mux_asset_id = COALESCE(NULLIF($3, ''), mux_asset_id),
           mux_status = $4
       WHERE id = $1`,
      [targetId, uploadId || '', assetId || '', status || 'preparing']
    );
  }
}

// ============================================================================
// GET /api/video/mux/config (Admin only — returns no secrets)
// ============================================================================

async function getMuxConfig(_req, res) {
  return res.status(200).json({
    success: true,
    data: {
      configured: muxConfigured(),
    },
  });
}

// ============================================================================
// POST /api/video/mux/direct-upload (Admin only)
// ============================================================================

async function createDirectUpload(req, res, next) {
  try {
    if (!muxConfigured()) {
      return res.status(503).json({
        success: false,
        message:
          'Mux is not configured on the backend yet. Add MUX_TOKEN_ID and MUX_TOKEN_SECRET to server environment variables.',
      });
    }

    const targetType = String(req.body?.targetType || 'movie')
      .trim()
      .toLowerCase();
    const targetId = String(req.body?.targetId || '').trim() || null;
    const corsOrigin = String(req.body?.corsOrigin || req.get('origin') || '*').trim();

    if (!['movie', 'episode'].includes(targetType)) {
      return res.status(400).json({
        success: false,
        message: 'targetType must be "movie" or "episode".',
      });
    }

    const passthrough = targetId
      ? JSON.stringify({ targetType, targetId })
      : undefined;

    const muxRes = await fetch('https://api.mux.com/video/v1/uploads', {
      method: 'POST',
      headers: {
        Authorization: muxAuthHeader(),
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        cors_origin: corsOrigin || '*',
        timeout: 3600,
        new_asset_settings: {
          playback_policy: ['public'],
          // Allow up to 4K (2160p) output instead of Mux's 1080p default.
          // Can be overridden via MUX_MAX_RESOLUTION_TIER (e.g. "1080p", "1440p", "2160p").
          max_resolution_tier: process.env.MUX_MAX_RESOLUTION_TIER || '2160p',
          ...(passthrough ? { passthrough } : {}),
        },
      }),
    });

    const muxJson = await muxRes.json().catch(() => ({}));
    const upload = muxJson?.data;
    if (!muxRes.ok || !upload?.id || !upload?.url) {
      console.error(
        '[mux.createDirectUpload] Mux API error:',
        muxRes.status,
        muxJson?.error?.messages?.join('; ') || 'unknown error'
      );
      return res.status(502).json({
        success: false,
        message:
          muxJson?.error?.messages?.join('; ') ||
          'Unable to create Mux direct upload URL. Check MUX_TOKEN_ID / MUX_TOKEN_SECRET and asset limits.',
      });
    }

    if (targetId) {
      await persistMuxState({
        targetType,
        targetId,
        uploadId: upload.id,
        status: 'uploading',
      });
    }

    return res.status(201).json({
      success: true,
      data: {
        uploadId: upload.id,
        uploadUrl: upload.url,
        status: 'uploading',
      },
    });
  } catch (err) {
    next(err);
  }
}

// ============================================================================
// GET /api/video/mux/status/:uploadId (Admin only)
// ============================================================================

async function getUploadStatus(req, res, next) {
  try {
    if (!muxConfigured()) {
      return res.status(503).json({
        success: false,
        message: 'Mux credentials are not configured on the backend.',
      });
    }

    const uploadId = String(req.params.uploadId || '').trim();
    const queryTargetType = String(req.query?.targetType || '').trim();
    const queryTargetId = String(req.query?.targetId || '').trim();

    if (!uploadId) {
      return res.status(400).json({
        success: false,
        message: 'uploadId is required.',
      });
    }

    const uploadRes = await fetch(
      `https://api.mux.com/video/v1/uploads/${encodeURIComponent(uploadId)}`,
      {
        method: 'GET',
        headers: { Authorization: muxAuthHeader() },
      }
    );
    const uploadJson = await uploadRes.json().catch(() => ({}));
    const upload = uploadJson?.data;
    if (!uploadRes.ok || !upload) {
      return res.status(502).json({
        success: false,
        message:
          uploadJson?.error?.messages?.join('; ') ||
          'Unable to fetch Mux upload status.',
      });
    }

    const assetId = upload.asset_id || null;
    if (!assetId) {
      const mappedStatus =
        upload.status === 'errored' || upload.status === 'cancelled'
          ? 'errored'
          : 'uploading';
      return res.status(200).json({
        success: true,
        data: {
          uploadId,
          assetId: null,
          playbackId: null,
          status: mappedStatus,
          playbackUrl: null,
          thumbnailUrl: null,
        },
      });
    }

    const assetRes = await fetch(
      `https://api.mux.com/video/v1/assets/${encodeURIComponent(assetId)}`,
      {
        method: 'GET',
        headers: { Authorization: muxAuthHeader() },
      }
    );
    const assetJson = await assetRes.json().catch(() => ({}));
    const asset = assetJson?.data;
    if (!assetRes.ok || !asset) {
      return res.status(200).json({
        success: true,
        data: {
          uploadId,
          assetId,
          playbackId: null,
          status: 'preparing',
          playbackUrl: null,
          thumbnailUrl: null,
        },
      });
    }

    const playbackId =
      Array.isArray(asset.playback_ids) && asset.playback_ids.length > 0
        ? asset.playback_ids[0].id
        : null;
    const status =
      asset.status === 'ready' && playbackId
        ? 'ready'
        : asset.status === 'errored'
          ? 'errored'
          : 'preparing';
    const playbackUrl =
      status === 'ready' ? `https://stream.mux.com/${playbackId}.m3u8` : null;
    const thumbnailUrl =
      status === 'ready'
        ? `https://image.mux.com/${playbackId}/thumbnail.jpg`
        : null;

    const pt = parsePassthrough(asset.passthrough);
    const targetType = queryTargetType || pt.targetType || '';
    const targetId = queryTargetId || pt.targetId || '';

    if (targetType && targetId) {
      await persistMuxState({
        targetType,
        targetId,
        uploadId,
        assetId,
        playbackId,
        status,
        playbackUrl,
      });
    }

    return res.status(200).json({
      success: true,
      data: {
        uploadId,
        assetId,
        playbackId,
        status,
        playbackUrl,
        thumbnailUrl,
        durationSeconds: asset.duration || null,
      },
    });
  } catch (err) {
    next(err);
  }
}

// ============================================================================
// POST /api/video/mux/webhook (Public — HMAC Mux-Signature)
// ============================================================================

async function handleMuxWebhook(req, res, next) {
  try {
    if (!env.muxWebhookSecret) {
      return res.status(503).json({
        success: false,
        message: 'MUX_WEBHOOK_SECRET is not configured.',
      });
    }

    const signatureHeader = req.get('mux-signature') || '';
    const rawBody =
      typeof req.rawBody === 'string'
        ? req.rawBody
        : JSON.stringify(req.body || {});

    if (!verifyMuxSignature(rawBody, signatureHeader, env.muxWebhookSecret)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid Mux webhook signature.',
      });
    }

    const eventType = String(req.body?.type || '');
    const data = req.body?.data || {};
    const pt = parsePassthrough(data.passthrough);

    if (eventType === 'video.asset.ready') {
      const playbackId =
        Array.isArray(data.playback_ids) && data.playback_ids.length > 0
          ? data.playback_ids[0].id
          : null;
      const playbackUrl = playbackId
        ? `https://stream.mux.com/${playbackId}.m3u8`
        : null;

      if (pt.targetType && pt.targetId && playbackUrl) {
        await persistMuxState({
          targetType: pt.targetType,
          targetId: pt.targetId,
          uploadId: data.upload_id || '',
          assetId: data.id || '',
          playbackId,
          status: 'ready',
          playbackUrl,
        });
      }
    } else if (eventType === 'video.asset.errored') {
      if (pt.targetType && pt.targetId) {
        await persistMuxState({
          targetType: pt.targetType,
          targetId: pt.targetId,
          uploadId: data.upload_id || '',
          assetId: data.id || '',
          status: 'errored',
        });
      }
    } else if (eventType === 'video.upload.asset_created') {
      if (pt.targetType && pt.targetId) {
        await persistMuxState({
          targetType: pt.targetType,
          targetId: pt.targetId,
          uploadId: data.id || '',
          assetId: data.asset_id || '',
          status: 'preparing',
        });
      }
    }

    return res.status(200).json({ success: true, received: true });
  } catch (err) {
    next(err);
  }
}

// ============================================================================
// DELETE /api/video/mux/asset/:assetId (Admin only — frees Mux asset quota)
// ============================================================================

async function deleteMuxAsset(req, res, next) {
  try {
    if (!muxConfigured()) {
      return res.status(503).json({
        success: false,
        message: 'Mux credentials are not configured on the backend.',
      });
    }

    const assetId = String(req.params.assetId || '').trim();
    if (!assetId) {
      return res.status(400).json({
        success: false,
        message: 'assetId is required.',
      });
    }

    const delRes = await fetch(
      `https://api.mux.com/video/v1/assets/${encodeURIComponent(assetId)}`,
      {
        method: 'DELETE',
        headers: { Authorization: muxAuthHeader() },
      }
    );

    if (!delRes.ok && delRes.status !== 404) {
      const errJson = await delRes.json().catch(() => ({}));
      return res.status(502).json({
        success: false,
        message:
          errJson?.error?.messages?.join('; ') ||
          'Unable to delete Mux video asset.',
      });
    }

    return res.status(200).json({
      success: true,
      message: 'Video asset removed from Mux.',
    });
  } catch (err) {
    next(err);
  }
}

module.exports = {
  getMuxConfig,
  createDirectUpload,
  getUploadStatus,
  handleMuxWebhook,
  deleteMuxAsset,
  // Exported for unit tests
  computeMuxSignature,
};
