const { describe, it, beforeEach, afterEach } = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const request = require('supertest');

const env = require('../src/config/env');
const db = require('../src/config/db');
const app = require('../src/app');
const { signAccessToken } = require('../src/utils/crypto');
const {
  computeRazorpayOrderSignature,
  computeRazorpayWebhookSignature,
} = require('../src/controllers/paymentController');

function createPaymentsMockPool() {
  const userId = '22222222-2222-2222-2222-222222222222';
  const store = {
    users: [
      {
        id: userId,
        full_name: 'Razorpay Tester',
        username: 'rzp_tester',
        email: 'rzp@example.com',
        is_email_verified: true,
        account_status: 'active',
      },
    ],
    user_roles: [
      { user_id: 'admin-uuid-1111', role: 'admin' },
    ],
    transactions: [],
    subscriptions: [],
  };

  async function query(sql, params = []) {
    const q = sql.replace(/\s+/g, ' ').trim();

    if (q === 'BEGIN' || q === 'COMMIT' || q === 'ROLLBACK') {
      return { rows: [], rowCount: 0 };
    }

    if (q.includes('FROM public.users WHERE id = $1')) {
      const u = store.users.find((x) => x.id === params[0]);
      return { rows: u ? [u] : [], rowCount: u ? 1 : 0 };
    }

    if (q.startsWith('INSERT INTO public.transactions')) {
      const row = {
        id: crypto.randomUUID(),
        app_user_id: params[0],
        order_id: params[1],
        payment_id: null,
        signature: null,
        plan: params[2],
        billing_cycle: params[3],
        amount: params[4],
        currency: 'INR',
        status: 'pending',
        provider: 'razorpay',
        receipt: params[5],
        error_message: null,
        paid_at: null,
        created_at: new Date(),
        updated_at: new Date(),
      };
      store.transactions.push(row);
      return { rows: [row], rowCount: 1 };
    }

    if (q.includes('FROM public.transactions WHERE order_id = $1 AND app_user_id = $2')) {
      const rows = store.transactions.filter(
        (t) => t.order_id === params[0] && t.app_user_id === params[1]
      );
      return { rows, rowCount: rows.length };
    }

    if (q.includes('FROM public.transactions WHERE order_id = $1 LIMIT 1')) {
      const rows = store.transactions.filter((t) => t.order_id === params[0]);
      return { rows, rowCount: rows.length };
    }

    if (q.startsWith("UPDATE public.transactions SET status = 'succeeded'")) {
      const tx = store.transactions.find((t) => t.id === params[0]);
      if (!tx) return { rows: [], rowCount: 0 };
      tx.status = 'succeeded';
      tx.payment_id = params[1] || tx.payment_id;
      if (params.length >= 3) tx.signature = params[2];
      tx.error_message = null;
      tx.paid_at = new Date();
      tx.updated_at = new Date();
      return { rows: [tx], rowCount: 1 };
    }

    if (q.startsWith("UPDATE public.transactions SET status = 'failed'")) {
      const tx = store.transactions.find(
        (t) => t.id === params[0] || t.order_id === params[0]
      );
      if (tx && tx.status !== 'succeeded') {
        tx.status = 'failed';
        tx.payment_id = params[1] || tx.payment_id;
        tx.error_message = params[2] || 'Invalid Razorpay signature';
      }
      return { rows: tx ? [tx] : [], rowCount: tx ? 1 : 0 };
    }

    if (q.startsWith('DELETE FROM public.subscriptions WHERE app_user_id = $1')) {
      store.subscriptions = store.subscriptions.filter(
        (s) => s.app_user_id !== params[0]
      );
      return { rows: [], rowCount: 1 };
    }

    if (q.includes("INSERT INTO public.subscriptions") && q.includes("'active'")) {
      const row = {
        id: crypto.randomUUID(),
        app_user_id: params[0],
        plan: params[1],
        billing_cycle: params[2],
        status: 'active',
        provider: 'razorpay',
        amount: params[3],
        currency: params[4],
        max_quality: params[5],
        max_screens: params[6],
        is_ad_free: params[7],
        order_id: params[8],
        payment_id: params[9],
        expires_at: params[10],
        created_at: new Date(),
      };
      store.subscriptions.push(row);
      return { rows: [row], rowCount: 1 };
    }

    if (q.includes("INSERT INTO public.subscriptions") && q.includes("'mobile_free'")) {
      const row = {
        id: crypto.randomUUID(),
        app_user_id: params[0],
        plan: 'mobile_free',
        billing_cycle: 'quarterly',
        status: 'inactive',
        provider: 'razorpay',
        amount: 0,
        currency: 'INR',
        max_quality: '720p HD',
        max_screens: 1,
        is_ad_free: false,
        expires_at: null,
        created_at: new Date(),
      };
      store.subscriptions.push(row);
      return { rows: [row], rowCount: 1 };
    }

    if (q.includes('FROM public.subscriptions WHERE app_user_id = $1')) {
      const rows = store.subscriptions
        .filter((s) => s.app_user_id === params[0])
        .slice(-1);
      return { rows, rowCount: rows.length };
    }

    if (q.includes('FROM public.user_roles WHERE user_id = $1')) {
      const match = store.user_roles.filter(
        (r) => r.user_id === params[0] && r.role === 'admin'
      );
      return { rows: match, rowCount: match.length };
    }

    if (q.includes('FROM public.transactions t LEFT JOIN public.users u')) {
      const rows = store.transactions.map((t) => ({
        ...t,
        customer_email: 'rzp@example.com',
        customer_name: 'Razorpay Tester',
      }));
      return { rows, rowCount: rows.length };
    }

    if (q.includes('SELECT count(*)::int AS count FROM public.subscriptions')) {
      const count = store.subscriptions.filter(
        (s) =>
          s.status === 'active' &&
          !['free', 'mobile_free'].includes(s.plan) &&
          (!s.expires_at || new Date(s.expires_at) > new Date())
      ).length;
      return { rows: [{ count }], rowCount: 1 };
    }

    if (q.includes('FROM public.transactions WHERE id = $1 LIMIT 1')) {
      const rows = store.transactions.filter((t) => t.id === params[0]);
      return { rows, rowCount: rows.length };
    }

    if (q.startsWith("UPDATE public.transactions SET status = 'refunded'")) {
      const tx = store.transactions.find(
        (t) => t.id === params[0] || t.payment_id === params[0]
      );
      if (!tx) return { rows: [], rowCount: 0 };
      tx.status = 'refunded';
      tx.refund_id = params[1];
      tx.refund_amount = params[2] ?? tx.amount;
      tx.refund_reason = params[3] || null;
      tx.refunded_at = new Date();
      return { rows: [tx], rowCount: 1 };
    }

    if (q.startsWith("UPDATE public.subscriptions SET plan = 'mobile_free'")) {
      store.subscriptions = store.subscriptions.map((s) =>
        s.app_user_id === params[0]
          ? {
              ...s,
              plan: 'mobile_free',
              status: 'inactive',
              amount: 0,
              expires_at: null,
            }
          : s
      );
      return { rows: [], rowCount: 1 };
    }

    if (q.includes('FROM public.transactions WHERE app_user_id = $1')) {
      const rows = store.transactions
        .filter((t) => t.app_user_id === params[0])
        .sort((a, b) => b.created_at - a.created_at);
      return { rows, rowCount: rows.length };
    }

    throw new Error(`Unhandled SQL in payments test mock: ${q}`);
  }

  return { store, query, connect: async () => ({ query, release: () => {} }) };
}

