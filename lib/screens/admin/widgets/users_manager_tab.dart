import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../services/supabase_admin_service.dart';

/// Users, Admin Roles & VIP Subscriptions management tab.
class UsersManagerTab extends StatefulWidget {
  const UsersManagerTab({super.key});

  @override
  State<UsersManagerTab> createState() => _UsersManagerTabState();
}

class _UsersManagerTabState extends State<UsersManagerTab> {
  final SupabaseAdminService _admin = SupabaseAdminService();
  final TextEditingController _searchController = TextEditingController();
  bool _isLoading = true;
  String? _error;
  List<Map<String, dynamic>> _users = [];
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadUsers() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final list = await _admin.fetchUsersOverview();
      if (mounted) {
        setState(() {
          _users = list;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _toggleAdminRole(Map<String, dynamic> user) async {
    final userId = user['id'].toString();
    final currentRole = (user['role'] ?? 'user').toString();
    final nextRole = currentRole == 'admin' ? 'user' : 'admin';

    try {
      await _admin.setUserRole(userId, nextRole);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Updated role to "$nextRole"'),
            backgroundColor: AppColors.success,
          ),
        );
      }
      await _loadUsers();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Role update failed: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _showVipDialog(Map<String, dynamic> user) async {
    final userId = user['id'].toString();
    String selectedPlan = (user['subscription_plan'] ?? 'vip_monthly').toString();
    if (selectedPlan == 'free') selectedPlan = 'vip_monthly';
    String selectedStatus = (user['subscription_status'] ?? 'active').toString();
    int daysValid = selectedPlan == 'vip_annual' ? 365 : 30;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surfaceDark,
          title: Text('Manage VIP Subscription', style: AppTypography.titleLarge),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                (user['email'] ?? user['phone'] ?? userId).toString(),
                style: AppTypography.bodySmall
                    .copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: selectedPlan,
                dropdownColor: AppColors.cardSurface,
                decoration: const InputDecoration(labelText: 'Plan'),
                items: const [
                  DropdownMenuItem(value: 'free', child: Text('Free Tier')),
                  DropdownMenuItem(
                      value: 'vip_monthly', child: Text('VIP Monthly (30d)')),
                  DropdownMenuItem(
                      value: 'vip_annual', child: Text('VIP Annual (365d)')),
                ],
                onChanged: (val) {
                  if (val == null) return;
                  setDialogState(() {
                    selectedPlan = val;
                    daysValid = val == 'vip_annual' ? 365 : 30;
                  });
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: selectedStatus == 'inactive' ? 'cancelled' : selectedStatus,
                dropdownColor: AppColors.cardSurface,
                decoration: const InputDecoration(labelText: 'Status'),
                items: const [
                  DropdownMenuItem(value: 'active', child: Text('Active')),
                  DropdownMenuItem(value: 'expired', child: Text('Expired')),
                  DropdownMenuItem(
                      value: 'cancelled', child: Text('Cancelled')),
                ],
                onChanged: (val) {
                  if (val != null) setDialogState(() => selectedStatus = val);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.noirWhite,
                foregroundColor: AppColors.background,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save Subscription'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true) return;
    try {
      await _admin.setUserSubscription(
        userId: userId,
        plan: selectedPlan,
        status: selectedStatus,
        daysValid: daysValid,
      );
      await _loadUsers();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Subscription update failed: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _toggleAccountStatus(Map<String, dynamic> user) async {
    final userId = user['id'].toString();
    final source = (user['source'] ?? 'supabase').toString();
    final currentStatus = (user['account_status'] ?? 'active').toString();
    final nextStatus = currentStatus == 'blocked' ? 'active' : 'blocked';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceDark,
        title: Text(
          nextStatus == 'blocked' ? 'Block Account?' : 'Activate Account?',
          style: AppTypography.titleLarge,
        ),
        content: Text(
          'Set "${user['email'] ?? user['identifier'] ?? userId}" account status to "$nextStatus"?',
          style: AppTypography.bodyMedium,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: nextStatus == 'blocked'
                  ? AppColors.error
                  : AppColors.success,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(nextStatus == 'blocked' ? 'Block' : 'Activate'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await _admin.setUserAccountStatus(
        userId: userId,
        source: source,
        status: nextStatus,
      );
      await _loadUsers();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Status update failed: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _users.where((u) {
      if (_query.isEmpty) return true;
      final q = _query.toLowerCase();
      final email = (u['email'] ?? '').toString().toLowerCase();
      final phone = (u['phone'] ?? '').toString().toLowerCase();
      final role = (u['role'] ?? '').toString().toLowerCase();
      return email.contains(q) || phone.contains(q) || role.contains(q);
    }).toList();

    return Padding(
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
                    Text('Users, Roles & VIP Access', style: AppTypography.h2),
                    const SizedBox(height: 4),
                    Text(
                      '${_users.length} registered accounts in Supabase Auth',
                      style: AppTypography.bodyMedium.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 260,
                child: TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _query = v.trim()),
                  decoration: InputDecoration(
                    hintText: 'Search email, phone, role...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    filled: true,
                    fillColor: AppColors.surfaceDark,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide:
                          const BorderSide(color: AppColors.glassBorder),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: _loadUsers,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 20),

          Expanded(
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(color: AppColors.noirWhite),
                  )
                : _error != null
                    ? Center(
                        child: Text(_error!,
                            style: const TextStyle(color: AppColors.error)),
                      )
                    : ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final u = filtered[index];
                          final isAdmin = u['role'] == 'admin';
                          final isVip =
                              u['subscription_status'] == 'active' &&
                                  u['subscription_plan'] != 'free';
                          final isBlocked = u['account_status'] == 'blocked';
                          final sourceLabel =
                              (u['source'] ?? 'supabase').toString().toUpperCase();

                          return Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceDark,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isBlocked
                                    ? AppColors.error.withValues(alpha: 0.5)
                                    : isAdmin
                                        ? AppColors.noirWhite.withValues(alpha: 0.4)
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
                                  width: 280,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        (u['email'] ?? u['phone'] ?? u['id'])
                                            .toString(),
                                        style: AppTypography.titleMedium,
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '$sourceLabel • Profiles: ${u['profile_count'] ?? 0} • Plays: ${u['watch_count'] ?? 0}',
                                        style: AppTypography.bodySmall.copyWith(
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    _StatusPill(
                                      label: isAdmin ? 'ADMIN' : 'USER',
                                      color: isAdmin
                                          ? AppColors.noirWhite
                                          : AppColors.textMuted,
                                      textColor: isAdmin
                                          ? AppColors.background
                                          : AppColors.textPrimary,
                                    ),
                                    _StatusPill(
                                      label: isVip
                                          ? '${u['subscription_plan']}'.toUpperCase()
                                          : 'FREE',
                                      color: isVip
                                          ? AppColors.success
                                          : AppColors.cardSurface,
                                      textColor: AppColors.noirWhite,
                                    ),
                                    if (isBlocked)
                                      const _StatusPill(
                                        label: 'BLOCKED',
                                        color: AppColors.error,
                                        textColor: AppColors.noirWhite,
                                      ),
                                  ],
                                ),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    OutlinedButton(
                                      onPressed: () => _showVipDialog(u),
                                      child: const Text('VIP Plan'),
                                    ),
                                    OutlinedButton(
                                      onPressed: () => _toggleAdminRole(u),
                                      child: Text(isAdmin
                                          ? 'Revoke Admin'
                                          : 'Make Admin'),
                                    ),
                                    OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: isBlocked
                                            ? AppColors.success
                                            : AppColors.error,
                                      ),
                                      onPressed: () => _toggleAccountStatus(u),
                                      child: Text(
                                          isBlocked ? 'Unblock' : 'Block'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final String label;
  final Color color;
  final Color textColor;

  const _StatusPill({
    required this.label,
    required this.color,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Text(
        label,
        style: AppTypography.badge.copyWith(color: textColor, fontSize: 10),
      ),
    );
  }
}
