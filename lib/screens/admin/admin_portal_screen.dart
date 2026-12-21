import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/auth_provider.dart';
import '../../services/supabase_admin_service.dart';
import '../../widgets/common/aura_glow_button.dart';
import '../../widgets/common/aura_text_field.dart';
import 'widgets/admin_overview_tab.dart';
import 'widgets/admin_settings_tab.dart';
import 'widgets/live_tv_manager_tab.dart';
import 'widgets/media_storage_tab.dart';
import 'widgets/movies_manager_tab.dart';
import 'widgets/revenue_manager_tab.dart';
import 'widgets/seasons_episodes_tab.dart';
import 'widgets/users_manager_tab.dart';

/// Protected `/admin` Portal Screen for Aura Stream.
/// Enforces real Supabase Email + Password authentication AND verifies `is_admin()` RPC.
class AdminPortalScreen extends StatefulWidget {
  const AdminPortalScreen({super.key});

  @override
  State<AdminPortalScreen> createState() => _AdminPortalScreenState();
}

class _AdminPortalScreenState extends State<AdminPortalScreen> {
  final SupabaseAdminService _admin = SupabaseAdminService();
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();

  bool _checkingRole = true;
  bool _isAdmin = false;
  int _selectedTab = 0;

  static const List<({String label, IconData icon})> _navItems = [
    (label: 'Overview', icon: Icons.dashboard_rounded),
    (label: 'Movies & Hero', icon: Icons.movie_filter_rounded),
    (label: 'Series & Episodes', icon: Icons.playlist_play_rounded),
    (label: 'Live TV & EPG', icon: Icons.live_tv_rounded),
    (label: 'Media Storage', icon: Icons.cloud_upload_rounded),
    (label: 'Users & VIP', icon: Icons.people_alt_rounded),
    (label: 'Revenue & Refunds', icon: Icons.currency_rupee_rounded),
    (label: 'Settings', icon: Icons.settings_rounded),
  ];

  @override
  void initState() {
    super.initState();
    _verifyAdminAccess();
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _verifyAdminAccess() async {
    setState(() => _checkingRole = true);
    final ok = await _admin.isAdmin();
    if (mounted) {
      setState(() {
        _isAdmin = ok;
        _checkingRole = false;
      });
    }
  }

  Future<void> _handleAdminSignIn() async {
    final auth = context.read<AuthProvider>();
    final email = _emailCtrl.text.trim();
    final pass = _passwordCtrl.text;
    if (email.isEmpty || pass.isEmpty) return;

    final ok = await auth.signInWithPassword(email, pass);
    if (ok) {
      await _verifyAdminAccess();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final isWide = MediaQuery.of(context).size.width >= 900;

    if (_checkingRole) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: CircularProgressIndicator(color: AppColors.noirWhite),
        ),
      );
    }

