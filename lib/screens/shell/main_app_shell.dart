import 'dart:ui';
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
import '../home/home_feed_screen.dart';
import '../subscription/subscription_plans_screen.dart';
import '../../widgets/glass_dock/dock_item.dart';
import '../../widgets/glass_dock/floating_frosted_dock.dart';

/// Responsive Minimal Cinema Noir Navigation Shell:
/// - Desktop/Tablet (>= 768px): Centered translucent top pill bar
///   (`AURA` left, `Home | Search | Cinema | Sports | Library` center, Avatar right).
/// - Mobile (< 768px): Floating monochrome bottom pill dock.
class MainAppShell extends StatefulWidget {
  final StatefulNavigationShell navigationShell;

  const MainAppShell({
    super.key,
    required this.navigationShell,
  });

  @override
  State<MainAppShell> createState() => _MainAppShellState();
}

class _MainAppShellState extends State<MainAppShell> {
  String _selectedDesktopHomePill = 'Home';

  static const List<DockItemData> _dockItems = [
    DockItemData(
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
      label: 'Home',
      routePath: RouteNames.home,
    ),
    DockItemData(
      icon: Icons.search_rounded,
      activeIcon: Icons.search_rounded,
      label: 'Search',
      routePath: RouteNames.search,
    ),
    DockItemData(
      icon: Icons.live_tv_outlined,
      activeIcon: Icons.live_tv_rounded,
      label: 'Sports',
      routePath: RouteNames.explore,
    ),
    DockItemData(
      icon: Icons.video_library_outlined,
      activeIcon: Icons.video_library_rounded,
      label: 'Library',
      routePath: RouteNames.downloads,
    ),
    DockItemData(
      icon: Icons.person_outline_rounded,
      activeIcon: Icons.person_rounded,
      label: 'Account',
      routePath: RouteNames.profile,
    ),
  ];

  void _onBranchTap(int branchIndex, {String? pillLabel}) {
    if (pillLabel != null) {
      setState(() => _selectedDesktopHomePill = pillLabel);
      if (branchIndex == 0) {
        homeFeedFilterNotifier.value = pillLabel;
      }
    }
    widget.navigationShell.goBranch(
      branchIndex,
      initialLocation: branchIndex == widget.navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 768;
    final activeBranch =
        widget.navigationShell.currentIndex.clamp(0, _dockItems.length - 1);

    final activeLabel = switch (activeBranch) {
      1 => 'Search',
      2 => 'Sports',
      3 => 'Library',
      4 => 'Account',
      _ => _selectedDesktopHomePill == 'Cinema' ? 'Cinema' : 'Home',
    };

    return Scaffold(
      backgroundColor: AppColors.background,
      extendBody: true,
      body: Stack(
        children: [
          Positioned.fill(
            child: widget.navigationShell,
          ),

          // Desktop: Centered Noir Top Pill Navbar (`Home | Search | Cinema | Sports | Library`)
          if (isDesktop)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _NoirDesktopNavBar(
                activeLabel: activeLabel,
                activeBranch: activeBranch,
                onSelectPill: (label, branch) =>
                    _onBranchTap(branch, pillLabel: label),
                onAccountTap: () => _onBranchTap(4),
              ),
            ),

          // Mobile: Compact Floating Pill Bottom Bar
          if (!isDesktop)
            FloatingFrostedDock(
              currentIndex: activeBranch,
              items: _dockItems,
              onTabSelected: (idx) => _onBranchTap(idx),
            ),
        ],
      ),
    );
  }
}

class _NoirDesktopNavBar extends StatelessWidget {
  final String activeLabel;
  final int activeBranch;
  final void Function(String label, int branch) onSelectPill;
  final VoidCallback onAccountTap;

