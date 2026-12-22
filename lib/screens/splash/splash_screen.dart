import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_constants.dart';
import '../../core/router/app_router.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/auth_provider.dart';
import '../../providers/profile_provider.dart';
import '../../widgets/common/aura_logo.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  Timer? _navTimer;
  late final AnimationController _progressController;

  @override
  void initState() {
    super.initState();
    _progressController = AnimationController(
      vsync: this,
      duration: AppConstants.splashDuration,
    )..forward();

    // If the user refreshed an authenticated route (e.g. /home, /profile),
    // restore session immediately without making them wait through the full splash.
    if (AppRouter.pendingLocation != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _navigateNext());
    } else {
      _navTimer = Timer(AppConstants.splashDuration, _navigateNext);
    }
  }

  Future<void> _navigateNext() async {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    final profile = context.read<ProfileProvider>();
    final targetAfterRestore = AppRouter.pendingLocation;
    AppRouter.pendingLocation = null;

    await auth.restoreSession();
    if (!mounted) return;

    if (auth.isAuthenticated) {
      if (auth.isAdmin) {
        context.go(RouteNames.admin);
        return;
      }
      await profile.loadCloudProfiles(
        isGuest: auth.currentUser?.id == 'guest_user',
        autoRestoreSaved: true,
      );
      if (!mounted) return;
      if (profile.activeProfile != null) {
        final canRestoreTarget = targetAfterRestore != null &&
            targetAfterRestore.isNotEmpty &&
            !targetAfterRestore.startsWith(RouteNames.splash) &&
            !targetAfterRestore.startsWith(RouteNames.login) &&
            !targetAfterRestore.startsWith(RouteNames.whoIsWatching) &&
            !targetAfterRestore.startsWith(RouteNames.player);
        context.go(canRestoreTarget ? targetAfterRestore : RouteNames.home);
      } else {
        context.go(RouteNames.whoIsWatching);
      }
    } else {
      context.go(RouteNames.login);
    }
  }

  @override
  void dispose() {
    _navTimer?.cancel();
    _progressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AuraLogo(size: 88, showTagline: true, isAnimated: true),
                  const SizedBox(height: 44),
                  SizedBox(
                    width: 180,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: AnimatedBuilder(
                        animation: _progressController,
                        builder: (context, _) {
                          return LinearProgressIndicator(
                            value: _progressController.value,
                            minHeight: 2.5,
                            backgroundColor: AppColors.cardSurface,
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              AppColors.noirWhite,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              right: 20,
              bottom: 20,
              child: TextButton(
                onPressed: () {
                  _navTimer?.cancel();
                  _navigateNext();
                },
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.textSecondary,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Skip',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.arrow_forward_rounded,
                      size: 14,
                      color: AppColors.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
