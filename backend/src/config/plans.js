const BILLING_CYCLES = {
  monthly: {
    id: 'monthly',
    label: 'Monthly',
    shortUnit: '/mo',
    days: 30,
    rank: 1,
    badge: null,
  },
  quarterly: {
    id: 'quarterly',
    label: 'Quarterly',
    shortUnit: '/3 mos',
    days: 90,
    rank: 2,
    badge: 'Save 30%',
  },
  annual: {
    id: 'annual',
    label: 'Annual',
    shortUnit: '/yr',
    days: 365,
    rank: 3,
    badge: 'Best Value',
  },
};

const SUBSCRIPTION_PLANS = {
  mobile_free: {
    id: 'mobile_free',
    rank: 0,
    name: 'Mobile Free',
    tagline: 'Ad-supported essentials on mobile & web',
    maxQuality: '720p HD',
    maxScreens: 1,
    isAdFree: false,
    adExperience: 'Ad-Supported',
    isMostPopular: false,
    isPaid: false,
    prices: {
      monthly: 0,
      quarterly: 0,
      annual: 0,
    },
    features: [
      'Free movies, catch-up TV & highlights',
      'Watch on 1 screen at a time',
      'Up to 720p HD streaming',
      'Ad-supported playback',
    ],
  },
  super: {
    id: 'super',
    rank: 1,
    name: 'Super',
    tagline: 'All live sports, movies & specials in Full HD',
    maxQuality: '1080p Full HD',
    maxScreens: 2,
    isAdFree: false,
    adExperience: 'Ad-Supported',
    isMostPopular: false,
    isPaid: true,
    prices: {
      monthly: 149,
      quarterly: 299,
      annual: 899,
    },
    features: [
      'Everything in Mobile Free + Top Rated & New Movies',
      'All Live Sports & Live TV channels',
      'Watch on 2 screens simultaneously (TV & Mobile)',
      'Full HD 1080p + Dolby Digital Audio',
    ],
  },
  premium_4k: {
    id: 'premium_4k',
    rank: 2,
    name: 'Premium 4K',
    tagline: 'Zero ads on movies & shows, 4K Dolby Vision',
    maxQuality: '4K Ultra HD + Dolby Vision',
    maxScreens: 4,
    isAdFree: true,
    adExperience: 'Ad-Free Movies & Shows',
    isMostPopular: true,
    isPaid: true,
    prices: {
      monthly: 249,
      quarterly: 499,
      annual: 1499,
    },
    features: [
      'Ad-free movies, Aura Stream Originals & Top Rated releases',
      '4K Ultra HD + Dolby Vision & Atmos',
      'Watch on up to 4 screens simultaneously',
      'Early premiere access & priority streaming',
    ],
  },
};

function resolvePlanMeta(planId) {
  const raw = String(planId || 'mobile_free').trim().toLowerCase();
  if (raw === 'free' || raw === 'mobile_free') return SUBSCRIPTION_PLANS.mobile_free;
  if (raw === 'super' || raw === 'vip_monthly') return SUBSCRIPTION_PLANS.super;
  if (raw === 'premium_4k' || raw === 'vip_annual' || raw === 'vip') {
    return SUBSCRIPTION_PLANS.premium_4k;
  }
  return SUBSCRIPTION_PLANS.mobile_free;
}

