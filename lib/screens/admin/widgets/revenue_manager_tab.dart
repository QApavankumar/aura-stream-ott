import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/subscription_access.dart';
import '../../../services/supabase_admin_service.dart';

/// Admin Portal Revenue, All Payments & Razorpay Refund Manager.
class RevenueManagerTab extends StatefulWidget {
  const RevenueManagerTab({super.key});

  @override
  State<RevenueManagerTab> createState() => _RevenueManagerTabState();
}

class _RevenueManagerTabState extends State<RevenueManagerTab> {
  final SupabaseAdminService _admin = SupabaseAdminService();
  final TextEditingController _searchCtrl = TextEditingController();

  bool _isLoading = true;
  bool _isRefundingId = false;
  String? _error;
  String _statusFilter = 'all';
  Map<String, dynamic> _summary = {};
  List<Map<String, dynamic>> _transactions = [];

  static const List<({String id, String label})> _filters = [
    (id: 'all', label: 'All'),
    (id: 'succeeded', label: 'Succeeded'),
    (id: 'pending', label: 'Pending'),
    (id: 'refunded', label: 'Refunded'),
    (id: 'failed', label: 'Failed'),
  ];

  @override
  void initState() {
    super.initState();
    _loadRevenue();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _formatInr(num amount) {
    final val = amount.round();
    final str = val.toString();
    if (str.length <= 3) return '₹$str';
    final head = str.substring(0, str.length - 3);
    final tail = str.substring(str.length - 3);
    return '₹$head,$tail';
  }

  Future<void> _loadRevenue() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final data = await _admin.fetchAdminRevenueTransactions(
        status: _statusFilter,
        search: _searchCtrl.text.trim(),
      );
      if (!mounted) return;
      final sumRaw = data['summary'];
      final listRaw = (data['transactions'] as List?) ?? [];
      setState(() {
        _summary = sumRaw is Map ? Map<String, dynamic>.from(sumRaw) : {};
        _transactions = listRaw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  Future<void> _copyText(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied $label: $value'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _showRefundDialog(Map<String, dynamic> tx) async {
    final txId = (tx['id'] ?? '').toString();
    final customer = (tx['customerEmail'] ?? tx['customerName'] ?? 'Viewer').toString();
    final planName = SubscriptionAccess.planDisplayName((tx['plan'] ?? '').toString());
    final amount = (tx['amountInr'] as num?) ?? 0;
    final paymentId = (tx['paymentId'] ?? '').toString();

    final reasonCtrl = TextEditingController();
    bool revokeSubscription = true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surfaceDark,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppColors.glassBorderBright),
          ),
          title: Row(
            children: [
              const Icon(Icons.replay_circle_filled_rounded,
                  color: Color(0xFFF59E0B), size: 24),
              const SizedBox(width: 10),
              Text('Issue Razorpay Refund', style: AppTypography.titleLarge),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'This will issue a full refund of ${_formatInr(amount)} through Razorpay for:',
                  style: AppTypography.bodySmall
                      .copyWith(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.cardSurface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.glassBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(customer, style: AppTypography.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        'Plan: $planName • Amount: ${_formatInr(amount)}',
                        style: AppTypography.bodySmall
                            .copyWith(color: AppColors.textSecondary),
                      ),
                      Text(
                        'Payment ID: $paymentId',
                        style: AppTypography.bodySmall
                            .copyWith(color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: reasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Refund Reason (optional)',
                    hintText: 'e.g., Duplicate payment, customer request',
                  ),
                ),
                const SizedBox(height: 10),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: revokeSubscription,
                  activeColor: AppColors.noirWhite,
                  checkColor: AppColors.background,
                  title: const Text(
                    'Revoke active subscription immediately',
                    style: TextStyle(fontSize: 13),
                  ),
                  subtitle: Text(
                    'Downgrades this user back to Mobile Free.',
                    style: AppTypography.bodySmall
                        .copyWith(color: AppColors.textMuted),
                  ),
                  onChanged: (v) =>
                      setDialogState(() => revokeSubscription = v ?? true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.error,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Refund ${_formatInr(amount)}'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) {
      reasonCtrl.dispose();
      return;
    }

    setState(() => _isRefundingId = true);
    try {
      final res = await _admin.issueAdminRefund(
        transactionId: txId,
        reason: reasonCtrl.text.trim(),
        revokeSubscription: revokeSubscription,
      );
      reasonCtrl.dispose();
      if (!mounted) return;
      setState(() => _isRefundingId = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res['message']?.toString() ?? 'Refund processed successfully.',
          ),
          backgroundColor: AppColors.success,
        ),
      );
      await _loadRevenue();
    } catch (e) {
      reasonCtrl.dispose();
      if (!mounted) return;
      setState(() => _isRefundingId = false);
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
    final netRevenue = (_summary['netRevenueInr'] as num?) ?? 0;
    final grossRevenue = (_summary['grossRevenueInr'] as num?) ?? 0;
    final refundedAmount = (_summary['refundedAmountInr'] as num?) ?? 0;
    final succeededCount = (_summary['succeededCount'] as num?)?.toInt() ?? 0;
    final refundedCount = (_summary['refundedCount'] as num?)?.toInt() ?? 0;
    final failedCount = (_summary['failedCount'] as num?)?.toInt() ?? 0;
    final activeSubs =
        (_summary['activePaidSubscriptions'] as num?)?.toInt() ?? 0;

    return RefreshIndicator(
      color: AppColors.noirWhite,
      backgroundColor: AppColors.cardSurface,
      onRefresh: _loadRevenue,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Revenue & Refunds', style: AppTypography.h2),
                      const SizedBox(height: 4),
                      Text(
                        'All Razorpay transactions, net revenue metrics, and one-click full refunds',
                        style: AppTypography.bodyMedium
                            .copyWith(color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                if (_isRefundingId)
                  const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.noirWhite,
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: 'Refresh Payments',
                  onPressed: _loadRevenue,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            const SizedBox(height: 22),

            // 4 KPI Summary Cards
            Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [
                _RevenueKpiCard(
                  label: 'NET REVENUE',
                  value: _formatInr(netRevenue),
                  subtitle: '$activeSubs active paid plan(s)',
                  accent: const Color(0xFF34D399),
                  icon: Icons.account_balance_wallet_rounded,
                ),
                _RevenueKpiCard(
                  label: 'GROSS COLLECTED',
                  value: _formatInr(grossRevenue),
                  subtitle: '$succeededCount succeeded payment(s)',
                  accent: AppColors.noirWhite,
                  icon: Icons.currency_rupee_rounded,
                ),
                _RevenueKpiCard(
                  label: 'TOTAL REFUNDED',
                  value: _formatInr(refundedAmount),
                  subtitle: '$refundedCount refunded transaction(s)',
                  accent: const Color(0xFFF59E0B),
                  icon: Icons.replay_rounded,
                ),
                _RevenueKpiCard(
                  label: 'FAILED / PENDING',
                  value: '$failedCount / ${(_summary['pendingCount'] as num?)?.toInt() ?? 0}',
                  subtitle: 'Total records: ${(_summary['totalPayments'] as num?)?.toInt() ?? 0}',
                  accent: AppColors.error,
                  icon: Icons.receipt_long_rounded,
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Search & Filter Bar
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 320,
                  child: TextField(
                    controller: _searchCtrl,
                    onSubmitted: (_) => _loadRevenue(),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      hintText: 'Search email, order ID, payment ID...',
                      suffixIcon: _searchCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () {
                                _searchCtrl.clear();
                                _loadRevenue();
                              },
                            )
                          : null,
                    ),
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _filters.map((f) {
                    final selected = _statusFilter == f.id;
                    return ChoiceChip(
                      label: Text(f.label),
                      selected: selected,
                      selectedColor: AppColors.noirWhite,
                      labelStyle: TextStyle(
                        color: selected
                            ? AppColors.background
                            : AppColors.textSecondary,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                      backgroundColor: AppColors.surfaceDark,
                      onSelected: (_) {
                        setState(() => _statusFilter = f.id);
                        _loadRevenue();
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
            const SizedBox(height: 20),

            if (_isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 64),
                child: Center(
                  child: CircularProgressIndicator(color: AppColors.noirWhite),
                ),
              )
            else if (_error != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.cardSurface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.error.withValues(alpha: 0.4)),
                ),
                child: Column(
                  children: [
                    Text(_error!, style: AppTypography.bodyMedium),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _loadRevenue,
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              )
            else if (_transactions.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(40),
                decoration: BoxDecoration(
                  color: AppColors.surfaceDark,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.glassBorder),
                ),
                child: Column(
                  children: [
                    const Icon(Icons.payments_outlined,
                        color: AppColors.textMuted, size: 42),
                    const SizedBox(height: 12),
                    Text('No payments found', style: AppTypography.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      'Completed and attempted Razorpay transactions will appear here.',
                      style: AppTypography.bodySmall
                          .copyWith(color: AppColors.textMuted),
                    ),
                  ],
                ),
              )
            else
              ..._transactions.map((tx) => _buildTransactionCard(tx)),
          ],
        ),
      ),
    );
  }

  Widget _buildTransactionCard(Map<String, dynamic> tx) {
    final status = (tx['status'] ?? 'pending').toString().toLowerCase();
    final amount = (tx['amountInr'] as num?) ?? 0;
    final planName =
        SubscriptionAccess.planDisplayName((tx['plan'] ?? '').toString());
    final cycle = (tx['billingCycle'] ?? '').toString();
    final customerEmail = (tx['customerEmail'] ?? 'Viewer').toString();
    final customerName = (tx['customerName'] ?? '').toString();
    final orderId = (tx['orderId'] ?? '—').toString();
    final paymentId = (tx['paymentId'] ?? '').toString();
    final refundId = (tx['refundId'] ?? '').toString();
    final refundReason = (tx['refundReason'] ?? '').toString();
    final created = (tx['createdAt'] ?? '').toString().split('T').first;

    final statusColor = switch (status) {
      'succeeded' => const Color(0xFF34D399),
      'refunded' => const Color(0xFF60A5FA),
      'failed' => AppColors.error,
      _ => const Color(0xFFF59E0B),
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceDark,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: status == 'refunded'
              ? const Color(0xFF60A5FA).withValues(alpha: 0.35)
              : AppColors.glassBorder,
        ),
      ),
      child: Wrap(
        spacing: 16,
        runSpacing: 12,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 300,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        customerEmail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.titleMedium,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                        border:
                            Border.all(color: statusColor.withValues(alpha: 0.5)),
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
                if (customerName.isNotEmpty && customerName != customerEmail)
                  Text(
                    customerName,
                    style: AppTypography.bodySmall
                        .copyWith(color: AppColors.textMuted),
                  ),
                const SizedBox(height: 6),
                Text(
                  '$planName${cycle.isNotEmpty ? ' • $cycle' : ''} • $created',
                  style: AppTypography.bodySmall
                      .copyWith(color: AppColors.textSecondary),
                ),
              ],
            ),
          ),

          SizedBox(
            width: 260,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _IdRow(
                  label: 'Order',
                  value: orderId,
                  onCopy: () => _copyText('Order ID', orderId),
                ),
                if (paymentId.isNotEmpty)
                  _IdRow(
                    label: 'Payment',
                    value: paymentId,
                    onCopy: () => _copyText('Payment ID', paymentId),
                  ),
                if (refundId.isNotEmpty)
                  _IdRow(
                    label: 'Refund',
                    value: refundId,
                    onCopy: () => _copyText('Refund ID', refundId),
                  ),
                if (refundReason.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      'Reason: $refundReason',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodySmall
                          .copyWith(color: AppColors.textMuted, fontSize: 11),
                    ),
                  ),
              ],
            ),
          ),

          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _formatInr(amount),
                style: AppTypography.h3.copyWith(
                  color: status == 'refunded'
                      ? AppColors.textMuted
                      : AppColors.noirWhite,
                  decoration: status == 'refunded'
                      ? TextDecoration.lineThrough
                      : null,
                ),
              ),
              const SizedBox(width: 14),
              if (status == 'succeeded' && paymentId.isNotEmpty)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFF59E0B),
                    side: BorderSide(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.6),
                    ),
                  ),
                  onPressed:
                      _isRefundingId ? null : () => _showRefundDialog(tx),
                  icon: const Icon(Icons.replay_rounded, size: 16),
                  label: const Text('Issue Refund'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RevenueKpiCard extends StatelessWidget {
  final String label;
  final String value;
  final String subtitle;
  final Color accent;
  final IconData icon;

  const _RevenueKpiCard({
    required this.label,
    required this.value,
    required this.subtitle,
    required this.accent,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 240,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surfaceDark,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: AppTypography.badge.copyWith(
                  color: AppColors.textMuted,
                  fontSize: 10,
                  letterSpacing: 1.0,
                ),
              ),
              Icon(icon, color: accent, size: 20),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: AppTypography.h2.copyWith(color: accent, fontSize: 26),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: AppTypography.bodySmall.copyWith(color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }
}

class _IdRow extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onCopy;

  const _IdRow({
    required this.label,
    required this.value,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onCopy,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1.5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$label: ',
              style: AppTypography.bodySmall
                  .copyWith(color: AppColors.textMuted, fontSize: 11.5),
            ),
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.bodySmall
                    .copyWith(color: AppColors.textSecondary, fontSize: 11.5),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.copy_rounded, size: 12, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }
}