describe('Aura Stream Razorpay Payment APIs (/api/payments)', () => {
  let mockPool;
  let token;
  let origFetch;
  let origKeyId;
  let origKeySecret;
  let origWebhookSecret;

  beforeEach(() => {
    origFetch = global.fetch;
    origKeyId = env.razorpayKeyId;
    origKeySecret = env.razorpayKeySecret;
    origWebhookSecret = env.razorpayWebhookSecret;

    env.razorpayKeyId = 'rzp_test_mock_key';
    env.razorpayKeySecret = 'rzp_test_mock_secret';
    env.razorpayWebhookSecret = 'rzp_webhook_secret';

    mockPool = createPaymentsMockPool();
    db.setPool(mockPool);
    token = signAccessToken(mockPool.store.users[0]);

    let orderSeq = 0;
    global.fetch = async (url, opts = {}) => {
      const urlStr = String(url);
      if (urlStr.includes('/auth/v1/user')) {
        const authHdr = opts.headers?.Authorization || '';
        if (authHdr === 'Bearer valid-admin-token') {
          return {
            ok: true,
            status: 200,
            json: async () => ({ id: 'admin-uuid-1111', email: 'admin@aura.tv' }),
          };
        }
        if (authHdr === 'Bearer valid-viewer-token') {
          return {
            ok: true,
            status: 200,
            json: async () => ({ id: 'viewer-uuid-9999', email: 'user@aura.tv' }),
          };
        }
        return { ok: false, status: 401, json: async () => ({}) };
      }
      if (urlStr.includes('/refund')) {
        const body = JSON.parse(opts.body || '{}');
        return {
          ok: true,
          status: 200,
          json: async () => ({
            id: 'rfnd_test_999',
            amount: body.amount,
            status: 'processed',
          }),
        };
      }
      orderSeq += 1;
      const body = JSON.parse(opts.body);
      const id = orderSeq === 1 ? 'order_test_123456' : `order_test_${orderSeq}`;
      return {
        ok: true,
        status: 200,
        json: async () => ({
          id,
          amount: body.amount,
          currency: body.currency,
          receipt: body.receipt,
        }),
      };
    };
  });

  afterEach(() => {
    global.fetch = origFetch;
    env.razorpayKeyId = origKeyId;
    env.razorpayKeySecret = origKeySecret;
    env.razorpayWebhookSecret = origWebhookSecret;
  });

  it('returns public plans catalog without leaking Razorpay secret', async () => {
    const res = await request(app).get('/api/payments/plans');
    assert.equal(res.status, 200);
    assert.equal(res.body.data.plans.length, 3);
    const superPlan = res.body.data.plans.find((p) => p.id === 'super');
    const premiumPlan = res.body.data.plans.find((p) => p.id === 'premium_4k');
    assert.equal(superPlan.prices.quarterly, 299);
    assert.equal(premiumPlan.prices.quarterly, 499);
    assert.equal(JSON.stringify(res.body).includes('rzp_test_mock_secret'), false);
  });

  it('creates an order using authoritative server price (ignoring spoofed client amount)', async () => {
    const res = await request(app)
      .post('/api/payments/razorpay/create-order')
      .set('Authorization', `Bearer ${token}`)
      .send({ plan: 'premium_4k', billingCycle: 'quarterly', amount: 1 });
    assert.equal(res.status, 201);
    assert.equal(res.body.data.orderId, 'order_test_123456');
    assert.equal(res.body.data.amountInr, 499);
    assert.equal(res.body.data.amount, 49900);
    assert.equal(res.body.data.keyId, 'rzp_test_mock_key');
    assert.equal(JSON.stringify(res.body).includes('rzp_test_mock_secret'), false);
  });

  it('rejects tampered signature and verifies valid HMAC-SHA256 payment idempotently', async () => {
    await request(app)
      .post('/api/payments/razorpay/create-order')
      .set('Authorization', `Bearer ${token}`)
      .send({ plan: 'super', billingCycle: 'quarterly' });

    const badRes = await request(app)
      .post('/api/payments/razorpay/verify')
      .set('Authorization', `Bearer ${token}`)
      .send({
        razorpay_order_id: 'order_test_123456',
        razorpay_payment_id: 'pay_test_999',
        razorpay_signature: 'deadbeefinvalid',
      });
    assert.equal(badRes.status, 400);
    assert.equal(mockPool.store.subscriptions.length, 0);

    const validSig = computeRazorpayOrderSignature(
      'order_test_123456',
      'pay_test_999',
      env.razorpayKeySecret
    );
    const okRes = await request(app)
      .post('/api/payments/razorpay/verify')
      .set('Authorization', `Bearer ${token}`)
      .send({
        razorpay_order_id: 'order_test_123456',
        razorpay_payment_id: 'pay_test_999',
        razorpay_signature: validSig,
      });
    assert.equal(okRes.status, 200);
    assert.equal(okRes.body.data.subscription.isVip, true);
    assert.equal(okRes.body.data.subscription.plan, 'super');
    assert.equal(okRes.body.data.subscription.maxScreens, 2);

    // Retry should remain idempotent
    const retryRes = await request(app)
      .post('/api/payments/razorpay/verify')
      .set('Authorization', `Bearer ${token}`)
      .send({
        razorpay_order_id: 'order_test_123456',
        razorpay_payment_id: 'pay_test_999',
        razorpay_signature: validSig,
      });
    assert.equal(retryRes.status, 200);
    assert.equal(mockPool.store.subscriptions.length, 1);

    // Billing history excludes signature
    const histRes = await request(app)
      .get('/api/payments/history')
      .set('Authorization', `Bearer ${token}`);
    assert.equal(histRes.status, 200);
    assert.equal(histRes.body.data.transactions.length, 1);
    assert.equal(histRes.body.data.transactions[0].status, 'succeeded');
    assert.equal(histRes.body.data.transactions[0].amountInr, 299);
    assert.equal(histRes.body.data.transactions[0].signature, undefined);

    // Active Super blocks cancel/downgrade until expiry
    const blockedCancel = await request(app)
      .post('/api/payments/cancel')
      .set('Authorization', `Bearer ${token}`);
    assert.equal(blockedCancel.status, 409);
    assert.equal(blockedCancel.body.code, 'DOWNGRADE_NOT_ALLOWED');

    // Active Super (quarterly) blocks duplicate same-plan/cycle purchase
    const dupOrder = await request(app)
      .post('/api/payments/razorpay/create-order')
      .set('Authorization', `Bearer ${token}`)
      .send({ plan: 'super', billingCycle: 'quarterly' });
    assert.equal(dupOrder.status, 409);
    assert.equal(dupOrder.body.code, 'ALREADY_ACTIVE');

    // Active Super (quarterly) blocks shorter cycle (monthly)
    const shorterCycle = await request(app)
      .post('/api/payments/razorpay/create-order')
      .set('Authorization', `Bearer ${token}`)
      .send({ plan: 'super', billingCycle: 'monthly' });
    assert.equal(shorterCycle.status, 409);
    assert.equal(shorterCycle.body.code, 'CYCLE_DOWNGRADE_NOT_ALLOWED');

    // Active Super (quarterly) allows upgrading to Premium 4K
    const upgradeOrder = await request(app)
      .post('/api/payments/razorpay/create-order')
      .set('Authorization', `Bearer ${token}`)
      .send({ plan: 'premium_4k', billingCycle: 'quarterly' });
    assert.equal(upgradeOrder.status, 201);

    // Verify Premium 4K upgrade and confirm downgrade back to Super is blocked
    const upgradeSig = computeRazorpayOrderSignature(
      upgradeOrder.body.data.orderId,
      'pay_upgrade_001',
      env.razorpayKeySecret
    );
    await request(app)
      .post('/api/payments/razorpay/verify')
      .set('Authorization', `Bearer ${token}`)
      .send({
        razorpay_order_id: upgradeOrder.body.data.orderId,
        razorpay_payment_id: 'pay_upgrade_001',
        razorpay_signature: upgradeSig,
      });

    const downgradeToSuper = await request(app)
      .post('/api/payments/razorpay/create-order')
      .set('Authorization', `Bearer ${token}`)
      .send({ plan: 'super', billingCycle: 'annual' });
    assert.equal(downgradeToSuper.status, 409);
    assert.equal(downgradeToSuper.body.code, 'DOWNGRADE_NOT_ALLOWED');

    // Once expired, switching back to Mobile Free succeeds
    mockPool.store.subscriptions[0].expires_at = new Date(
      Date.now() - 24 * 60 * 60 * 1000
    );
    const cancelRes = await request(app)
      .post('/api/payments/cancel')
      .set('Authorization', `Bearer ${token}`);
    assert.equal(cancelRes.status, 200);
    assert.equal(cancelRes.body.data.subscription.isVip, false);
    assert.equal(cancelRes.body.data.subscription.plan, 'mobile_free');
  });

  it('activates subscription via signed Razorpay webhook', async () => {
    await request(app)
      .post('/api/payments/razorpay/create-order')
      .set('Authorization', `Bearer ${token}`)
      .send({ plan: 'premium_4k', billingCycle: 'annual' });

    const payload = JSON.stringify({
      event: 'payment.captured',
      payload: {
        payment: {
          entity: {
            id: 'pay_webhook_777',
            order_id: 'order_test_123456',
          },
        },
      },
    });
    const sig = computeRazorpayWebhookSignature(payload, env.razorpayWebhookSecret);

    const hookRes = await request(app)
      .post('/api/payments/razorpay/webhook')
      .set('Content-Type', 'application/json')
      .set('X-Razorpay-Signature', sig)
      .send(payload);
    assert.equal(hookRes.status, 200);
    assert.equal(mockPool.store.subscriptions.length, 1);
    assert.equal(mockPool.store.subscriptions[0].plan, 'premium_4k');
    assert.equal(mockPool.store.subscriptions[0].is_ad_free, true);
  });

  it('enforces admin role on revenue list and processes Razorpay refund idempotently', async () => {
    // Seed one succeeded transaction via normal order + verify
    await request(app)
      .post('/api/payments/razorpay/create-order')
      .set('Authorization', `Bearer ${token}`)
      .send({ plan: 'premium_4k', billingCycle: 'quarterly' });
    const sig = computeRazorpayOrderSignature(
      'order_test_123456',
      'pay_rev_001',
      env.razorpayKeySecret
    );
    await request(app)
      .post('/api/payments/razorpay/verify')
      .set('Authorization', `Bearer ${token}`)
      .send({
        razorpay_order_id: 'order_test_123456',
        razorpay_payment_id: 'pay_rev_001',
        razorpay_signature: sig,
      });

    // Rejects missing / non-admin tokens
    const unauth = await request(app).get('/api/payments/admin/transactions');
    assert.equal(unauth.status, 401);

    const nonAdmin = await request(app)
      .get('/api/payments/admin/transactions')
      .set('Authorization', 'Bearer valid-viewer-token');
    assert.equal(nonAdmin.status, 403);

    // Admin sees revenue KPIs and payment list without signature
    const listRes = await request(app)
      .get('/api/payments/admin/transactions')
      .set('Authorization', 'Bearer valid-admin-token');
    assert.equal(listRes.status, 200);
    assert.equal(listRes.body.data.summary.grossRevenueInr, 499);
    assert.equal(listRes.body.data.summary.netRevenueInr, 499);
    assert.equal(listRes.body.data.summary.activePaidSubscriptions, 1);
    const txId = listRes.body.data.transactions[0].id;
    assert.equal(listRes.body.data.transactions[0].signature, undefined);

    // Admin issues refund -> marks refunded & revokes subscription
    const refundRes = await request(app)
      .post('/api/payments/admin/refund')
      .set('Authorization', 'Bearer valid-admin-token')
      .send({
        transactionId: txId,
        reason: 'Customer requested cancellation',
        revokeSubscription: true,
      });
    assert.equal(refundRes.status, 200);
    assert.equal(refundRes.body.data.transaction.status, 'refunded');
    assert.equal(refundRes.body.data.transaction.refundId, 'rfnd_test_999');
    assert.equal(refundRes.body.data.subscriptionRevoked, true);
    assert.equal(mockPool.store.subscriptions[0].plan, 'mobile_free');

    // Duplicate refund rejected
    const dupRefund = await request(app)
      .post('/api/payments/admin/refund')
      .set('Authorization', 'Bearer valid-admin-token')
      .send({ transactionId: txId });
    assert.equal(dupRefund.status, 409);

    // Net revenue drops to 0 after full refund
    const afterList = await request(app)
      .get('/api/payments/admin/transactions')
      .set('Authorization', 'Bearer valid-admin-token');
    assert.equal(afterList.body.data.summary.grossRevenueInr, 499);
    assert.equal(afterList.body.data.summary.refundedAmountInr, 499);
    assert.equal(afterList.body.data.summary.netRevenueInr, 0);
    assert.equal(afterList.body.data.summary.activePaidSubscriptions, 0);

    // User's own billing history shows refunded status & details
    const userHist = await request(app)
      .get('/api/payments/history')
      .set('Authorization', `Bearer ${token}`);
    assert.equal(userHist.status, 200);
    assert.equal(userHist.body.data.transactions[0].status, 'refunded');
    assert.equal(userHist.body.data.transactions[0].refundId, 'rfnd_test_999');
    assert.equal(
      userHist.body.data.transactions[0].refundReason,
      'Customer requested cancellation'
    );
  });
});