function formatSubscriptionRecord(row) {
  const raw = row || {
    plan: 'mobile_free',
    billing_cycle: 'quarterly',
    status: 'inactive',
    provider: null,
    amount: 0,
    currency: 'INR',
    expires_at: null,
  };
  const meta = resolvePlanMeta(raw.plan);
  const notExpired =
    raw.expires_at === null ||
    raw.expires_at === undefined ||
    new Date(raw.expires_at) > new Date();
  const isVip = raw.status === 'active' && meta.isPaid && notExpired;
  const activeMeta = isVip ? meta : SUBSCRIPTION_PLANS.mobile_free;

  return {
    id: raw.id || null,
    plan: isVip ? meta.id : 'mobile_free',
    raw_plan: raw.plan,
    tierLabel: activeMeta.name,
    billing_cycle: raw.billing_cycle || 'quarterly',
    status: isVip ? 'active' : 'inactive',
    provider: raw.provider || null,
    amount_inr: Number(raw.amount || 0),
    currency: raw.currency || 'INR',
    max_quality: isVip ? raw.max_quality || activeMeta.maxQuality : activeMeta.maxQuality,
    max_screens: isVip ? Number(raw.max_screens || activeMeta.maxScreens) : activeMeta.maxScreens,
    is_ad_free: isVip ? Boolean(raw.is_ad_free ?? activeMeta.isAdFree) : false,
    expires_at: isVip ? raw.expires_at : null,
    created_at: raw.created_at || null,
    isVip,
    isAdFree: isVip ? Boolean(raw.is_ad_free ?? activeMeta.isAdFree) : false,
    maxQuality: isVip ? raw.max_quality || activeMeta.maxQuality : activeMeta.maxQuality,
    maxScreens: isVip ? Number(raw.max_screens || activeMeta.maxScreens) : activeMeta.maxScreens,
  };
}

function formatDateShort(dateVal) {
  if (!dateVal) return null;
  const d = new Date(dateVal);
  if (Number.isNaN(d.getTime())) return null;
  return d.toISOString().split('T')[0];
}

/**
 * Validates whether a user with `currentSub` may transition to `(targetPlanId, targetCycleId)`.
 * Enforces strict OTT rules while the current paid plan has NOT expired:
 *  - No downgrade to a lower tier (e.g., Premium 4K -> Super or Mobile Free)
 *  - No duplicate purchase of the exact same active tier + billing cycle
 *  - No downgrade to a shorter billing cycle within the same active tier
 * Upgrades to a higher tier or longer cycle on the same tier are allowed.
 */
function validatePlanTransition(currentSub, targetPlanId, targetCycleId = 'quarterly') {
  const active = formatSubscriptionRecord(currentSub);
  const targetPlan = resolvePlanMeta(targetPlanId);
  const targetCycle = BILLING_CYCLES[targetCycleId] || BILLING_CYCLES.quarterly;

  if (!active.isVip) {
    return { allowed: true };
  }

  const currentPlan = resolvePlanMeta(active.plan);
  const currentCycle = BILLING_CYCLES[active.billing_cycle] || BILLING_CYCLES.monthly;
  const expiryLabel = formatDateShort(active.expires_at) || 'your current cycle ends';

  if (targetPlan.rank < currentPlan.rank) {
    return {
      allowed: false,
      code: 'DOWNGRADE_NOT_ALLOWED',
      message: `Your ${currentPlan.name} plan is active until ${expiryLabel}. You cannot switch or pay for ${targetPlan.name} until your current plan expires.`,
    };
  }

  if (targetPlan.rank === currentPlan.rank) {
    if (targetCycle.rank === currentCycle.rank) {
      return {
        allowed: false,
        code: 'ALREADY_ACTIVE',
        message: `You already have an active ${currentPlan.name} (${currentCycle.label}) plan until ${expiryLabel}.`,
      };
    }
    if (targetCycle.rank < currentCycle.rank) {
      return {
        allowed: false,
        code: 'CYCLE_DOWNGRADE_NOT_ALLOWED',
        message: `Your ${currentPlan.name} (${currentCycle.label}) plan is active until ${expiryLabel}. You cannot switch to a shorter ${targetCycle.label} cycle until it expires.`,
      };
    }
  }

  return { allowed: true };
}

module.exports = {
  BILLING_CYCLES,
  SUBSCRIPTION_PLANS,
  resolvePlanMeta,
  formatSubscriptionRecord,
  validatePlanTransition,
};
