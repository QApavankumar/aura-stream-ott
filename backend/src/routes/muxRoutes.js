const express = require('express');
const muxController = require('../controllers/muxController');
const { requireSupabaseAdmin } = require('../middleware/adminMiddleware');

const router = express.Router();

// Mux server-to-server webhook (verified via Mux-Signature HMAC header)
router.post('/webhook', muxController.handleMuxWebhook);

// Admin Portal Direct Upload, Polling & Cleanup routes (Supabase Admin Auth)
router.get('/config', requireSupabaseAdmin, muxController.getMuxConfig);
router.post(
  '/direct-upload',
  requireSupabaseAdmin,
  muxController.createDirectUpload
);
router.get(
  '/status/:uploadId',
  requireSupabaseAdmin,
  muxController.getUploadStatus
);
router.delete(
  '/asset/:assetId',
  requireSupabaseAdmin,
  muxController.deleteMuxAsset
);

module.exports = router;
