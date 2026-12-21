const crypto = require('node:crypto');
const env = require('../config/env');
const { query, withTransaction } = require('../config/db');
const {
  BILLING_CYCLES,
  SUBSCRIPTION_PLANS,
  formatSubscriptionRecord,
  validatePlanTransition,
} = require('../config/plans');

function isValidHexSignature(provided, expected) {
  if (!provided || !expected) return false;
  const a = Buffer.from(String(provided), 'utf8');
  const b = Buffer.from(String(expected), 'utf8');
  if (a.length !== b.length) return false;
  return crypto.timingSafeEqual(a, b);
}

function computeRazorpayOrderSignature(orderId, paymentId, secret) {
  return crypto
    .createHmac('sha256', secret)
    .update(`${orderId}|${paymentId}`)
    .digest('hex');
}

function computeRazorpayWebhookSignature(rawBody, secret) {
  return crypto
    .createHmac('sha256', secret)
    .update(rawBody)
    .digest('hex');
}

async function getActiveSubscriptionRow(clientOrQueryFn, userId) {
  const exec =
    typeof clientOrQueryFn === 'function'
      ? clientOrQueryFn
      : clientOrQueryFn.query.bind(clientOrQueryFn);
  const res = await exec(
    `SELECT id, plan, billing_cycle, status, provider, amount, currency,
            max_quality, max_screens, is_ad_free, order_id, payment_id, expires_at, created_at
     FROM public.subscriptions
     WHERE app_user_id = $1
     ORDER BY created_at DESC
     LIMIT 1`,
    [userId]
  );
  return res.rows[0] || null;
}

async function activatePaidSubscription(client, userId, tx) {
  const plan = SUBSCRIPTION_PLANS[tx.plan];
  const cycle = BILLING_CYCLES[tx.billing_cycle] || BILLING_CYCLES.quarterly;
  const existing = await getActiveSubscriptionRow(client, userId);
  const nowMs = Date.now();
  const existingExpiryMs =
    existing &&
    existing.status === 'active' &&
    existing.expires_at &&
    new Date(existing.expires_at).getTime() > nowMs
      ? new Date(existing.expires_at).getTime()
      : nowMs;
  const expiresAt = new Date(
    existingExpiryMs + cycle.days * 24 * 60 * 60 * 1000
  );

  await client.query(`DELETE FROM public.subscriptions WHERE app_user_id = $1`, [
    userId,
  ]);

  const inserted = await client.query(
    `INSERT INTO public.subscriptions (
       app_user_id, plan, billing_cycle, status, provider, amount, currency,
       max_quality, max_screens, is_ad_free, order_id, payment_id, expires_at, updated_at
     )
     VALUES ($1, $2, $3, 'active', 'razorpay', $4, $5, $6, $7, $8, $9, $10, $11, NOW())
     RETURNING id, plan, billing_cycle, status, provider, amount, currency,
               max_quality, max_screens, is_ad_free, order_id, payment_id, expires_at, created_at`,
    [
      userId,
      plan.id,
      cycle.id,
      Number(tx.amount),
      tx.currency || 'INR',
      plan.maxQuality,
      plan.maxScreens,
      plan.isAdFree,
      tx.order_id,
      tx.payment_id,
      expiresAt,
    ]
  );

  return inserted.rows[0];
}

// ============================================================================
// GET /api/payments/plans (Public catalog — never returns secrets)
// ============================================================================

async function getPlans(_req, res) {
  return res.status(200).json({
    success: true,
    data: {
      currency: 'INR',
      razorpayConfigured: Boolean(env.razorpayKeyId && env.razorpayKeySecret),
      cycles: Object.values(BILLING_CYCLES),
      plans: Object.values(SUBSCRIPTION_PLANS),
    },
  });
}

// ============================================================================
// POST /api/payments/razorpay/create-order (Authenticated)
// ============================================================================