    if (!_isAdmin) {
      return _buildAdminLoginGate(auth);
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: isWide
          ? null
          : AppBar(
              backgroundColor: AppColors.surfaceDark,
              title: Text(
                'AURA ADMIN',
                style: AppTypography.brandLogo(fontSize: 18),
              ),
              actions: [
                IconButton(
                  tooltip: 'Open OTT App',
                  icon: const Icon(Icons.open_in_new_rounded),
                  onPressed: () => context.go(RouteNames.home),
                ),
              ],
            ),
      drawer: isWide
          ? null
          : Drawer(
              backgroundColor: AppColors.surfaceDark,
              child: _buildSidebar(auth, closeDrawer: true),
            ),
      body: Row(
        children: [
          if (isWide)
            Container(
              width: 248,
              decoration: const BoxDecoration(
                color: AppColors.surfaceDark,
                border: Border(
                  right: BorderSide(color: AppColors.glassBorder),
                ),
              ),
              child: _buildSidebar(auth),
            ),
          Expanded(
            child: IndexedStack(
              index: _selectedTab,
              children: [
                const AdminOverviewTab(),
                const MoviesManagerTab(),
                const SeasonsEpisodesTab(),
                const LiveTvManagerTab(),
                const MediaStorageTab(),
                const UsersManagerTab(),
                const RevenueManagerTab(),
                AdminSettingsTab(onSignedOut: _verifyAdminAccess),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebar(AuthProvider auth, {bool closeDrawer = false}) {
    final userEmail = auth.currentUser?.identifier ?? 'Admin';
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AURA STREAM',
                  style: AppTypography.brandLogo(fontSize: 18),
                ),
                const SizedBox(height: 4),
                Text(
                  'ADMIN CONTROL CENTER',
                  style: AppTypography.badge.copyWith(
                    color: AppColors.textMuted,
                    letterSpacing: 1.4,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: AppColors.glassBorder, height: 1),
          const SizedBox(height: 12),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: _navItems.length,
              itemBuilder: (context, index) {
                final item = _navItems[index];
                final active = _selectedTab == index;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Material(
                    color: active ? AppColors.noirWhite : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      hoverColor: active
                          ? AppColors.noirWhite
                          : Colors.white.withValues(alpha: 0.08),
                      onTap: () {
                        setState(() => _selectedTab = index);
                        if (closeDrawer && Navigator.canPop(context)) {
                          Navigator.pop(context);
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              item.icon,
                              size: 20,
                              color: active
                                  ? AppColors.background
                                  : AppColors.textSecondary,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                item.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.bodyMedium.copyWith(
                                  color: active
                                      ? AppColors.background
                                      : AppColors.textPrimary,
                                  fontWeight: active
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const Divider(color: AppColors.glassBorder, height: 1),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  userEmail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodySmall
                      .copyWith(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => context.go(RouteNames.home),
                        icon: const Icon(Icons.tv_rounded, size: 16),
                        label: const Text('App'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Sign Out',
                      onPressed: () async {
                        await auth.logout();
                        if (!mounted) return;
                        context.go(RouteNames.login);
                      },
                      icon: const Icon(Icons.logout_rounded,
                          color: AppColors.error, size: 20),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAdminLoginGate(AuthProvider auth) {
    final signedInUser = auth.currentUser;
    final hasSessionButNotAdmin =
        auth.isAuthenticated && signedInUser != null && !_isAdmin;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.go(RouteNames.home),
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Container(
            width: 440,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: AppColors.surfaceDark,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.glassBorderBright),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Icon(Icons.admin_panel_settings_rounded,
                        color: AppColors.noirWhite, size: 28),
                    const SizedBox(width: 10),
                    Text('Admin Portal', style: AppTypography.h2),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Sign in with a Supabase administrator account (`user_roles.role = admin`).',
                  style: AppTypography.bodySmall
                      .copyWith(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 20),

                if (hasSessionButNotAdmin) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: AppColors.error.withValues(alpha: 0.4)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Account "${signedInUser.identifier}" does not have admin access yet.',
                          style: AppTypography.bodySmall
                              .copyWith(color: AppColors.error),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _verifyAdminAccess,
                          child: const Text('Re-check Admin Role'),
                        ),
                      ],
                    ),
                  ),
                ],

                AuraTextField(
                  controller: _emailCtrl,
                  labelText: 'Admin Email',
                  hintText: 'admin@aurastream.tv',
                  prefixIcon: Icons.email_outlined,
                  keyboardType: TextInputType.emailAddress,
                ),
                const SizedBox(height: 14),
                AuraTextField(
                  controller: _passwordCtrl,
                  labelText: 'Password',
                  hintText: '••••••••',
                  prefixIcon: Icons.lock_outline_rounded,
                  obscureText: true,
                  onSubmitted: (_) => _handleAdminSignIn(),
                ),
                if (auth.errorMessage != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    auth.errorMessage!,
                    style:
                        AppTypography.bodySmall.copyWith(color: AppColors.error),
                  ),
                ],
                const SizedBox(height: 22),
                AuraGlowButton(
                  label: 'Sign In to Admin Portal',
                  icon: Icons.login_rounded,
                  isLoading: auth.isLoading,
                  onPressed: _handleAdminSignIn,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
