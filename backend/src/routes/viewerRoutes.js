const express = require('express');
const viewerController = require('../controllers/viewerController');
const { requireAuth } = require('../middleware/authMiddleware');

const router = express.Router();

router.use(requireAuth);

// Profiles
router.get('/profiles', viewerController.listProfiles);
router.post('/profiles', viewerController.createProfile);
router.put('/profiles/:id', viewerController.updateProfile);
router.put('/profiles/:id/pin', viewerController.updateProfilePin);
router.delete('/profiles/:id', viewerController.deleteProfile);

// Watchlist
router.get('/watchlist', viewerController.getWatchlist);
router.post('/watchlist/toggle', viewerController.toggleWatchlist);

// Continue Watching / Watch History
router.get('/watch-history', viewerController.getWatchHistory);
router.put('/watch-history', viewerController.upsertWatchHistory);
router.delete('/watch-history/:movieId', viewerController.deleteWatchHistoryItem);

// Preferences & Active Sessions
router.get('/settings', viewerController.getSettings);
router.put('/settings', viewerController.updateSettings);
router.get('/sessions', viewerController.listActiveSessions);
router.delete('/sessions/:id', viewerController.revokeSessionById);

// VIP Subscription
router.get('/subscription', viewerController.getSubscription);
router.post('/subscription/upgrade', viewerController.upgradeSubscription);

module.exports = router;
