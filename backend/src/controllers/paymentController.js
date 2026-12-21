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
         WHERE order_id = $1 AND status <> 'succeeded' AND status <> 'refunded'`,
        [
          orderId,
          paymentId,
          paymentEntity?.error_description || 'Payment failed at gateway.',
        ]
      );
    } else if (event === 'refund.processed' || event === 'refund.created') {
      const refundEntity = req.body?.payload?.refund?.entity;
      const refundPaymentId = refundEntity?.payment_id || paymentId || '';
      const refundId = refundEntity?.id || '';
      const refundAmtInr = refundEntity?.amount
        ? Number(refundEntity.amount) / 100
        : null;
      if (refundPaymentId) {
        await query(
          `UPDATE public.transactions
           SET status = 'refunded',
               refund_id = COALESCE(NULLIF($2, ''), refund_id),
               refund_amount = COALESCE($3, amount),
               refunded_at = COALESCE(refunded_at, NOW()),
               updated_at = NOW()
           WHERE payment_id = $1 AND status = 'succeeded'`,
          [refundPaymentId, refundId, refundAmtInr]
        );
      }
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
              status, provider, receipt, error_message, paid_at,
              refund_id, refund_amount, refund_reason, refunded_at, created_at
       FROM public.transactions
       WHERE app_user_id = $1
       ORDER BY created_at DESC
       LIMIT 50`,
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
          refundId: row.refund_id || null,
          refundAmountInr: Number(row.refund_amount || 0),
          refundReason: row.refund_reason || null,
          refundedAt: row.refunded_at || null,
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

// ============================================================================
// ADMIN REVENUE, ALL PAYMENTS & RAZORPAY REFUNDS (Supabase Admin Auth)
// ============================================================================

async function adminListTransactions(req, res, next) {
  try {
    const statusFilter = String(req.query?.status || 'all').trim().toLowerCase();
    const search = String(req.query?.search || '').trim().toLowerCase();

    const rows = await query(
      `SELECT
         t.id, t.app_user_id, t.user_id, t.order_id, t.payment_id,
         t.plan, t.billing_cycle, t.amount, t.currency, t.status,
         t.provider, t.receipt, t.error_message, t.paid_at,
         t.refund_id, t.refund_amount, t.refund_reason, t.refunded_at,
         t.created_at,
         COALESCE(u.email, au.email, u.username, 'Viewer') AS customer_email,
         COALESCE(u.full_name, u.username, au.email, 'Aura Viewer') AS customer_name
       FROM public.transactions t
       LEFT JOIN public.users u ON u.id = t.app_user_id
       LEFT JOIN auth.users au ON au.id = t.user_id
       ORDER BY t.created_at DESC
       LIMIT 200`
    );

    const activeSubsRes = await query(
      `SELECT count(*)::int AS count
       FROM public.subscriptions
       WHERE status = 'active'
         AND plan NOT IN ('free', 'mobile_free')
         AND (expires_at IS NULL OR expires_at > NOW())`
    );

    let grossRevenueInr = 0;
    let refundedAmountInr = 0;
    let succeededCount = 0;
    let pendingCount = 0;
    let failedCount = 0;
    let refundedCount = 0;

    const mapped = rows.rows.map((row) => {
      const amount = Number(row.amount || 0);
      const status = String(row.status || 'pending').toLowerCase();
      const refundAmount =
        status === 'refunded' ? Number(row.refund_amount || amount) : 0;

      if (status === 'succeeded') {
        grossRevenueInr += amount;
        succeededCount += 1;
      } else if (status === 'refunded') {
        grossRevenueInr += amount;
        refundedAmountInr += refundAmount;
        refundedCount += 1;
      } else if (status === 'failed') {
        failedCount += 1;
      } else {
        pendingCount += 1;
      }

      return {
        id: row.id,
        customerEmail: row.customer_email || 'Viewer',
        customerName: row.customer_name || 'Aura Viewer',
        orderId: row.order_id,
        paymentId: row.payment_id,
        plan: row.plan,
        billingCycle: row.billing_cycle,
        amountInr: amount,
        currency: row.currency || 'INR',
        status,
        provider: row.provider || 'razorpay',
        receipt: row.receipt,
        errorMessage: row.error_message || null,
        paidAt: row.paid_at || null,
        refundId: row.refund_id || null,
        refundAmountInr: refundAmount,
        refundReason: row.refund_reason || null,
        refundedAt: row.refunded_at || null,
        createdAt: row.created_at,
      };
    });

    const filtered = mapped.filter((tx) => {
      if (statusFilter !== 'all' && tx.status !== statusFilter) return false;
      if (!search) return true;
      return (
        String(tx.customerEmail).toLowerCase().includes(search) ||
        String(tx.customerName).toLowerCase().includes(search) ||
        String(tx.orderId || '').toLowerCase().includes(search) ||
        String(tx.paymentId || '').toLowerCase().includes(search) ||
        String(tx.plan || '').toLowerCase().includes(search) ||
        String(tx.refundId || '').toLowerCase().includes(search)
      );
    });

    const netRevenueInr = Math.max(0, grossRevenueInr - refundedAmountInr);

    return res.status(200).json({
      success: true,
      data: {
        summary: {
          grossRevenueInr,
          netRevenueInr,
          refundedAmountInr,
          totalPayments: mapped.length,
          succeededCount,
          pendingCount,
          failedCount,
          refundedCount,
          activePaidSubscriptions: Number(activeSubsRes.rows[0]?.count || 0),
        },
        transactions: filtered,
      },
    });
  } catch (err) {
    next(err);
  }
}

