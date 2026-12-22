import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/responsive/responsive_layout.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/subscription_access.dart';
import '../../providers/auth_provider.dart';
import '../../providers/profile_provider.dart';
import '../../services/auth_api_service.dart';
import '../../services/razorpay_checkout.dart';

/// Amber-to-coral signature gradient for Aura Stream Subscription UI.
const LinearGradient kUpgradeGradient = LinearGradient(
  colors: [Color(0xFFF59E0B), Color(0xFFFB7185)],
  begin: Alignment.centerLeft,
  end: Alignment.centerRight,
);

const Color kUpgradeAmber = Color(0xFFF59E0B);
const Color kUpgradeCoral = Color(0xFFFB7185);
const Color kAdAccentGreen = Color(0xFF34D399);

class _PlanSpec {
  final String id;
  final String name;
  final String tagline;
  final String maxQuality;
  final int maxScreens;
  final String adExperience;
  final bool isMostPopular;
  final bool isPaid;
  final Map<String, int> prices;
  final List<String> features;

  const _PlanSpec({
    required this.id,
    required this.name,
    required this.tagline,
    required this.maxQuality,
    required this.maxScreens,
    required this.adExperience,
    this.isMostPopular = false,
    required this.isPaid,
    required this.prices,
    required this.features,
  });
}

const List<_PlanSpec> _kDefaultPlans = [
  _PlanSpec(
    id: 'mobile_free',
    name: 'Mobile Free',
    tagline: 'Ad-supported essentials on mobile & web',
    maxQuality: '720p HD',
    maxScreens: 1,
    adExperience: 'Ad-Supported',
    isPaid: false,
    prices: {'monthly': 0, 'quarterly': 0, 'annual': 0},
    features: [
      'Free movies, catch-up TV & highlights',
      'Watch on 1 screen at a time',
      'Up to 720p HD streaming',
      'Ad-supported playback',
    ],
  ),
  _PlanSpec(
    id: 'super',
    name: 'Super',
    tagline: 'All live sports, movies & specials in Full HD',
    maxQuality: '1080p Full HD',
    maxScreens: 2,
    adExperience: 'Ad-Supported',
    isPaid: true,
    prices: {'monthly': 149, 'quarterly': 299, 'annual': 899},
    features: [
      'Everything in Mobile Free + Top Rated & New Movies',
      'All Live Sports & Live TV channels',
      'Watch on 2 screens simultaneously (TV & Mobile)',
      'Full HD 1080p + Dolby Digital Audio',
    ],
  ),
  _PlanSpec(
    id: 'premium_4k',
    name: 'Premium 4K',
    tagline: 'Zero ads on movies & shows, 4K Dolby Vision',
    maxQuality: '4K Ultra HD + Dolby Vision',
    maxScreens: 4,
    adExperience: 'Ad-Free Movies & Shows',
    isMostPopular: true,
    isPaid: true,
    prices: {'monthly': 249, 'quarterly': 499, 'annual': 1499},
    features: [
      'Ad-free movies, Aura Stream Originals & Top Rated releases',
      '4K Ultra HD + Dolby Vision & Atmos',
      'Watch on up to 4 screens simultaneously',
      'Early premiere access & priority streaming',
    ],
  ),
];

/// Full Subscription & Razorpay Checkout Screen (`/subscribe`).
/// Modeled after the reference 3-tier pricing layout with Aura Stream branding.
class SubscriptionPlansScreen extends StatefulWidget {
  final String? reasonTitle;

  const SubscriptionPlansScreen({super.key, this.reasonTitle});

  @override
  State<SubscriptionPlansScreen> createState() =>
      _SubscriptionPlansScreenState();
}

class _SubscriptionPlansScreenState extends State<SubscriptionPlansScreen> {
  final AuthApiService _apiService = AuthApiService();

  String _selectedCycle = 'quarterly';
  String? _busyPlanId;
  bool _loadingHistory = false;
  List<Map<String, dynamic>> _transactions = [];

