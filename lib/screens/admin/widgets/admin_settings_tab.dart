import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/supabase_admin_service.dart';

/// Admin Settings Tab:
/// - Homepage display & curation flags stored in `public.app_settings`
/// - Admin session profile & secure sign-out
class AdminSettingsTab extends StatefulWidget {
  final VoidCallback onSignedOut;

  const AdminSettingsTab({super.key, required this.onSignedOut});

  @override
  State<AdminSettingsTab> createState() => _AdminSettingsTabState();
}

class _AdminSettingsTabState extends State<AdminSettingsTab> {
  final SupabaseAdminService _admin = SupabaseAdminService();
  bool _isLoading = true;
  bool _isSaving = false;

  int _maxHeroItems = 5;
  bool _showLiveTvRail = true;
  bool _showTrendingRail = true;
  bool _maintenanceMode = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    setState(() => _isLoading = true);
    final cfg = await _admin.fetchHomepageSettings();
    if (!mounted) return;
    setState(() {
      _maxHeroItems = (cfg['max_hero_items'] as num?)?.toInt() ?? 5;
      _showLiveTvRail = cfg['show_live_tv_rail'] != false;
      _showTrendingRail = cfg['show_trending_rail'] != false;
      _maintenanceMode = cfg['maintenance_mode'] == true;
      _isLoading = false;
    });
  }

  Future<void> _saveSettings() async {
    setState(() => _isSaving = true);
    try {
      await _admin.saveHomepageSettings({
        'max_hero_items': _maxHeroItems,
        'show_live_tv_rail': _showLiveTvRail,
        'show_trending_rail': _showTrendingRail,
        'maintenance_mode': _maintenanceMode,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Platform settings saved to Supabase.'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Save error: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;

    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.noirWhite),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Platform & Admin Settings', style: AppTypography.h2),
            const SizedBox(height: 4),
            Text(
              'Configure homepage curation visibility and manage your admin session.',
              style:
                  AppTypography.bodyMedium.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 24),

            // Admin Profile Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.surfaceDark,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.glassBorder),
              ),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppColors.noirWhite,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.verified_user_rounded,
                        color: AppColors.background),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user?.identifier ?? 'Administrator',
                          style: AppTypography.titleLarge,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Role: ADMIN (user_roles verified)',
                          style: AppTypography.bodySmall
                              .copyWith(color: AppColors.success),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => context.go(RouteNames.home),
                    icon: const Icon(Icons.tv_rounded, size: 16),
                    label: const Text('Viewer App'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Homepage Curation Config
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.surfaceDark,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.glassBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Homepage & Display Configuration',
                      style: AppTypography.titleLarge),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Maximum Hero Carousel Slides',
                          style: AppTypography.bodyMedium,
                        ),
                      ),
                      DropdownButton<int>(
                        value: _maxHeroItems.clamp(1, 10),
                        dropdownColor: AppColors.cardSurface,
                        items: List.generate(10, (i) => i + 1)
                            .map((n) => DropdownMenuItem(
                                  value: n,
                                  child: Text('$n slides'),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _maxHeroItems = v);
                        },
                      ),
                    ],
                  ),
                  const Divider(color: AppColors.glassBorder, height: 24),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show Live TV & Sports Rail'),
                    value: _showLiveTvRail,
                    onChanged: (v) => setState(() => _showLiveTvRail = v),
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show Trending Now Rail'),
                    value: _showTrendingRail,
                    onChanged: (v) => setState(() => _showTrendingRail = v),
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Maintenance Banner Mode'),
                    subtitle: Text(
                      'Displays maintenance indicator when catalog maintenance is underway',
                      style: AppTypography.bodySmall
                          .copyWith(color: AppColors.textMuted),
                    ),
                    value: _maintenanceMode,
                    onChanged: (v) => setState(() => _maintenanceMode = v),
                  ),
                  const SizedBox(height: 16),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.noirWhite,
                        foregroundColor: AppColors.background,
                      ),
                      onPressed: _isSaving ? null : _saveSettings,
                      icon: const Icon(Icons.save_rounded, size: 18),
                      label: Text(_isSaving ? 'Saving...' : 'Save Configuration'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Session Logout
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.error,
                side: BorderSide(color: AppColors.error.withValues(alpha: 0.5)),
              ),
              onPressed: () async {
                await auth.logout();
                if (context.mounted) {
                  context.go(RouteNames.login);
                } else {
                  widget.onSignedOut();
                }
              },
              icon: const Icon(Icons.logout_rounded, size: 18),
              label: const Text('Sign Out of Admin Session'),
            ),
          ],
        ),
      ),
    );
  }
}