  const _NoirDesktopNavBar({
    required this.activeLabel,
    required this.activeBranch,
    required this.onSelectPill,
    required this.onAccountTap,
  });

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final topPad = MediaQuery.of(context).padding.top;
    final hPad = ResponsiveLayout.horizontalPadding(width);
    final activeProfile = context.watch<ProfileProvider>().activeProfile;
    final auth = context.watch<AuthProvider>();
    final isPremium4k = auth.isVip && SubscriptionAccess.isPremium4k(auth.subscriptionPlan);
    final upgradeLabel = !auth.isVip
        ? 'Upgrade'
        : isPremium4k
            ? 'Premium'
            : 'Upgrade 4K';
    final avatarText = (activeProfile?.name.isNotEmpty ?? false)
        ? activeProfile!.name[0].toUpperCase()
        : 'A';

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: EdgeInsets.fromLTRB(hPad, topPad + 12, hPad, 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Colors.black.withValues(alpha: 0.72),
                Colors.black.withValues(alpha: 0.25),
                Colors.transparent,
              ],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: Row(
            children: [
              // Brand Wordmark
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: () => onSelectPill('Home', 0),
                  child: Text(
                    'AURA',
                    style: AppTypography.brandLogo(
                      fontSize: 20,
                      letterSpacing: 4.5,
                    ),
                  ),
                ),
              ),

              const Spacer(),

              // Centered Translucent Nav Pill (`Home | Search | Cinema | Sports | Library`)
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0x9918181B),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.14),
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _DesktopNavPillItem(
                      label: 'Home',
                      isSelected: activeLabel == 'Home',
                      onTap: () => onSelectPill('Home', 0),
                    ),
                    _DesktopNavPillItem(
                      label: 'Search',
                      isSelected: activeLabel == 'Search',
                      onTap: () => onSelectPill('Search', 1),
                    ),
                    _DesktopNavPillItem(
                      label: 'Cinema',
                      isSelected: activeLabel == 'Cinema',
                      onTap: () => onSelectPill('Cinema', 0),
                    ),
                    _DesktopNavPillItem(
                      label: 'Sports',
                      isSelected: activeLabel == 'Sports',
                      onTap: () => onSelectPill('Sports', 2),
                    ),
                    _DesktopNavPillItem(
                      label: 'Library',
                      isSelected: activeLabel == 'Library',
                      onTap: () => onSelectPill('Library', 3),
                    ),
                  ],
                ),
              ),

              const Spacer(),

              // Upgrade / Plan pill (beside profile avatar)
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: () => context.push(RouteNames.subscribe),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      gradient: isPremium4k ? null : kUpgradeGradient,
                      color: isPremium4k
                          ? kUpgradeAmber.withValues(alpha: 0.16)
                          : null,
                      borderRadius: BorderRadius.circular(999),
                      border: isPremium4k
                          ? Border.all(
                              color: kUpgradeAmber.withValues(alpha: 0.65),
                            )
                          : null,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isPremium4k
                              ? Icons.workspace_premium_rounded
                              : Icons.auto_awesome_rounded,
                          size: 14,
                          color: isPremium4k ? kUpgradeAmber : Colors.white,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          upgradeLabel,
                          style: TextStyle(
                            color: isPremium4k ? kUpgradeAmber : Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // Account Avatar (top-right)
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: onAccountTap,
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: activeProfile != null
                            ? [
                                activeProfile.themeColor,
                                Color.lerp(
                                  activeProfile.themeColor,
                                  Colors.black,
                                  0.35,
                                )!,
                              ]
                            : const [Color(0xFF27272A), Color(0xFF18181B)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      border: Border.all(
                        color: activeBranch == 4
                            ? AppColors.noirWhite
                            : Colors.white.withValues(alpha: 0.25),
                        width: activeBranch == 4 ? 1.8 : 1.0,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      avatarText,
                      style: AppTypography.bodySmall.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopNavPillItem extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _DesktopNavPillItem({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),
          decoration: BoxDecoration(
            color: isSelected
                ? Colors.white.withValues(alpha: 0.16)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: AppTypography.bodySmall.copyWith(
              fontSize: 12.5,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
              color: isSelected
                  ? AppColors.noirWhite
                  : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