  static const Map<String, String> _cycleUnits = {
    'monthly': '/mo',
    'quarterly': '/3 mos',
    'annual': '/yr',
  };

  @override
  void initState() {
    super.initState();
    _loadAccountBilling();
  }

  Future<void> _loadAccountBilling() async {
    final auth = context.read<AuthProvider>();
    if (!await _apiService.hasNodeSession()) return;
    if (!mounted) return;
    auth.refreshSubscription();
    setState(() => _loadingHistory = true);
    try {
      final list = await _apiService.getPaymentHistory();
      if (mounted) {
        setState(() {
          _transactions = list;
          _loadingHistory = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingHistory = false);
    }
  }

  String _formatInr(int amount) {
    final str = amount.toString();
    if (str.length <= 3) return '₹$str';
    final head = str.substring(0, str.length - 3);
    final tail = str.substring(str.length - 3);
    return '₹$head,$tail';
  }

  bool _isGuest(AuthProvider auth) =>
      auth.currentUser == null || auth.currentUser!.id == 'guest_user';

  Future<void> _exitGuestToAuth(String route) async {
    final auth = context.read<AuthProvider>();
    ProfileProvider? profileProvider;
    try {
      profileProvider = context.read<ProfileProvider>();
    } catch (_) {}
    final router = GoRouter.of(context);
    await auth.logout();
    if (profileProvider != null) {
      await profileProvider.resetOnLogout();
    }
    router.go(route);
  }

  Future<void> _promptGuestSignIn(_PlanSpec plan) async {
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.85),
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceDark,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: kUpgradeAmber.withValues(alpha: 0.45)),
        ),
        title: Row(
          children: [
            const Icon(
              Icons.lock_person_rounded,
              color: kUpgradeAmber,
              size: 24,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text('Sign in to subscribe', style: AppTypography.titleLarge),
            ),
          ],
        ),
        content: Text(
          "You're browsing as a Guest. Sign in or create a free Aura Stream account to purchase ${plan.name} so your subscription, billing receipts, and devices stay synced.",
          style: AppTypography.bodySmall.copyWith(
            color: AppColors.textSecondary,
            height: 1.45,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Maybe Later'),
          ),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.noirWhite,
              side: const BorderSide(color: AppColors.glassBorderBright),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _exitGuestToAuth(RouteNames.signup);
            },
            child: const Text('Create Account'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: kUpgradeAmber,
              foregroundColor: Colors.black,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _exitGuestToAuth(RouteNames.login);
            },
            child: const Text(
              'Sign In',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleSelectPlan(_PlanSpec plan) async {
    final auth = context.read<AuthProvider>();
    if (_isGuest(auth)) {
      if (!plan.isPaid) return;
      await _promptGuestSignIn(plan);
      return;
    }

    final check = SubscriptionAccess.validateTransition(
      isVip: auth.isVip,
      currentPlan: auth.subscriptionPlan,
      currentCycle: auth.billingCycle,
      expiresAt: auth.subscriptionExpiresAt,
      targetPlan: plan.id,
      targetCycle: _selectedCycle,
    );
    if (!check.allowed) {
      _showSnack(
        check.helperMessage ??
            'Your current ${SubscriptionAccess.planDisplayName(auth.subscriptionPlan)} plan is still active. Changes are available after expiry.',
        isError: !check.isCurrent,
      );
      return;
    }

    if (!plan.isPaid) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surfaceDark,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppColors.glassBorderBright),
          ),
          title: const Text('Switch to Mobile Free?'),
          content: const Text(
            'Top Rated and New Movies will be locked until you resubscribe. Continue?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep Plan'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.noirWhite,
                foregroundColor: AppColors.background,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Switch to Free'),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
      setState(() => _busyPlanId = plan.id);
      final ok = await auth.cancelToFreePlan();
      if (!mounted) return;
      setState(() => _busyPlanId = null);
      if (ok) {
        _showSnack('Switched back to Mobile Free.');
      } else {
        _showSnack(
          auth.errorMessage ?? 'Could not switch plan.',
          isError: true,
        );
      }
      return;
    }