async function createRazorpayOrder(req, res, next) {
  try {
    const planId = String(req.body?.plan || '').trim().toLowerCase();
    const billingCycle = String(req.body?.billingCycle || 'quarterly')
      .trim()
      .toLowerCase();

    const plan = SUBSCRIPTION_PLANS[planId];
    if (!plan || !plan.isPaid) {
      return res.status(400).json({
        success: false,
        message: 'Select a valid paid plan (Super or Premium 4K).',
      });
    }

    const cycle = BILLING_CYCLES[billingCycle];
    if (!cycle) {
      return res.status(400).json({
        success: false,
        message: 'Select a valid billing cycle (monthly, quarterly, or annual).',
      });
    }

    // Strict OTT transition validation BEFORE calling Razorpay API:
    // prevent paying for a lower tier, duplicate active plan/cycle, or shorter billing cycle.
    const currentSub = await getActiveSubscriptionRow(query, req.user.id);
    const transition = validatePlanTransition(currentSub, plan.id, cycle.id);
    if (!transition.allowed) {
      return res.status(409).json({
        success: false,
        code: transition.code,
        message: transition.message,
      });
    }

    if (!env.razorpayKeyId || !env.razorpayKeySecret) {
      return res.status(503).json({
        success: false,
        message:
          'Razorpay is not configured on the backend yet. Add RAZORPAY_KEY_ID and RAZORPAY_KEY_SECRET to server environment variables.',
      });
    }

    const amountInr = plan.prices[cycle.id];
    const amountPaise = Math.round(amountInr * 100);
    const receipt = `aura_${String(req.user.id).slice(0, 8)}_${Date.now()}`.slice(
      0,
      40
    );

    const basicAuth = Buffer.from(
      `${env.razorpayKeyId}:${env.razorpayKeySecret}`
    ).toString('base64');

    const rzResponse = await fetch('https://api.razorpay.com/v1/orders', {
      method: 'POST',
      headers: {
        Authorization: `Basic ${basicAuth}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        amount: amountPaise,
        currency: 'INR',
        receipt,
        notes: {
          app: env.appName,
          user_id: req.user.id,
          plan: plan.id,
          billing_cycle: cycle.id,
        },
      }),
    });

    const rzData = await rzResponse.json().catch(() => ({}));
    if (!rzResponse.ok || !rzData.id) {
      console.error(
        '[payments.createOrder] Razorpay rejected order:',
        rzResponse.status,
        rzData?.error?.description || 'unknown error'
      );
      return res.status(502).json({
        success: false,
        message:
          rzData?.error?.description ||
          'Unable to create Razorpay order. Please check payment gateway configuration.',
      });
    }

    await query(
      `INSERT INTO public.transactions (
         app_user_id, order_id, plan, billing_cycle, amount, currency,
         status, provider, receipt, created_at, updated_at
       )
       VALUES ($1, $2, $3, $4, $5, 'INR', 'pending', 'razorpay', $6, NOW(), NOW())`,
      [req.user.id, rzData.id, plan.id, cycle.id, amountInr, receipt]
    );

    return res.status(201).json({
      success: true,
      data: {
        orderId: rzData.id,
        amount: amountPaise,
        amountInr,
        currency: 'INR',
        keyId: env.razorpayKeyId,
        plan: plan.id,
        planName: plan.name,
        billingCycle: cycle.id,
        billingLabel: `${cycle.label} (${cycle.shortUnit})`,
        receipt,
        prefill: {
          name: req.user.full_name || req.user.username || 'Aura Stream Viewer',
          email: req.user.email || '',
        },
      },
    });
  } catch (err) {
    next(err);
  }
}

// ============================================================================
// POST /api/payments/razorpay/verify (Authenticated)
// ============================================================================

async function verifyRazorpayPayment(req, res, next) {
  try {
    const orderId = String(req.body?.razorpay_order_id || '').trim();
    const paymentId = String(req.body?.razorpay_payment_id || '').trim();
    const signature = String(req.body?.razorpay_signature || '').trim();

    if (!orderId || !paymentId || !signature) {
      return res.status(400).json({
        success: false,
        message:
          'Missing Razorpay payment confirmation fields (order_id, payment_id, signature).',
      });
    }

    if (!env.razorpayKeySecret) {
      return res.status(503).json({
        success: false,
        message: 'Razorpay secret is not configured on the server.',
      });
    }

    const txRes = await query(
      `SELECT id, app_user_id, order_id, payment_id, plan, billing_cycle, amount, currency, status
       FROM public.transactions
       WHERE order_id = $1 AND app_user_id = $2
       LIMIT 1`,
      [orderId, req.user.id]
    );

    if (txRes.rowCount === 0) {
      return res.status(404).json({
        success: false,
        message: 'Payment order not found for this account.',
      });
    }

    const tx = txRes.rows[0];
    const expectedSignature = computeRazorpayOrderSignature(
      orderId,
      paymentId,
      env.razorpayKeySecret
    );

    if (!isValidHexSignature(signature, expectedSignature)) {
      await query(
        `UPDATE public.transactions
         SET status = 'failed',
             payment_id = $2,
             error_message = 'Invalid Razorpay signature',
             updated_at = NOW()
         WHERE id = $1 AND status <> 'succeeded'`,
        [tx.id, paymentId]
      );
      return res.status(400).json({
        success: false,
        message: 'Payment signature verification failed. No charge was applied.',
      });
    }

    // Idempotent return if webhook or retry already verified this order
    if (tx.status === 'succeeded') {
      const existingSub = await query(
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
        message: 'Subscription already active.',
        data: {
          subscription: formatSubscriptionRecord(existingSub.rows[0]),
          orderId,
          paymentId: tx.payment_id || paymentId,
        },
      });
    }

    const activatedSub = await withTransaction(async (client) => {
      const updatedTx = await client.query(
        `UPDATE public.transactions
         SET status = 'succeeded',
             payment_id = $2,
             signature = $3,
             error_message = NULL,
             paid_at = NOW(),
             updated_at = NOW()
         WHERE id = $1
         RETURNING id, order_id, payment_id, plan, billing_cycle, amount, currency`,
        [tx.id, paymentId, signature]
      );
      return activatePaidSubscription(client, req.user.id, updatedTx.rows[0]);
    });

    const formatted = formatSubscriptionRecord(activatedSub);
    return res.status(200).json({
      success: true,
      message: `${formatted.tierLabel} plan activated successfully!`,
      data: {
        subscription: formatted,
        orderId,
        paymentId,
      },
    });
  } catch (err) {
    next(err);
  }
}

// ============================================================================
// POST /api/payments/razorpay/webhook (Public — HMAC X-Razorpay-Signature)
// ============================================================================

async function handleRazorpayWebhook(req, res, next) {
  try {
    if (!env.razorpayWebhookSecret) {
      return res.status(503).json({
        success: false,
        message: 'Razorpay webhook secret is not configured.',
      });
    }

    const providedSig = req.get('x-razorpay-signature') || '';
    const rawBody =
      typeof req.rawBody === 'string'
        ? req.rawBody
        : JSON.stringify(req.body || {});
    const expectedSig = computeRazorpayWebhookSignature(
      rawBody,
      env.razorpayWebhookSecret
    );

    if (!isValidHexSignature(providedSig, expectedSig)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid webhook signature.',
      });
    }

    const event = String(req.body?.event || '');
    const paymentEntity = req.body?.payload?.payment?.entity;
    const orderEntity = req.body?.payload?.order?.entity;
    const orderId = paymentEntity?.order_id || orderEntity?.id || '';
    const paymentId = paymentEntity?.id || '';

    if (!orderId) {
      return res.status(200).json({ success: true, ignored: true });
    }

    if (event === 'payment.captured' || event === 'order.paid') {
      const txRes = await query(
        `SELECT id, app_user_id, order_id, payment_id, plan, billing_cycle, amount, currency, status
         FROM public.transactions
         WHERE order_id = $1
         LIMIT 1`,
        [orderId]
      );
      if (txRes.rowCount > 0 && txRes.rows[0].status !== 'succeeded') {
        const tx = txRes.rows[0];
        await withTransaction(async (client) => {
          const updatedTx = await client.query(
            `UPDATE public.transactions
             SET status = 'succeeded',
                 payment_id = COALESCE(NULLIF($2, ''), payment_id),
                 error_message = NULL,
                 paid_at = NOW(),
                 updated_at = NOW()
             WHERE id = $1
             RETURNING id, order_id, payment_id, plan, billing_cycle, amount, currency`,
            [tx.id, paymentId]
          );
          if (tx.app_user_id) {
            await activatePaidSubscription(
              client,
              tx.app_user_id,
              updatedTx.rows[0]
            );
          }
        });
      }
    } else if (event === 'payment.failed') {
      await query(
        `UPDATE public.transactions
         SET status = 'failed',
             payment_id = COALESCE(NULLIF($2, ''), payment_id),
             error_message = $3,
             updated_at = NOW()
         WHERE order_id = $1 AND status <> 'succeeded'`,
        [
          orderId,
          paymentId,
          paymentEntity?.error_description || 'Payment failed at gateway.',
        ]
      );
    }

    return res.status(200).json({ success: true, received: true });
  } catch (err) {
    next(err);
  }
}

// ============================================================================
// GET /api/payments/history (Authenticated)
// ============================================================================

async function getPaymentHistory(req, res, next) {
  try {
    const rows = await query(
      `SELECT id, order_id, payment_id, plan, billing_cycle, amount, currency,
              status, provider, receipt, error_message, paid_at, created_at
       FROM public.transactions
       WHERE app_user_id = $1
       ORDER BY created_at DESC
       LIMIT 25`,
      [req.user.id]
    );

    return res.status(200).json({
      success: true,
      data: {
        transactions: rows.rows.map((row) => ({
          id: row.id,
          orderId: row.order_id,
          paymentId: row.payment_id,
          plan: row.plan,
          billingCycle: row.billing_cycle,
          amountInr: Number(row.amount || 0),
          currency: row.currency || 'INR',
          status: row.status,
          provider: row.provider,
          receipt: row.receipt,
          errorMessage: row.error_message || null,
          paidAt: row.paid_at || null,
          createdAt: row.created_at,
        })),
      },
    });
  } catch (err) {
    next(err);
  }
}

// ============================================================================
// POST /api/payments/cancel (Authenticated — downgrade to Mobile Free)
// ============================================================================

async function cancelSubscription(req, res, next) {
  try {
    const currentSub = await getActiveSubscriptionRow(query, req.user.id);
    const transition = validatePlanTransition(
      currentSub,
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
       VALUES ($1, 'mobile_free', 'quarterly', 'inactive', 'razorpay', 0, 'INR', '720p HD', 1, FALSE, NULL, NOW())
       RETURNING id, plan, billing_cycle, status, provider, amount, currency,
                 max_quality, max_screens, is_ad_free, expires_at, created_at`,
      [req.user.id]
    );

    return res.status(200).json({
      success: true,
      message: 'Switched back to Mobile Free plan.',
      data: {
        subscription: formatSubscriptionRecord(inserted.rows[0]),
      },
    });
  } catch (err) {
    next(err);
  }
}

module.exports = {
  getPlans,
  createRazorpayOrder,
  verifyRazorpayPayment,
  handleRazorpayWebhook,
  getPaymentHistory,
  cancelSubscription,
  // Exported for unit tests
  computeRazorpayOrderSignature,
  computeRazorpayWebhookSignature,
};
