import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/subscription_access.dart';
import '../../providers/auth_provider.dart';
import '../../screens/subscription/subscription_plans_screen.dart';
import '../../services/auth_api_service.dart';
import '../../services/razorpay_checkout.dart';

/// Quick Razorpay Subscription Modal shown when a free user clicks a gated
/// Top Rated / New Release / VIP title or taps Upgrade.
class VipUpgradeDialog extends StatefulWidget {
  final String? titleContext;
  final String? reasonLabel;

  const VipUpgradeDialog({
    super.key,
    this.titleContext,
    this.reasonLabel,
  });

  static Future<bool> show(
    BuildContext context, {
    String? titleContext,
    String? reasonLabel,
  }) async {
    final res = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.85),
      builder: (_) => VipUpgradeDialog(
        titleContext: titleContext,
        reasonLabel: reasonLabel,
      ),
    );
    return res == true;
  }

  @override
  State<VipUpgradeDialog> createState() => _VipUpgradeDialogState();
}

class _VipUpgradeDialogState extends State<VipUpgradeDialog> {
  final AuthApiService _apiService = AuthApiService();
  String _selectedPlan = 'premium_4k';
  bool _isSubmitting = false;

  Future<void> _payViaRazorpay() async {
    final auth = context.read<AuthProvider>();
    if (auth.currentUser?.id == 'guest_user' || auth.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please sign in with an account to subscribe.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final order = await _apiService.createRazorpayOrder(
        plan: _selectedPlan,
        billingCycle: 'quarterly',
      );
      final orderId = (order['orderId'] ?? '').toString();
      final keyId = (order['keyId'] ?? '').toString();
      final amountPaise = (order['amount'] as num?)?.toInt() ?? 0;
      final currency = (order['currency'] ?? 'INR').toString();
      final prefill = order['prefill'] is Map
          ? Map<String, dynamic>.from(order['prefill'] as Map)
          : <String, dynamic>{};

      final result = await openRazorpayCheckout(
        keyId: keyId,
        orderId: orderId,
        amountPaise: amountPaise,
        currency: currency,
        title: 'Aura Stream',
        description: _selectedPlan == 'premium_4k'
            ? 'Premium 4K • Quarterly Plan'
            : 'Super • Quarterly Plan',
        prefillName: prefill['name']?.toString(),
        prefillEmail: prefill['email']?.toString(),
      );

      if (!mounted) return;
      if (result.cancelled) {
        setState(() => _isSubmitting = false);
        return;
      }
      if (!result.success ||
          result.paymentId == null ||
          result.signature == null) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.errorMessage ?? 'Payment failed.'),
            backgroundColor: AppColors.error,
          ),
        );
        return;
      }

      final verified = await _apiService.verifyRazorpayPayment(
        orderId: result.orderId ?? orderId,
        paymentId: result.paymentId!,
        signature: result.signature!,
      );

      if (!mounted) return;
      final sub = verified['subscription'];
      if (sub is Map) {
        auth.applyVerifiedSubscription(Map<String, dynamic>.from(sub));
      } else {
        await auth.refreshSubscription();
      }
      setState(() => _isSubmitting = false);
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _selectedPlan == 'premium_4k'
                ? 'Premium 4K unlocked! Enjoy ad-free streaming.'
                : 'Super plan unlocked! Enjoy Top Rated & New Movies.',
          ),
          backgroundColor: AppColors.success,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final superCheck = SubscriptionAccess.validateTransition(
      isVip: auth.isVip,
      currentPlan: auth.subscriptionPlan,
      currentCycle: auth.billingCycle,
      expiresAt: auth.subscriptionExpiresAt,
      targetPlan: 'super',
      targetCycle: 'quarterly',
    );
    final premiumCheck = SubscriptionAccess.validateTransition(
      isVip: auth.isVip,
      currentPlan: auth.subscriptionPlan,
      currentCycle: auth.billingCycle,
      expiresAt: auth.subscriptionExpiresAt,
      targetPlan: 'premium_4k',
      targetCycle: 'quarterly',
    );
    final activeCheck =
        _selectedPlan == 'premium_4k' ? premiumCheck : superCheck;
    final amountLabel = _selectedPlan == 'premium_4k' ? '₹499' : '₹299';

    return Dialog(
      backgroundColor: AppColors.surfaceDark,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: kUpgradeAmber.withValues(alpha: 0.45)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.workspace_premium_rounded,
                    color: kUpgradeAmber,
                    size: 26,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Upgrade Aura Stream', style: AppTypography.h2),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context, false),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                widget.titleContext != null
                    ? '"${widget.titleContext}"${widget.reasonLabel != null ? ' (${widget.reasonLabel})' : ''} requires Super or Premium 4K.'
                    : 'Unlock Top Rated films, New Releases, Live TV, and 4K Dolby Vision via Razorpay.',
                style: AppTypography.bodySmall
                    .copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 20),

              _PlanOption(
                title: 'Super',
                subtitle: superCheck.allowed
                    ? '1080p Full HD • 2 screens • Top Rated & New Movies'
                    : superCheck.helperMessage ?? superCheck.buttonLabel,
                price: '₹299 / 3 mos',
                selected: _selectedPlan == 'super',
                enabled: superCheck.allowed,
                onTap: () => setState(() => _selectedPlan = 'super'),
              ),
              const SizedBox(height: 12),
              _PlanOption(
                title: 'Premium 4K (Most Popular)',
                subtitle: premiumCheck.allowed
                    ? '4K Dolby Vision • 4 screens • Ad-Free Movies & Shows'
                    : premiumCheck.helperMessage ?? premiumCheck.buttonLabel,
                price: '₹499 / 3 mos',
                selected: _selectedPlan == 'premium_4k',
                enabled: premiumCheck.allowed,
                onTap: () => setState(() => _selectedPlan = 'premium_4k'),
              ),
              const SizedBox(height: 22),

              InkWell(
                onTap: (_isSubmitting || !activeCheck.allowed)
                    ? null
                    : _payViaRazorpay,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  height: 48,
                  decoration: BoxDecoration(
                    gradient: activeCheck.allowed ? kUpgradeGradient : null,
                    color: activeCheck.allowed
                        ? null
                        : Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  alignment: Alignment.center,
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          !activeCheck.allowed
                              ? activeCheck.buttonLabel
                              : activeCheck.isUpgrade
                                  ? 'Upgrade for $amountLabel via Razorpay'
                                  : 'Pay $amountLabel via Razorpay',
                          style: TextStyle(
                            color: activeCheck.allowed
                                ? Colors.white
                                : AppColors.textMuted,
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () {
                  final title = widget.titleContext;
                  Navigator.pop(context, false);
                  context.push(RouteNames.subscribe, extra: title);
                },
                child: const Text(
                  'Compare All Plans (Monthly / Quarterly / Annual)',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlanOption extends StatelessWidget {
  final String title;
  final String subtitle;
  final String price;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  const _PlanOption({
    required this.title,
    required this.subtitle,
    required this.price,
    required this.selected,
    this.enabled = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: Opacity(
        opacity: enabled ? 1.0 : 0.6,
        child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? AppColors.cardSurface : AppColors.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? kUpgradeAmber : AppColors.glassBorder,
            width: selected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: selected ? kUpgradeAmber : AppColors.textMuted,
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppTypography.titleMedium),
                  Text(
                    subtitle,
                    style: AppTypography.bodySmall
                        .copyWith(color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
            Text(
              price,
              style: AppTypography.titleMedium
                  .copyWith(color: selected ? kUpgradeAmber : AppColors.noirWhite),
            ),
          ],
        ),
      ),
      ),
    );
  }
}