    // Paid plan -> Razorpay server-side order creation -> Checkout -> HMAC verification
    setState(() => _busyPlanId = plan.id);
    try {
      final order = await _apiService.createRazorpayOrder(
        plan: plan.id,
        billingCycle: _selectedCycle,
      );

      final orderId = (order['orderId'] ?? '').toString();
      final keyId = (order['keyId'] ?? '').toString();
      final amountPaise = (order['amount'] as num?)?.toInt() ?? 0;
      final currency = (order['currency'] ?? 'INR').toString();
      final prefill = order['prefill'] is Map
          ? Map<String, dynamic>.from(order['prefill'] as Map)
          : <String, dynamic>{};

      if (orderId.isEmpty || keyId.isEmpty || amountPaise <= 0) {
        throw Exception('Invalid payment order returned by server.');
      }

      final checkoutResult = await openRazorpayCheckout(
        keyId: keyId,
        orderId: orderId,
        amountPaise: amountPaise,
        currency: currency,
        title: 'Aura Stream',
        description:
            '${plan.name} • ${_selectedCycle[0].toUpperCase()}${_selectedCycle.substring(1)} Plan',
        prefillName: prefill['name']?.toString(),
        prefillEmail: prefill['email']?.toString(),
      );

      if (!mounted) return;

      if (checkoutResult.cancelled) {
        setState(() => _busyPlanId = null);
        _showSnack('Checkout cancelled.');
        return;
      }

      if (!checkoutResult.success ||
          checkoutResult.paymentId == null ||
          checkoutResult.signature == null) {
        setState(() => _busyPlanId = null);
        _showSnack(
          checkoutResult.errorMessage ?? 'Payment could not be completed.',
          isError: true,
        );
        return;
      }

      final verified = await _apiService.verifyRazorpayPayment(
        orderId: checkoutResult.orderId ?? orderId,
        paymentId: checkoutResult.paymentId!,
        signature: checkoutResult.signature!,
      );

      if (!mounted) return;
      final sub = verified['subscription'];
      if (sub is Map) {
        auth.applyVerifiedSubscription(Map<String, dynamic>.from(sub));
      } else {
        await auth.refreshSubscription();
      }
      setState(() => _busyPlanId = null);
      _showSnack('${plan.name} plan activated! Enjoy streaming.');
      _loadAccountBilling();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busyPlanId = null);
      _showSnack(
        e.toString().replaceFirst('Exception: ', ''),
        isError: true,
      );
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : AppColors.success,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final width = MediaQuery.sizeOf(context).width;
    final hPad = ResponsiveLayout.horizontalPadding(width);
    final isWide = width >= 960;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else {
              context.go(RouteNames.home);
            }
          },
        ),
        title: Text(
          'AURA',
          style: AppTypography.brandLogo(fontSize: 18, letterSpacing: 4),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 64),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (widget.reasonTitle != null &&
                    widget.reasonTitle!.trim().isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: kUpgradeAmber.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: kUpgradeAmber.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      'Subscribe to unlock "${widget.reasonTitle}" & all Top Rated / New Releases',
                      textAlign: TextAlign.center,
                      style: AppTypography.bodySmall.copyWith(
                        color: const Color(0xFFFDE68A),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                ],

                if (_isGuest(auth)) ...[
                  _buildGuestNoticeBanner(),
                  const SizedBox(height: 18),
                ] else if (auth.isVip) ...[
                  _buildActivePlanBanner(auth),
                  const SizedBox(height: 18),
                ],

                // Segmented Billing Toggle (`Monthly | Quarterly (Save 30%) | Annual (Best Value)`)
                _BillingCycleToggle(
                  selectedCycle: _selectedCycle,
                  onChanged: (cycle) => setState(() => _selectedCycle = cycle),
                ),
                const SizedBox(height: 36),

                // 3-Column Pricing Cards (side-by-side on desktop, stacked on mobile/tablet)
                if (isWide)
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (int i = 0; i < _kDefaultPlans.length; i++) ...[
                          if (i > 0) const SizedBox(width: 24),
                          Expanded(
                            child: _buildPlanCard(
                              _kDefaultPlans[i],
                              auth,
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                else
                  Column(
                    children: [
                      for (int i = 0; i < _kDefaultPlans.length; i++) ...[
                        if (i > 0) const SizedBox(height: 22),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 460),
                          child: _buildPlanCard(_kDefaultPlans[i], auth),
                        ),
                      ],
                    ],
                  ),

                const SizedBox(height: 22),
                Text(
                  'Payments processed securely via Razorpay • Server-side HMAC verification • Upgrades carry remaining days forward',
                  textAlign: TextAlign.center,
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),

                const SizedBox(height: 44),
                _buildBillingHistory(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGuestNoticeBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kUpgradeAmber.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kUpgradeAmber.withValues(alpha: 0.45)),
      ),
      child: Wrap(
        spacing: 14,
        runSpacing: 12,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.lock_person_rounded,
                color: kUpgradeAmber,
                size: 22,
              ),
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "You're browsing as a Guest",
                      style: AppTypography.titleMedium.copyWith(
                        color: const Color(0xFFFDE68A),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Sign in or create a free account before subscribing so your plan, billing history, and devices stay synced.',
                      style: AppTypography.bodySmall.copyWith(
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.noirWhite,
                  side: const BorderSide(color: AppColors.glassBorderBright),
                ),
                onPressed: () => _exitGuestToAuth(RouteNames.signup),
                child: const Text('Create Account'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: kUpgradeAmber,
                  foregroundColor: Colors.black,
                ),
                onPressed: () => _exitGuestToAuth(RouteNames.login),
                child: const Text(
                  'Sign In',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActivePlanBanner(AuthProvider auth) {
    final name = SubscriptionAccess.planDisplayName(auth.subscriptionPlan);
    final cycle = auth.billingCycle.isNotEmpty
        ? '${auth.billingCycle[0].toUpperCase()}${auth.billingCycle.substring(1)}'
        : 'Active';
    final expDate = SubscriptionAccess.formatExpiryDate(auth.subscriptionExpiresAt);
    final daysLeft = auth.subscriptionExpiresAt != null
        ? auth.subscriptionExpiresAt!
            .difference(DateTime.now())
            .inDays
            .clamp(0, 9999)
        : null;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xFF14181F),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kAdAccentGreen.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.verified_rounded, color: kAdAccentGreen, size: 18),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              expDate.isNotEmpty
                  ? 'Active Plan: $name ($cycle) • Valid until $expDate${daysLeft != null ? ' ($daysLeft days left)' : ''} • Downgrades locked until expiry'
                  : 'Active Plan: $name ($cycle) • Downgrades locked until expiry',
              textAlign: TextAlign.center,
              style: AppTypography.bodySmall.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlanCard(_PlanSpec plan, AuthProvider auth) {
    final check = SubscriptionAccess.validateTransition(
      isVip: auth.isVip,
      currentPlan: auth.subscriptionPlan,
      currentCycle: auth.billingCycle,
      expiresAt: auth.subscriptionExpiresAt,
      targetPlan: plan.id,
      targetCycle: _selectedCycle,
    );
    final price = plan.prices[_selectedCycle] ?? 0;
    final unit = _cycleUnits[_selectedCycle] ?? '/3 mos';
    final isBusy = _busyPlanId == plan.id;

    final cardContent = Container(
      padding: const EdgeInsets.fromLTRB(26, 30, 26, 26),
      decoration: BoxDecoration(
        color: const Color(0xFF0E0E13),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: plan.isMostPopular
              ? kUpgradeAmber.withValues(alpha: 0.72)
              : Colors.white.withValues(alpha: 0.12),
          width: plan.isMostPopular ? 1.4 : 1.0,
        ),
        boxShadow: plan.isMostPopular
            ? [
                BoxShadow(
                  color: kUpgradeAmber.withValues(alpha: 0.16),
                  blurRadius: 34,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            plan.name,
            style: AppTypography.h2.copyWith(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            plan.tagline,
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.textSecondary,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 22),

          // Price row
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                _formatInr(price),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 40,
                  fontWeight: FontWeight.w800,
                  height: 1.0,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                unit,
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.textMuted,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Spec summary box
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF15151C),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.08),
              ),
            ),
            child: Column(
              children: [
                _SpecRow(label: 'Max Quality', value: plan.maxQuality),
                const SizedBox(height: 8),
                _SpecRow(label: 'Screens', value: '${plan.maxScreens}'),
                const SizedBox(height: 8),
                _SpecRow(
                  label: 'Ad Experience',
                  value: plan.adExperience,
                  valueColor: kAdAccentGreen,
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),

          // Features checklist
          ...plan.features.map(
            (feat) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: kUpgradeAmber,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      feat,
                      style: AppTypography.bodySmall.copyWith(
                        color: Colors.white.withValues(alpha: 0.9),
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Spacer(),
          const SizedBox(height: 18),

          // Validation note if downgraded / shorter cycle is locked
          if (check.helperMessage != null) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                check.helperMessage!,
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.textMuted,
                  fontSize: 11.5,
                  height: 1.35,
                ),
              ),
            ),
          ],

          // CTA button
          _buildCardCta(plan, price, check: check, isBusy: isBusy),
        ],
      ),
    );

    if (!plan.isMostPopular) return cardContent;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        cardContent,
        Positioned(
          top: -13,
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
              decoration: BoxDecoration(
                gradient: kUpgradeGradient,
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.auto_awesome_rounded,
                      size: 13, color: Colors.black),
                  SizedBox(width: 5),
                  Text(
                    'MOST POPULAR',
                    style: TextStyle(
                      color: Colors.black,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCardCta(
    _PlanSpec plan,
    int price, {
    required PlanTransitionCheck check,
    required bool isBusy,
  }) {
    final isGuest = _isGuest(context.read<AuthProvider>());
    final isGuestFree = isGuest && !plan.isPaid;
    final label = isGuest
        ? (plan.isPaid ? 'Sign In to Subscribe' : 'Free as Guest')
        : !check.allowed
            ? check.buttonLabel
            : !plan.isPaid
                ? 'Activate Mobile Free (₹0)'
                : check.isUpgrade
                    ? 'Upgrade for ${_formatInr(price)} via Razorpay'
                    : 'Pay ${_formatInr(price)} via Razorpay';

    if (plan.isMostPopular && (isGuest || check.allowed)) {
      return InkWell(
        onTap: isBusy ? null : () => _handleSelectPlan(plan),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 48,
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: kUpgradeGradient,
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: isBusy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.black,
                  ),
                )
              : Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
        ),
      );
    }

    final isDisabled = isBusy || isGuestFree || (!isGuest && !check.allowed);

    return SizedBox(
      height: 48,
      width: double.infinity,
      child: OutlinedButton(
        onPressed: isDisabled ? null : () => _handleSelectPlan(plan),
        style: OutlinedButton.styleFrom(
          backgroundColor: isDisabled
              ? Colors.white.withValues(alpha: 0.06)
              : const Color(0xFF1A1A22),
          foregroundColor: Colors.white,
          disabledForegroundColor: AppColors.textMuted,
          side: BorderSide(
            color: Colors.white.withValues(alpha: check.isCurrent ? 0.25 : 0.14),
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: isBusy
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: Colors.white,
                ),
              )
            : Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
      ),
    );
  }

  Widget _buildBillingHistory() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppColors.surfaceDark,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Billing & Payment History', style: AppTypography.h3),
          const SizedBox(height: 14),
          if (_isGuest(context.read<AuthProvider>()))
            Wrap(
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Sign in to view your billing & payment history.',
                  style: AppTypography.bodySmall
                      .copyWith(color: AppColors.textMuted),
                ),
                TextButton(
                  onPressed: () => _exitGuestToAuth(RouteNames.login),
                  child: const Text(
                    'Sign In',
                    style: TextStyle(color: kUpgradeAmber),
                  ),
                ),
              ],
            )
          else if (_loadingHistory)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: CircularProgressIndicator(color: AppColors.noirWhite),
              ),
            )
          else if (_transactions.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No payment or refund records yet.',
                style: AppTypography.bodySmall
                    .copyWith(color: AppColors.textMuted),
              ),
            )
          else
            ..._transactions.map((tx) {
              final status = (tx['status'] ?? 'pending').toString().toLowerCase();
              final planName = SubscriptionAccess.planDisplayName(
                  (tx['plan'] ?? '').toString());
              final amount = (tx['amountInr'] as num?)?.toInt() ?? 0;
              final paymentId = (tx['paymentId'] ?? tx['orderId'] ?? '—').toString();
              final refundId = (tx['refundId'] ?? '').toString();
              final refundAmount = (tx['refundAmountInr'] as num?)?.toInt() ?? amount;
              final refundReason = (tx['refundReason'] ?? '').toString();
              final refundedAt =
                  (tx['refundedAt'] ?? '').toString().split('T').first;
              final created = (tx['createdAt'] ?? '').toString().split('T').first;
              final statusColor = switch (status) {
                'succeeded' => kAdAccentGreen,
                'refunded' => const Color(0xFF60A5FA),
                'failed' => AppColors.error,
                _ => kUpgradeAmber,
              };

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.cardSurface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: status == 'refunded'
                        ? const Color(0xFF60A5FA).withValues(alpha: 0.4)
                        : AppColors.glassBorder,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$planName (${(tx['billingCycle'] ?? '').toString()})',
                            style: AppTypography.titleMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Ref: $paymentId • $created',
                            style: AppTypography.bodySmall
                                .copyWith(color: AppColors.textMuted),
                          ),
                          if (status == 'refunded') ...[
                            const SizedBox(height: 4),
                            Text(
                              'Refunded ${_formatInr(refundAmount)}${refundedAt.isNotEmpty ? ' on $refundedAt' : ''}${refundId.isNotEmpty ? ' • $refundId' : ''}',
                              style: AppTypography.bodySmall.copyWith(
                                color: const Color(0xFF93C5FD),
                                fontSize: 11.5,
                              ),
                            ),
                            if (refundReason.isNotEmpty)
                              Text(
                                'Reason: $refundReason',
                                style: AppTypography.bodySmall.copyWith(
                                  color: AppColors.textMuted,
                                  fontSize: 11,
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _formatInr(amount),
                          style: AppTypography.titleMedium.copyWith(
                            decoration: status == 'refunded'
                                ? TextDecoration.lineThrough
                                : null,
                            color: status == 'refunded'
                                ? AppColors.textMuted
                                : Colors.white,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            status.toUpperCase(),
                            style: AppTypography.badge.copyWith(
                              color: statusColor,
                              fontSize: 9.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _BillingCycleToggle extends StatelessWidget {
  final String selectedCycle;
  final ValueChanged<String> onChanged;

  const _BillingCycleToggle({
    required this.selectedCycle,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    const options = [
      ('monthly', 'Monthly'),
      ('quarterly', 'Quarterly (Save 30%)'),
      ('annual', 'Annual (Best Value)'),
    ];

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFF14141A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 4,
        runSpacing: 4,
        children: options.map((opt) {
          final isSelected = selectedCycle == opt.$1;
          return GestureDetector(
            onTap: () => onChanged(opt.$1),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              decoration: BoxDecoration(
                gradient: isSelected ? kUpgradeGradient : null,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                opt.$2,
                style: TextStyle(
                  color: isSelected ? Colors.white : AppColors.textSecondary,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _SpecRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _SpecRow({
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: AppTypography.bodySmall.copyWith(
            color: AppColors.textMuted,
            fontSize: 12.5,
          ),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: AppTypography.bodySmall.copyWith(
              color: valueColor ?? Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 12.5,
            ),
          ),
        ),
      ],
    );
  }
}
