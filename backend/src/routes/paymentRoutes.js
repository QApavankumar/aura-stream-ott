const express = require('express');
const paymentController = require('../controllers/paymentController');
const { requireAuth } = require('../middleware/authMiddleware');
const { requireSupabaseAdmin } = require('../middleware/adminMiddleware');

const router = express.Router();

// Public pricing catalog (returns no secrets)
router.get('/plans', paymentController.getPlans);

// Razorpay server-to-server webhook (verified via X-Razorpay-Signature HMAC)
router.post('/razorpay/webhook', paymentController.handleRazorpayWebhook);

// Admin Portal Revenue, All Payments & Refund endpoints (Supabase Admin Auth)
router.get(
  '/admin/transactions',
  requireSupabaseAdmin,
  paymentController.adminListTransactions
);
router.post(
  '/admin/refund',
  requireSupabaseAdmin,
  paymentController.adminRefundTransaction
);

// Authenticated payment & subscription lifecycle endpoints
router.post(
  '/razorpay/create-order',
  requireAuth,
  paymentController.createRazorpayOrder
);
router.post(
  '/razorpay/verify',
  requireAuth,
  paymentController.verifyRazorpayPayment
);
router.get('/history', requireAuth, paymentController.getPaymentHistory);
router.post('/cancel', requireAuth, paymentController.cancelSubscription);

module.exports = router;
