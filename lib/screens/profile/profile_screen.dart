import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_constants.dart';
import '../../core/responsive/responsive_layout.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/subscription_access.dart';
import '../../providers/auth_provider.dart';
import '../../providers/profile_provider.dart';
import '../../services/auth_api_service.dart';
import '../../widgets/common/aura_glow_button.dart';
import '../../widgets/dialogs/add_profile_dialog.dart';
import '../../widgets/dialogs/kids_pin_dialog.dart';
import '../subscription/subscription_plans_screen.dart';

/// Minimal Cinema Noir Profile & Account Settings Screen.
/// - Displays real VIP plan & expiry from `AuthProvider` (`subscriptions`).
/// - Loads & persists streaming, subtitle & maturity settings to `app_user_settings`.
/// - Displays real active backend sessions (`user_sessions`) with revoke actions.
/// - Supports Kids Mode PIN lock & PIN change, Edit Profile, Change Password & Logout.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final AuthApiService _apiService = AuthApiService();

  static const List<String> _qualityOptions = [
    'Auto 4K HDR',
    '1080p FHD',
    'Data Saver',
  ];
  static const List<String> _subtitleOptions = [
    'Off',
    'English',
    'Telugu',
    'Hindi',
    'Spanish',
  ];
  static const List<String> _maturityRatings = [
    'All (G)',
    '13+ (PG-13)',
    '16+ (TV-14)',
    '18+ (TV-MA)',
  ];

  int _qualityIndex = 0;
  int _subtitleIndex = 0;
  int _selectedMaturityIndex = 3;
  bool _spatialAudio = true;
  bool _hardwareAcceleration = true;
  bool _autoPlayNext = true;
  bool _autoPlayPreviews = false;

  List<Map<String, dynamic>> _activeSessions = [];
  List<Map<String, dynamic>> _paymentHistory = [];
  bool _loadingSessions = false;
  bool _loadingBilling = false;
  bool _signingOutAll = false;

  @override
  void initState() {
    super.initState();
    _loadAccountData();
  }

  Future<void> _loadAccountData() async {
    try {
      final hasNode = await _apiService.hasNodeSession();
      if (!hasNode || !mounted) return;

      context.read<AuthProvider>().refreshSubscription();
      setState(() {
        _loadingSessions = true;
        _loadingBilling = true;
      });

      final results = await Future.wait([
        _apiService.getViewerSettings().catchError((_) => <String, dynamic>{}),
        _apiService
            .getActiveSessions()
            .catchError((_) => <Map<String, dynamic>>[]),
        _apiService
            .getPaymentHistory()
            .catchError((_) => <Map<String, dynamic>>[]),
      ]);

      if (!mounted) return;
      final s = results[0] as Map<String, dynamic>;
      final sessions = results[1] as List<Map<String, dynamic>>;
      final billing = results[2] as List<Map<String, dynamic>>;

      final qIdx = _qualityOptions
          .indexOf((s['streaming_quality'] ?? 'Auto 4K HDR').toString());
      final subIdx =
          _subtitleOptions.indexOf((s['subtitle_language'] ?? 'Off').toString());
      final mIdx = _maturityRatings
          .indexOf((s['maturity_rating'] ?? '18+ (TV-MA)').toString());

      setState(() {
        if (qIdx >= 0) _qualityIndex = qIdx;
        if (subIdx >= 0) _subtitleIndex = subIdx;
        if (mIdx >= 0) _selectedMaturityIndex = mIdx;
        _spatialAudio = s['spatial_audio'] != false;
        _hardwareAcceleration = s['hardware_acceleration'] != false;
        _autoPlayNext = s['auto_play_next'] != false;
        _autoPlayPreviews = s['auto_play_previews'] == true;
        _activeSessions = sessions;
        _paymentHistory = billing;
        _loadingSessions = false;
        _loadingBilling = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loadingSessions = false;
          _loadingBilling = false;
        });
      }
    }
  }

  String _formatInr(num amount) {
    final val = amount.round();
    final str = val.toString();
    if (str.length <= 3) return '₹$str';
    final head = str.substring(0, str.length - 3);
    final tail = str.substring(str.length - 3);
    return '₹$head,$tail';
  }

  Future<void> _showBillingHistorySheet() async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> refreshSheet() async {
            setSheetState(() => _loadingBilling = true);
            try {
              final list = await _apiService.getPaymentHistory();
              if (mounted) {
                setState(() {
                  _paymentHistory = list;
                  _loadingBilling = false;
                });
              }
              setSheetState(() => _loadingBilling = false);
            } catch (_) {
              if (mounted) setState(() => _loadingBilling = false);
              setSheetState(() => _loadingBilling = false);
            }
          }

          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.78,
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Billing & Payment History (${_paymentHistory.length})',
                          style: AppTypography.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Refresh',
                        onPressed: refreshSheet,
                        icon: const Icon(Icons.refresh_rounded, size: 20),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_loadingBilling)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: CircularProgressIndicator(
                          color: AppColors.noirWhite,
                        ),
                      ),
                    )
                  else if (_paymentHistory.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        'No payments or refunds found for this account yet.',
                        style: AppTypography.bodySmall
                            .copyWith(color: AppColors.textMuted),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: _paymentHistory.length,
                        itemBuilder: (_, idx) {
                          final tx = _paymentHistory[idx];
                          final status = (tx['status'] ?? 'pending')
                              .toString()
                              .toLowerCase();
                          final planName = SubscriptionAccess.planDisplayName(
                            (tx['plan'] ?? '').toString(),
                          );
                          final cycle = (tx['billingCycle'] ?? '').toString();
                          final amount = (tx['amountInr'] as num?) ?? 0;
                          final refId = (tx['paymentId'] ?? tx['orderId'] ?? '—')
                              .toString();
                          final created = (tx['createdAt'] ?? '')
                              .toString()
                              .split('T')
                              .first;
                          final refundId = (tx['refundId'] ?? '').toString();
                          final refundAmt =
                              (tx['refundAmountInr'] as num?) ?? amount;
                          final refundReason =
                              (tx['refundReason'] ?? '').toString();
                          final refundedAt = (tx['refundedAt'] ?? '')
                              .toString()
                              .split('T')
                              .first;

                          final statusColor = switch (status) {
                            'succeeded' => const Color(0xFF34D399),
                            'refunded' => const Color(0xFF60A5FA),
                            'failed' => AppColors.error,
                            _ => const Color(0xFFF59E0B),
                          };

                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppColors.cardSurface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: status == 'refunded'
                                    ? const Color(0xFF60A5FA)
                                        .withValues(alpha: 0.45)
                                    : AppColors.glassBorder,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '$planName${cycle.isNotEmpty ? ' ($cycle)' : ''}',
                                        style: AppTypography.titleMedium,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Ref: $refId • $created',
                                        style: AppTypography.bodySmall.copyWith(
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                      if (status == 'refunded') ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          'Refunded ${_formatInr(refundAmt)}${refundedAt.isNotEmpty ? ' on $refundedAt' : ''}${refundId.isNotEmpty ? ' • $refundId' : ''}',
                                          style: AppTypography.bodySmall.copyWith(
                                            color: const Color(0xFF93C5FD),
                                            fontSize: 11.5,
                                          ),
                                        ),
                                        if (refundReason.isNotEmpty)
                                          Text(
                                            'Reason: $refundReason',
                                            style: AppTypography.bodySmall
                                                .copyWith(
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
                                            : AppColors.noirWhite,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color:
                                            statusColor.withValues(alpha: 0.14),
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
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _handleSignOutAllDevices(
    BuildContext context,
    AuthProvider authProvider,
    ProfileProvider profileProvider,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceDark,
        title: Text('Sign Out All Devices?', style: AppTypography.titleLarge),
        content: Text(
          'This will immediately revoke your active sessions on every phone, TV, and browser.',
          style:
              AppTypography.bodySmall.copyWith(color: AppColors.textSecondary),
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
            child: const Text('Sign Out All'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    setState(() => _signingOutAll = true);
    final revokedOnServer = await authProvider.logoutAllSessions();
    await profileProvider.resetOnLogout();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          revokedOnServer
              ? 'Signed out from all active devices.'
              : 'Signed out from this device.',
        ),
        backgroundColor: AppColors.success,
      ),
    );
    context.go(RouteNames.login);
  }

  Future<void> _persistSettings() async {
    try {
      if (!await _apiService.hasNodeSession()) return;
      await _apiService.updateViewerSettings({
        'streaming_quality': _qualityOptions[_qualityIndex],
        'subtitle_language': _subtitleOptions[_subtitleIndex],
        'spatial_audio': _spatialAudio,
        'hardware_acceleration': _hardwareAcceleration,
        'auto_play_next': _autoPlayNext,
        'auto_play_previews': _autoPlayPreviews,
        'maturity_rating': _maturityRatings[_selectedMaturityIndex],
      });
    } catch (_) {}
  }

  Future<void> _revokeSession(String sessionId) async {
    try {
      await _apiService.revokeSessionById(sessionId);
      setState(() {
        _activeSessions.removeWhere((s) => s['id']?.toString() == sessionId);
      });
    } catch (_) {}
  }

  void _showSessionsSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surfaceDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Active Sessions (${_activeSessions.length})',
                      style: AppTypography.titleLarge),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_activeSessions.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'No active backend sessions recorded for this account.',
                    style: AppTypography.bodySmall
                        .copyWith(color: AppColors.textMuted),
                  ),
                )
              else
                ..._activeSessions.map((sess) {
                  final id = sess['id']?.toString() ?? '';
                  final device =
                      (sess['device_name'] ?? 'Web / Desktop Browser').toString();
                  final created = (sess['created_at'] ?? '').toString();
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.cardSurface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.glassBorder),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.devices_rounded,
                            color: AppColors.noirWhite, size: 22),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(device, style: AppTypography.titleMedium),
                              Text(
                                'Signed in: ${created.split('T').first}',
                                style: AppTypography.bodySmall
                                    .copyWith(color: AppColors.textMuted),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            await _revokeSession(id);
                            setSheetState(() {});
                          },
                          child: const Text(
                            'Revoke',
                            style: TextStyle(color: AppColors.error),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showChangeKidsPinDialog(ProfileProvider provider) async {
    final pinCtrl = TextEditingController();
    String? err;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surfaceDark,
          title: Text('Change Kids PIN', style: AppTypography.titleLarge),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: pinCtrl,
                maxLength: AppConstants.kidsPinLength,
                keyboardType: TextInputType.number,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New 4-digit PIN'),
              ),
              if (err != null)
                Text(err!,
                    style:
                        const TextStyle(color: AppColors.error, fontSize: 12)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.noirWhite,
                foregroundColor: AppColors.background,
              ),
              onPressed: () async {
                final pin = pinCtrl.text.trim();
                if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
                  setDialogState(() => err = 'Enter exactly 4 digits.');
                  return;
                }
                await provider.updateKidsPinSettings(
                    isEnabled: true, newPin: pin);
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Kids Mode PIN updated.'),
                      backgroundColor: AppColors.success,
                    ),
                  );
                }
              },
              child: const Text('Save PIN'),
            ),
          ],
        ),
      ),
    );
  }

  IconData _profileAvatarIcon(String? iconName, bool isKids) {
    if (isKids) return Icons.sentiment_satisfied_alt_rounded;
    switch (iconName) {
      case 'movie':
        return Icons.movie_creation_outlined;
      case 'group':
        return Icons.groups_rounded;
      case 'star':
        return Icons.star_rounded;
      case 'child_care':
        return Icons.sentiment_satisfied_alt_rounded;
      default:
        return Icons.person_rounded;
    }
  }

  Future<void> _goToWhoIsWatching(
    BuildContext context,
    ProfileProvider profileProvider,
  ) async {
    await profileProvider.clearActiveProfile(preserveKidsLock: true);
    if (context.mounted) {
      context.go(RouteNames.whoIsWatching);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileProvider = context.watch<ProfileProvider>();
    final authProvider = context.watch<AuthProvider>();
    final activeProfile = profileProvider.activeProfile;
    final width = MediaQuery.sizeOf(context).width;
    final hPad = ResponsiveLayout.horizontalPadding(width);
    final isWide = width >= ResponsiveLayout.tabletBreakpoint;

    final isVip = authProvider.isVip;
    final planName =
        SubscriptionAccess.planDisplayName(authProvider.subscriptionPlan);
    final planLabel = isVip ? planName.toUpperCase() : 'MOBILE FREE';
    final expiryStr = authProvider.subscriptionExpiresAt != null
        ? '${authProvider.maxQuality} • ${authProvider.maxScreens} screens • Valid until ${authProvider.subscriptionExpiresAt!.toLocal().toString().split(' ').first}'
        : isVip
            ? '${authProvider.maxQuality} • ${authProvider.maxScreens} screens • ${authProvider.isAdFree ? 'Ad-Free' : 'Ad-Supported'}'
            : '720p HD • 1 screen • Upgrade for Top Rated & New Movies';

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(hPad, isWide ? 84 : 16, hPad, 120),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ACCOUNT & STREAMING',
                              style: AppTypography.badge.copyWith(
                                color: AppColors.textMuted,
                                letterSpacing: 1.8,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text('Profile & Settings', style: AppTypography.h1),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Switch Profile',
                        onPressed: () =>
                            _goToWhoIsWatching(context, profileProvider),
                        icon: const Icon(Icons.switch_account_rounded,
                            color: AppColors.noirWhite, size: 24),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),

                  // Active Profile Card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceDark,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.glassBorder),
                    ),
                    child: Wrap(
                      spacing: 16,
                      runSpacing: 14,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          width: 60,
                          height: 60,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            color: activeProfile?.themeColor ??
                                AppColors.cardSurface,
                            border: Border.all(
                                color: AppColors.glassBorderBright),
                          ),
                          child: Icon(
                            _profileAvatarIcon(
                              activeProfile?.avatarIcon,
                              activeProfile?.isKids == true,
                            ),
                            size: 30,
                            color: Colors.white,
                          ),
                        ),
                        SizedBox(
                          width: 260,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      activeProfile?.name ?? 'Viewer',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTypography.h3,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: activeProfile?.isKids == true
                                          ? AppColors.kidsModeAmber
                                          : isVip
                                              ? AppColors.noirWhite
                                              : AppColors.cardSurface,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                          color: AppColors.glassBorder),
                                    ),
                                    child: Text(
                                      activeProfile?.isKids == true
                                          ? 'KIDS'
                                          : planLabel,
                                      style: AppTypography.badge.copyWith(
                                        color: activeProfile?.isKids == true ||
                                                isVip
                                            ? AppColors.background
                                            : AppColors.noirWhite,
                                        fontSize: 9.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                authProvider.currentUser?.identifier ??
                                    'Signed-in Account',
                                style: AppTypography.bodySmall
                                    .copyWith(color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (activeProfile != null &&
                                !profileProvider.isGuestMode)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.noirWhite,
                                  side: const BorderSide(
                                      color: AppColors.glassBorderBright),
                                ),
                                onPressed: () => AddProfileDialog.show(
                                  context,
                                  existingProfile: activeProfile,
                                ),
                                icon:
                                    const Icon(Icons.edit_outlined, size: 16),
                                label: const Text('Edit Profile'),
                              ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.noirWhite,
                                side: const BorderSide(
                                    color: AppColors.glassBorderBright),
                              ),
                              onPressed: () =>
                                  _goToWhoIsWatching(context, profileProvider),
                              icon:
                                  const Icon(Icons.sync_alt_rounded, size: 16),
                              label: const Text('Switch Profile'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Real VIP Membership & Active Sessions Card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceDark,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: isVip
                            ? AppColors.noirWhite.withValues(alpha: 0.45)
                            : AppColors.glassBorder,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.workspace_premium_rounded,
                                color: AppColors.noirWhite, size: 22),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isVip
                                        ? 'Aura Stream $planName'
                                        : 'Aura Stream Mobile Free',
                                    style: AppTypography.titleLarge,
                                  ),
                                  Text(
                                    expiryStr,
                                    style: AppTypography.bodySmall.copyWith(
                                        color: AppColors.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            InkWell(
                              onTap: () => context.push(RouteNames.subscribe),
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 18, vertical: 10),
                                decoration: BoxDecoration(
                                  gradient: isVip ? null : kUpgradeGradient,
                                  color: isVip ? AppColors.noirWhite : null,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  isVip ? 'Manage Plan' : 'Upgrade',
                                  style: TextStyle(
                                    color: isVip
                                        ? AppColors.background
                                        : Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const Divider(color: AppColors.glassBorder, height: 24),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.devices_rounded,
                                    color: AppColors.noirSilver, size: 18),
                                const SizedBox(width: 8),
                                Text(
                                  _loadingSessions
                                      ? 'Loading active sessions...'
                                      : '${_activeSessions.length} active session(s)',
                                  style: AppTypography.bodySmall,
                                ),
                              ],
                            ),
                            TextButton(
                              onPressed: _showSessionsSheet,
                              child: const Text(
                                'Manage Sessions',
                                style: TextStyle(color: AppColors.noirWhite),
                              ),
                            ),
                          ],
                        ),
                        const Divider(color: AppColors.glassBorder, height: 18),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  const Icon(Icons.receipt_long_rounded,
                                      color: AppColors.noirSilver, size: 18),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      _loadingBilling
                                          ? 'Loading billing history...'
                                          : '${_paymentHistory.length} payment / refund record(s)',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTypography.bodySmall,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              onPressed: _showBillingHistorySheet,
                              child: const Text(
                                'Billing History',
                                style: TextStyle(color: AppColors.noirWhite),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),

                  // Streaming & Subtitle Preferences
                  _buildSectionTitle('STREAMING & SUBTITLES', AppColors.textMuted),
                  const SizedBox(height: 12),

                  _buildChoiceCard(
                    title: 'Default Streaming Quality',
                    options: _qualityOptions,
                    selectedIndex: _qualityIndex,
                    onSelected: (i) {
                      setState(() => _qualityIndex = i);
                      _persistSettings();
                    },
                  ),
                  const SizedBox(height: 10),
                  _buildChoiceCard(
                    title: 'Default Subtitle Language',
                    options: _subtitleOptions,
                    selectedIndex: _subtitleIndex,
                    onSelected: (i) {
                      setState(() => _subtitleIndex = i);
                      _persistSettings();
                    },
                  ),
                  const SizedBox(height: 10),

                  _buildSwitchTile(
                    icon: Icons.surround_sound_rounded,
                    title: 'Dolby Atmos & Spatial Audio',
                    subtitle: 'Enhanced multi-channel audio stage',
                    value: _spatialAudio,
                    onChanged: (v) {
                      setState(() => _spatialAudio = v);
                      _persistSettings();
                    },
                  ),
                  _buildSwitchTile(
                    icon: Icons.speed_rounded,
                    title: 'Hardware Video Acceleration',
                    subtitle: 'GPU-accelerated 4K HDR decoding',
                    value: _hardwareAcceleration,
                    onChanged: (v) {
                      setState(() => _hardwareAcceleration = v);
                      _persistSettings();
                    },
                  ),
                  _buildSwitchTile(
                    icon: Icons.skip_next_rounded,
                    title: 'Auto-Play Next Episode',
                    subtitle: 'Automatically start next episode in queue',
                    value: _autoPlayNext,
                    onChanged: (v) {
                      setState(() => _autoPlayNext = v);
                      _persistSettings();
                    },
                  ),
                  _buildSwitchTile(
                    icon: Icons.volume_up_rounded,
                    title: 'Auto-Play Audio Previews',
                    subtitle: 'Enable preview sound while browsing',
                    value: _autoPlayPreviews,
                    onChanged: (v) {
                      setState(() => _autoPlayPreviews = v);
                      _persistSettings();
                    },
                  ),
                  const SizedBox(height: 28),

                  // Parental Security
                  _buildSectionTitle('PARENTAL CONTROLS & KIDS PIN', AppColors.kidsModeAmber),
                  const SizedBox(height: 12),
                  _buildChoiceCard(
                    title: 'Maturity Rating Restriction',
                    options: _maturityRatings,
                    selectedIndex: _selectedMaturityIndex,
                    onSelected: (i) {
                      setState(() => _selectedMaturityIndex = i);
                      _persistSettings();
                    },
                  ),
                  const SizedBox(height: 10),
                  _buildSwitchTile(
                    icon: Icons.pin_rounded,
                    title: 'Kids Mode 4-Digit PIN Lock',
                    subtitle: profileProvider.isKidsPinEnabled
                        ? 'PIN required to exit Kids Profile'
                        : 'Disabled',
                    value: profileProvider.isKidsPinEnabled,
                    onChanged: (val) async {
                      if (!val) {
                        final ok = await KidsPinDialog.show(
                          context,
                          title: 'Disable PIN',
                          expectedPin: profileProvider.kidsPin,
                        );
                        if (ok) {
                          await profileProvider.updateKidsPinSettings(
                              isEnabled: false);
                        }
                      } else {
                        await profileProvider.updateKidsPinSettings(
                            isEnabled: true);
                      }
                    },
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () =>
                          _showChangeKidsPinDialog(profileProvider),
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('Change Kids PIN'),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Account Actions
                  _buildSectionTitle('ACCOUNT ACTIONS', AppColors.textMuted),
                  const SizedBox(height: 12),
                  AuraGlowButton(
                    label: 'Edit Account Profile',
                    icon: Icons.manage_accounts_rounded,
                    isSecondary: true,
                    onPressed: () => _showEditAccountDialog(context),
                  ),
                  const SizedBox(height: 12),
                  AuraGlowButton(
                    label: 'Change Password',
                    icon: Icons.lock_reset_rounded,
                    isSecondary: true,
                    onPressed: () => _showChangePasswordDialog(context),
                  ),
                  const SizedBox(height: 12),
                  AuraGlowButton(
                    label: 'Switch Profile ("Who\'s Watching?")',
                    icon: Icons.switch_account_rounded,
                    isSecondary: true,
                    onPressed: () =>
                        _goToWhoIsWatching(context, profileProvider),
                  ),
                  const SizedBox(height: 12),
                  AuraGlowButton(
                    label: _signingOutAll
                        ? 'Signing Out All Devices...'
                        : 'Sign Out All Devices',
                    icon: Icons.devices_other_rounded,
                    isSecondary: true,
                    onPressed: _signingOutAll
                        ? null
                        : () => _handleSignOutAllDevices(
                              context,
                              authProvider,
                              profileProvider,
                            ),
                  ),
                  const SizedBox(height: 12),
                  AuraGlowButton(
                    label: 'Sign Out of Aura Stream',
                    icon: Icons.logout_rounded,
                    isSecondary: true,
                    glowColor: AppColors.error,
                    onPressed: () async {
                      await authProvider.logout();
                      await profileProvider.resetOnLogout();
                      if (context.mounted) context.go(RouteNames.login);
                    },
                  ),
                  const SizedBox(height: 24),
                  _buildSectionTitle('DANGER ZONE', AppColors.error),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.error,
                        side: BorderSide(
                          color: AppColors.error.withValues(alpha: 0.55),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => _showDeleteAccountDialog(
                        context,
                        authProvider,
                        profileProvider,
                      ),
                      icon: const Icon(Icons.delete_forever_rounded, size: 20),
                      label: const Text(
                        'Delete Account',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title, Color accent) {
    return Text(
      title,
      style: AppTypography.badge.copyWith(
        color: accent,
        letterSpacing: 1.5,
        fontWeight: FontWeight.w800,
      ),
    );
  }

  Widget _buildChoiceCard({
    required String title,
    required List<String> options,
    required int selectedIndex,
    required ValueChanged<int> onSelected,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceDark,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppTypography.titleMedium),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List.generate(options.length, (i) {
              final active = i == selectedIndex;
              return ChoiceChip(
                label: Text(options[i]),
                selected: active,
                selectedColor: AppColors.noirWhite,
                backgroundColor: AppColors.cardSurface,
                labelStyle: AppTypography.bodySmall.copyWith(
                  color: active ? AppColors.background : AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
                onSelected: (_) => onSelected(i),
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildSwitchTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceDark,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        secondary: Icon(icon, color: AppColors.noirWhite, size: 22),
        title: Text(title, style: AppTypography.titleMedium),
        subtitle: Text(
          subtitle,
          style: AppTypography.bodySmall.copyWith(color: AppColors.textMuted),
        ),
        value: value,
        onChanged: onChanged,
      ),
    );
  }

  Future<void> _showEditAccountDialog(BuildContext context) async {
    final auth = context.read<AuthProvider>();
    final user = auth.currentUser;
    final nameCtrl = TextEditingController(text: user?.fullName ?? '');
    final usernameCtrl = TextEditingController(text: user?.username ?? '');
    String? err;
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surfaceDark,
          title: Text('Edit Account Profile', style: AppTypography.titleLarge),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Full Name'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: usernameCtrl,
                decoration: const InputDecoration(labelText: 'Username'),
              ),
              if (err != null) ...[
                const SizedBox(height: 10),
                Text(err!,
                    style:
                        const TextStyle(color: AppColors.error, fontSize: 12)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.noirWhite,
                foregroundColor: AppColors.background,
              ),
              onPressed: saving
                  ? null
                  : () async {
                      setDialogState(() {
                        saving = true;
                        err = null;
                      });
                      try {
                        await AuthApiService().updateProfile(
                          fullName: nameCtrl.text.trim(),
                          username: usernameCtrl.text.trim(),
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Profile updated successfully.'),
                              backgroundColor: AppColors.success,
                            ),
                          );
                        }
                      } catch (e) {
                        setDialogState(() {
                          saving = false;
                          err = e.toString().replaceFirst('Exception: ', '');
                        });
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showChangePasswordDialog(BuildContext context) async {
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? err;
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surfaceDark,
          title: Text('Change Password', style: AppTypography.titleLarge),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: currentCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Current Password'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: newCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New Password'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: confirmCtrl,
                obscureText: true,
                decoration:
                    const InputDecoration(labelText: 'Confirm New Password'),
              ),
              if (err != null) ...[
                const SizedBox(height: 10),
                Text(err!,
                    style:
                        const TextStyle(color: AppColors.error, fontSize: 12)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.noirWhite,
                foregroundColor: AppColors.background,
              ),
              onPressed: saving
                  ? null
                  : () async {
                      setDialogState(() {
                        saving = true;
                        err = null;
                      });
                      try {
                        await AuthApiService().changePassword(
                          currentPassword: currentCtrl.text,
                          newPassword: newCtrl.text,
                          confirmPassword: confirmCtrl.text,
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Password changed successfully.'),
                              backgroundColor: AppColors.success,
                            ),
                          );
                        }
                      } catch (e) {
                        setDialogState(() {
                          saving = false;
                          err = e.toString().replaceFirst('Exception: ', '');
                        });
                      }
                    },
              child: Text(saving ? 'Updating...' : 'Update'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDeleteAccountDialog(
    BuildContext context,
    AuthProvider authProvider,
    ProfileProvider profileProvider,
  ) async {
    if (authProvider.currentUser?.id == 'guest_user') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'You are browsing as a Guest. Sign in with a registered account to manage account deletion.',
          ),
          backgroundColor: AppColors.surfaceDark,
        ),
      );
      return;
    }

    final passwordCtrl = TextEditingController();
    bool obscure = true;
    bool deleting = false;
    String? err;

    await showDialog<void>(
      context: context,
      barrierDismissible: !deleting,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surfaceDark,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: AppColors.error.withValues(alpha: 0.4)),
          ),
          title: Row(
            children: [
              const Icon(Icons.warning_amber_rounded,
                  color: AppColors.error, size: 22),
              const SizedBox(width: 8),
              Text('Delete Account', style: AppTypography.titleLarge),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'This action is permanent and cannot be undone. All your profiles, watchlist, watch history, preferences, active sessions, and subscription access will be deleted immediately.',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: passwordCtrl,
                  obscureText: obscure,
                  enabled: !deleting,
                  decoration: InputDecoration(
                    labelText: 'Confirm Password',
                    hintText: 'Enter your current password',
                    suffixIcon: IconButton(
                      icon: Icon(
                        obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 18,
                      ),
                      onPressed: () =>
                          setDialogState(() => obscure = !obscure),
                    ),
                  ),
                ),
                if (err != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    err!,
                    style:
                        const TextStyle(color: AppColors.error, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: deleting ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.error,
                foregroundColor: Colors.white,
              ),
              onPressed: deleting
                  ? null
                  : () async {
                      final pw = passwordCtrl.text;
                      if (pw.isEmpty) {
                        setDialogState(
                          () => err = 'Please enter your password to confirm.',
                        );
                        return;
                      }
                      setDialogState(() {
                        deleting = true;
                        err = null;
                      });
                      try {
                        await authProvider.deleteAccount(password: pw);
                        await profileProvider.resetOnLogout();
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Your account has been permanently deleted.',
                              ),
                              backgroundColor: AppColors.success,
                            ),
                          );
                          context.go(RouteNames.login);
                        }
                      } catch (e) {
                        setDialogState(() {
                          deleting = false;
                          err = e.toString().replaceFirst('Exception: ', '');
                        });
                      }
                    },
              child: Text(deleting ? 'Deleting...' : 'Permanently Delete'),
            ),
          ],
        ),
      ),
    );
    passwordCtrl.dispose();
  }
}
