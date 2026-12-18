import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/user_profile.dart';
import '../../providers/auth_provider.dart';
import '../../providers/profile_provider.dart';
import '../../widgets/dialogs/add_profile_dialog.dart';
import '../../widgets/dialogs/kids_pin_dialog.dart';
import 'widgets/profile_avatar_card.dart';

class WhoIsWatchingScreen extends StatefulWidget {
  const WhoIsWatchingScreen({super.key});

  @override
  State<WhoIsWatchingScreen> createState() => _WhoIsWatchingScreenState();
}

class _WhoIsWatchingScreenState extends State<WhoIsWatchingScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = context.read<AuthProvider>();
      final isGuest = auth.currentUser?.id == 'guest_user';
      context.read<ProfileProvider>().loadCloudProfiles(isGuest: isGuest);
    });
  }

  Future<void> _handleProfileSelection(
    BuildContext context,
    ProfileProvider provider,
    UserProfile targetProfile,
  ) async {
    final current = provider.activeProfile;
    final inKidsLock = current?.isKids == true || provider.isKidsLocked;

    if (inKidsLock && !targetProfile.isKids && provider.isKidsPinEnabled) {
      final verified = await KidsPinDialog.show(
        context,
        title: 'Exit Kids Mode',
        subtitle:
            'Enter your 4-digit Parental PIN to switch out of Kids Mode.',
        expectedPin: provider.kidsPin,
      );
      if (!verified) return;
    }

    if (!targetProfile.isKids &&
        targetProfile.kidsPin != null &&
        targetProfile.kidsPin!.isNotEmpty) {
      if (!context.mounted) return;
      final unlocked = await KidsPinDialog.show(
        context,
        title: 'Unlock ${targetProfile.name}',
        subtitle: 'Enter the 4-digit Profile PIN for ${targetProfile.name}.',
        expectedPin: targetProfile.kidsPin!,
      );
      if (!unlocked) return;
    }

    provider.setActiveProfileDirectly(targetProfile);
    if (context.mounted) {
      context.go(RouteNames.home);
    }
  }

  Future<void> _confirmDeleteProfile(
    BuildContext context,
    ProfileProvider provider,
    UserProfile profile,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.8),
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceDark,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.glassBorderBright),
        ),
        title: Text('Delete "${profile.name}"?', style: AppTypography.h3),
        content: Text(
          'This removes the profile along with its watchlist and playback history.',
          style: AppTypography.bodyMedium,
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
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await provider.deleteProfile(profile.id);
    }
  }

  Future<void> _toggleKidsPin(
    BuildContext context,
    ProfileProvider provider,
  ) async {
    if (provider.isKidsPinEnabled) {
      final verified = await KidsPinDialog.show(
        context,
        expectedPin: provider.kidsPin,
      );
      if (verified) {
        provider.updateKidsPinSettings(isEnabled: false);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Kids Mode PIN Exit Lock Disabled')),
          );
        }
      }
    } else {
      provider.updateKidsPinSettings(isEnabled: true);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Kids Mode PIN Exit Lock Enabled')),
        );
      }
    }
  }

  Future<void> _signOutFromGate() async {
    final auth = context.read<AuthProvider>();
    final profiles = context.read<ProfileProvider>();
    await auth.logout();
    await profiles.resetOnLogout();
    if (mounted) {
      context.go(RouteNames.login);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final profileProvider = context.watch<ProfileProvider>();
    final profiles = profileProvider.profiles;
    final isGuest = authProvider.currentUser?.id == 'guest_user';

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 780),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'AURA',
                    style: AppTypography.brandLogo(
                      fontSize: 22,
                      letterSpacing: 6,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    "Who's Watching?",
                    style: AppTypography.h1.copyWith(fontSize: 34),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Choose a profile to sync your watchlist & playback history.',
                    style: AppTypography.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 40),

                  if (profileProvider.isLoading) ...[
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 48),
                      child: Column(
                        children: [
                          CircularProgressIndicator(
                            color: AppColors.noirWhite,
                            strokeWidth: 2.5,
                          ),
                          SizedBox(height: 16),
                          Text(
                            'Loading your profiles...',
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (profileProvider.errorMessage != null) ...[
                    Container(
                      constraints: const BoxConstraints(maxWidth: 420),
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceDark,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.error.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.cloud_off_rounded,
                            color: AppColors.error,
                            size: 32,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            profileProvider.errorMessage!,
                            textAlign: TextAlign.center,
                            style: AppTypography.bodySmall.copyWith(
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.noirWhite,
                              foregroundColor: AppColors.background,
                            ),
                            onPressed: () => profileProvider.loadCloudProfiles(
                              isGuest: isGuest,
                            ),
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Retry Loading Profiles'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 32),
                  ] else ...[
                    Wrap(
                      spacing: 24,
                      runSpacing: 28,
                      alignment: WrapAlignment.center,
                      children: [
                        ...profiles.map((profile) {
                          return ProfileAvatarCard(
                            profile: profile,
                            isEditMode: profileProvider.isEditMode,
                            onTap: () {
                              if (profileProvider.isEditMode) {
                                AddProfileDialog.show(
                                  context,
                                  existingProfile: profile,
                                );
                                return;
                              }
                              _handleProfileSelection(
                                context,
                                profileProvider,
                                profile,
                              );
                            },
                            onDelete: () => _confirmDeleteProfile(
                              context,
                              profileProvider,
                              profile,
                            ),
                          );
                        }),
                        if (profiles.length < 5 && !isGuest)
                          _AddProfileTile(
                            onTap: () => AddProfileDialog.show(context),
                          ),
                      ],
                    ),
                    const SizedBox(height: 44),

                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      alignment: WrapAlignment.center,
                      children: [
                        if (!isGuest)
                          OutlinedButton.icon(
                            onPressed: profileProvider.toggleEditMode,
                            icon: Icon(
                              profileProvider.isEditMode
                                  ? Icons.check_rounded
                                  : Icons.edit_outlined,
                              size: 16,
                            ),
                            label: Text(
                              profileProvider.isEditMode
                                  ? 'Done'
                                  : 'Manage Profiles',
                            ),
                          ),
                        if (!isGuest)
                          OutlinedButton.icon(
                            onPressed: () =>
                                _toggleKidsPin(context, profileProvider),
                            icon: Icon(
                              profileProvider.isKidsPinEnabled
                                  ? Icons.lock_outline_rounded
                                  : Icons.lock_open_rounded,
                              size: 16,
                              color: profileProvider.isKidsPinEnabled
                                  ? AppColors.kidsModeAmber
                                  : AppColors.textSecondary,
                            ),
                            label: Text(
                              profileProvider.isKidsPinEnabled
                                  ? 'Kids PIN: ON'
                                  : 'Kids PIN: OFF',
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],

                  TextButton.icon(
                    onPressed: _signOutFromGate,
                    icon: const Icon(
                      Icons.logout_rounded,
                      size: 15,
                      color: AppColors.textMuted,
                    ),
                    label: Text(
                      'Sign Out',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.textMuted,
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
}

class _AddProfileTile extends StatelessWidget {
  final VoidCallback onTap;

  const _AddProfileTile({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: 142,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 132,
                height: 132,
                decoration: BoxDecoration(
                  color: AppColors.surfaceDark,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: AppColors.glassBorderBright,
                    width: 1.2,
                  ),
                ),
                child: const Icon(
                  Icons.add_rounded,
                  size: 40,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Add Profile',
                style: AppTypography.titleLarge.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'Up to 5 viewers',
                style: AppTypography.bodySmall.copyWith(fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