async function adminRefundTransaction(req, res, next) {
  try {
    const transactionId = String(req.body?.transactionId || '').trim();
    const reason =
      String(req.body?.reason || '').trim().slice(0, 240) ||
      'Refunded by Aura Stream Admin';
    const revokeSubscription = req.body?.revokeSubscription !== false;

    if (!transactionId) {
      return res.status(400).json({
        success: false,
        message: 'transactionId is required.',
      });
    }

    if (!env.razorpayKeyId || !env.razorpayKeySecret) {
      return res.status(503).json({
        success: false,
        message:
          'Razorpay is not configured on the backend. Add RAZORPAY_KEY_ID and RAZORPAY_KEY_SECRET to server environment variables.',
      });
    }

    const txRes = await query(
      `SELECT id, app_user_id, user_id, order_id, payment_id, plan, amount, currency, status
       FROM public.transactions
       WHERE id = $1
       LIMIT 1`,
      [transactionId]
    );

    if (txRes.rowCount === 0) {
      return res.status(404).json({
        success: false,
        message: 'Transaction not found.',
      });
    }

    const tx = txRes.rows[0];
    if (tx.status === 'refunded') {
      return res.status(409).json({
        success: false,
        message: 'This payment has already been refunded.',
      });
    }
    if (tx.status !== 'succeeded') {
      return res.status(409).json({
        success: false,
        message: `Only succeeded payments can be refunded (current status: ${tx.status}).`,
      });
    }
    if (!tx.payment_id) {
      return res.status(400).json({
        success: false,
        message: 'This transaction has no Razorpay payment ID to refund.',
      });
    }

    const amountInr = Number(tx.amount || 0);
    const amountPaise = Math.round(amountInr * 100);
    const basicAuth = Buffer.from(
      `${env.razorpayKeyId}:${env.razorpayKeySecret}`
    ).toString('base64');

    const rzRes = await fetch(
      `https://api.razorpay.com/v1/payments/${encodeURIComponent(tx.payment_id)}/refund`,
      {
        method: 'POST',
        headers: {
          Authorization: `Basic ${basicAuth}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          amount: amountPaise,
          speed: 'normal',
          notes: {
            reason,
            transaction_id: tx.id,
            refunded_by: req.adminUser?.id || 'admin',
          },
        }),
      }
    );

    const rzData = await rzRes.json().catch(() => ({}));
    if (!rzRes.ok || !rzData.id) {
      console.error(
        '[payments.adminRefund] Razorpay refund error:',
        rzRes.status,
        rzData?.error?.description || 'unknown error'
      );
      return res.status(502).json({
        success: false,
        message:
          rzData?.error?.description ||
          'Razorpay rejected the refund request. Please check your Razorpay Dashboard.',
      });
    }

    const updated = await withTransaction(async (client) => {
      const txUpdate = await client.query(
        `UPDATE public.transactions
         SET status = 'refunded',
             refund_id = $2,
             refund_amount = $3,
             refund_reason = $4,
             refunded_at = NOW(),
             refunded_by = $5,
             updated_at = NOW()
         WHERE id = $1
         RETURNING id, order_id, payment_id, status, refund_id, refund_amount, refund_reason, refunded_at`,
        [
          tx.id,
          rzData.id,
          amountInr,
          reason,
          req.adminUser?.id || null,
        ]
      );

      if (revokeSubscription && tx.app_user_id) {
        await client.query(
          `UPDATE public.subscriptions
           SET plan = 'mobile_free',
               status = 'inactive',
               amount = 0,
               max_quality = '720p HD',
               max_screens = 1,
               is_ad_free = FALSE,
               expires_at = NULL,
               updated_at = NOW()
           WHERE app_user_id = $1
             AND (order_id = $2 OR payment_id = $3 OR status = 'active')`,
          [tx.app_user_id, tx.order_id, tx.payment_id]
        );
      }

      return txUpdate.rows[0];
    });

    return res.status(200).json({
      success: true,
      message: `Refund of ₹${amountInr} initiated via Razorpay (Ref: ${updated.refund_id}).`,
      data: {
        transaction: {
          id: updated.id,
          orderId: updated.order_id,
          paymentId: updated.payment_id,
          status: updated.status,
          refundId: updated.refund_id,
          refundAmountInr: Number(updated.refund_amount || amountInr),
          refundReason: updated.refund_reason,
          refundedAt: updated.refunded_at,
        },
        subscriptionRevoked: Boolean(revokeSubscription && tx.app_user_id),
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
  adminListTransactions,
  adminRefundTransaction,
  // Exported for unit tests
  computeRazorpayOrderSignature,
  computeRazorpayWebhookSignature,
};
