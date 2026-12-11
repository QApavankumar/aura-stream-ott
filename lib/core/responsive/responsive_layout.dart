import 'package:flutter/material.dart';

/// Responsive breakpoint definitions and spacing helpers for Aura Stream OTT:
/// - Mobile: 320 - 767 px
/// - Tablet: 768 - 1023 px
/// - Desktop: 1024 px and above (max content width capped for 1920 px+ displays)
class ResponsiveLayout {
  ResponsiveLayout._();

  static const double tabletBreakpoint = 768;
  static const double desktopBreakpoint = 1024;
  static const double maxContentWidth = 1480;

  static bool isMobile(double width) => width < tabletBreakpoint;
  static bool isTablet(double width) =>
      width >= tabletBreakpoint && width < desktopBreakpoint;
  static bool isDesktop(double width) => width >= desktopBreakpoint;

  static double horizontalPadding(double width) {
    if (width >= desktopBreakpoint) return 44;
    if (width >= tabletBreakpoint) return 28;
    return 16;
  }

  static double heroHeight(double width, double screenHeight) {
    if (width >= desktopBreakpoint) {
      return (screenHeight * 0.68).clamp(440.0, 660.0);
    }
    if (width >= tabletBreakpoint) {
      return (screenHeight * 0.54).clamp(380.0, 520.0);
    }
    return (screenHeight * 0.52).clamp(340.0, 460.0);
  }

  static double posterCardWidth(double width) {
    if (width >= desktopBreakpoint) return 188;
    if (width >= tabletBreakpoint) return 164;
    return 134;
  }

  static double landscapeCardWidth(double width) {
    if (width >= desktopBreakpoint) return 296;
    if (width >= tabletBreakpoint) return 254;
    return 220;
  }

  static int gridColumns(double width) {
    if (width >= 1360) return 6;
    if (width >= 1024) return 5;
    if (width >= 768) return 4;
    if (width >= 520) return 3;
    return 2;
  }
}

/// Constrains wide desktop layouts cleanly without squishing mobile viewports.
class MaxContentWidth extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const MaxContentWidth({
    super.key,
    required this.child,
    this.maxWidth = ResponsiveLayout.maxContentWidth,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
