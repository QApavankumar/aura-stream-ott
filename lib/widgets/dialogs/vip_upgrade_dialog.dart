import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/auth_provider.dart';

/// Minimal Cinema Noir VIP Subscription & Entitlement Modal.
/// Shown when a non-VIP user clicks Play on a VIP-exclusive title, or from Profile.
class VipUpgradeDialog extends StatefulWidget {
  final String? titleContext;

  const VipUpgradeDialog({super.key, this.titleContext});

  static Future<bool> show(
    BuildContext context, {
    String? titleContext,
  }) async {
    final res = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.85),
      builder: (_) => VipUpgradeDialog(titleContext: titleContext),
    );
    return res == true;
  }

  @override
  State<VipUpgradeDialog> createState() => _VipUpgradeDialogState();
}

class _VipUpgradeDialogState extends State<VipUpgradeDialog> {
  String _selectedPlan = 'vip_monthly';
  bool _isSubmitting = false;

  Future<void> _activate() async {
    final auth = context.read<AuthProvider>();
    if (auth.currentUser?.id == 'guest_user' || auth.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please sign in with an account to activate VIP access.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    final ok = await auth.upgradeSubscription(_selectedPlan);
    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (ok) {
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Aura VIP membership activated!'),
          backgroundColor: AppColors.success,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(auth.errorMessage ?? 'Could not activate VIP plan.'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.surfaceDark,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.glassBorderBright),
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
                  const Icon(Icons.workspace_premium_rounded,
                      color: AppColors.noirWhite, size: 26),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Aura Stream VIP', style: AppTypography.h2),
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
                    ? '"${widget.titleContext}" is a VIP Exclusive title. Unlock unlimited 4K UHD & Dolby Atmos streams.'
                    : 'Upgrade to unlock VIP Exclusive premieres, 4K Ultra HD, and Dolby Atmos audio.',
                style: AppTypography.bodySmall
                    .copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 20),

              _PlanOption(
                title: 'VIP Monthly',
                subtitle: 'Full 4K HDR access • Renews every 30 days',
                price: '\$9.99 / mo',
                selected: _selectedPlan == 'vip_monthly',
                onTap: () => setState(() => _selectedPlan = 'vip_monthly'),
              ),
              const SizedBox(height: 12),
              _PlanOption(
                title: 'VIP Annual (Best Value)',
                subtitle: 'Full 4K HDR access • 365 days',
                price: '\$89.99 / yr',
                selected: _selectedPlan == 'vip_annual',
                onTap: () => setState(() => _selectedPlan = 'vip_annual'),
              ),
              const SizedBox(height: 22),

              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.noirWhite,
                  foregroundColor: AppColors.background,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                onPressed: _isSubmitting ? null : _activate,
                child: Text(
                  _isSubmitting ? 'Activating...' : 'Unlock VIP Access',
                  style: AppTypography.button
                      .copyWith(color: AppColors.background),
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
  final VoidCallback onTap;

  const _PlanOption({
    required this.title,
    required this.subtitle,
    required this.price,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? AppColors.cardSurface : AppColors.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.noirWhite : AppColors.glassBorder,
            width: selected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: selected ? AppColors.noirWhite : AppColors.textMuted,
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
                  .copyWith(color: AppColors.noirWhite),
            ),
          ],
        ),
      ),
    );
  }
}
