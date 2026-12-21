import '../../models/media_item.dart';

/// Central OTT subscription entitlement & gating helper.
///
/// Free titles stream for everyone on `Mobile Free`.
/// Top Rated (`IMDb >= 8.5` or Top 10), New Releases (`year >= 2025` or NEW/PREMIERE badge),
/// and explicit VIP/Original titles require an active paid plan (`Super` or `Premium 4K`).
class SubscriptionAccess {
  const SubscriptionAccess._();

  static const double topRatedThreshold = 8.5;
  static const int newReleaseYearThreshold = 2025;

  static double? _parseRating(String raw) {
    final match = RegExp(r'\d+(?:\.\d+)?').firstMatch(raw);
    return match != null ? double.tryParse(match.group(0)!) : null;
  }

  static int? _parseYear(String raw) {
    final match = RegExp(r'\d{4}').firstMatch(raw);
    return match != null ? int.tryParse(match.group(0)!) : null;
  }

  static bool requiresSubscription(Movie movie) {
    final badge = (movie.badge ?? '').trim().toUpperCase();

    // Explicit Admin VIP override always locks the title.
    if (movie.isVip) return true;

    // Explicit FREE badge keeps a title free unless marked VIP above.
    if (badge.contains('FREE')) return false;

    // Standard live matches stay accessible unless flagged VIP.
    if (movie.isLiveMatch) return false;

    if (badge.contains('VIP') ||
        badge.contains('PREMIERE') ||
        badge.contains('EXCLUSIVE') ||
        badge.contains('ORIGINAL') ||
        badge.contains('NEW') ||
        badge.contains('RELEASE')) {
      return true;
    }

    if (movie.rank != null && movie.rank! <= 10) return true;

    final rating = _parseRating(movie.rating);
    if (rating != null && rating >= topRatedThreshold) return true;

    final year = _parseYear(movie.year);
    if (year != null && year >= newReleaseYearThreshold) return true;

    return false;
  }

  static bool canWatch(Movie movie, {required bool isVip}) {
    return isVip || !requiresSubscription(movie);
  }

  /// Short label shown on locked movie cards and detail banners.
  static String lockBadgeLabel(Movie movie) {
    if (movie.isVip) return 'VIP';
    final badge = (movie.badge ?? '').trim().toUpperCase();
    if (badge.contains('PREMIERE') || badge.contains('EXCLUSIVE')) return 'VIP';
    if (badge.contains('ORIGINAL')) return 'ORIGINAL';
    final rating = _parseRating(movie.rating);
    if (rating != null && rating >= topRatedThreshold) return 'TOP RATED';
    final year = _parseYear(movie.year);
    if (year != null && year >= newReleaseYearThreshold) return 'NEW';
    return 'VIP';
  }

  /// Human-readable reason explaining why a title requires Super or Premium 4K.
  static String lockReason(Movie movie) {
    if (movie.isVip) return 'Exclusive VIP Release';
    final rating = _parseRating(movie.rating);
    final year = _parseYear(movie.year);
    if (rating != null && rating >= topRatedThreshold) {
      return 'Top Rated (${movie.rating} IMDb)';
    }
    if (year != null && year >= newReleaseYearThreshold) {
      return 'New Release (${movie.year})';
    }
    return 'Included with Super & Premium 4K';
  }

  static String planDisplayName(String planId) {
    final p = planId.trim().toLowerCase();
    if (p == 'premium_4k' || p == 'vip_annual' || p == 'vip') {
      return 'Premium 4K';
    }
    if (p == 'super' || p == 'vip_monthly') {
      return 'Super';
    }
    return 'Mobile Free';
  }

  static bool isPremium4k(String planId) {
    final p = planId.trim().toLowerCase();
    return p == 'premium_4k' || p == 'vip_annual';
  }

  static int planRank(String planId) {
    final p = planId.trim().toLowerCase();
    if (p == 'premium_4k' || p == 'vip_annual' || p == 'vip') return 2;
    if (p == 'super' || p == 'vip_monthly') return 1;
    return 0;
  }

  static int cycleRank(String cycleId) {
    final c = cycleId.trim().toLowerCase();
    if (c == 'annual') return 3;
    if (c == 'quarterly') return 2;
    return 1;
  }

  static String formatExpiryDate(DateTime? dt) {
    if (dt == null) return '';
    return dt.toLocal().toString().split(' ').first;
  }

  /// Evaluates whether a viewer can switch or pay for `(targetPlan, targetCycle)`.
  /// Mirrors backend `validatePlanTransition()` rules:
  ///  - Lower tier cannot be purchased or switched to while current paid plan is active
  ///  - Exact same active tier + cycle cannot be paid again until expiry
  ///  - Shorter billing cycle on same active tier is blocked until expiry
  ///  - Higher tier or longer cycle on same tier is allowed
  static PlanTransitionCheck validateTransition({
    required bool isVip,
    required String currentPlan,
    required String currentCycle,
    required DateTime? expiresAt,
    required String targetPlan,
    required String targetCycle,
  }) {
    final isCurrentlyActive = isVip &&
        (expiresAt == null || expiresAt.isAfter(DateTime.now()));
    final targetRank = planRank(targetPlan);

    if (!isCurrentlyActive) {
      if (targetRank == 0) {
        return const PlanTransitionCheck(
          allowed: false,
          isCurrent: true,
          buttonLabel: 'Current Plan',
        );
      }
      return const PlanTransitionCheck(
        allowed: true,
        isCurrent: false,
        buttonLabel: '',
      );
    }

    final currentRank = planRank(currentPlan);
    final curCycleRank = cycleRank(currentCycle);
    final tgtCycleRank = cycleRank(targetCycle);
    final expiryText = formatExpiryDate(expiresAt);
    final untilSuffix = expiryText.isNotEmpty ? 'until $expiryText' : 'until expiry';

    if (targetRank < currentRank) {
      return PlanTransitionCheck(
        allowed: false,
        isCurrent: false,
        buttonLabel: expiryText.isNotEmpty ? 'Locked Until $expiryText' : 'Downgrade Locked',
        helperMessage:
            'Your ${planDisplayName(currentPlan)} plan is active $untilSuffix. Downgrades are disabled until it expires.',
      );
    }

    if (targetRank == currentRank) {
      if (tgtCycleRank == curCycleRank) {
        return PlanTransitionCheck(
          allowed: false,
          isCurrent: true,
          buttonLabel: expiryText.isNotEmpty ? 'Active Until $expiryText' : 'Current Plan',
        );
      }
      if (tgtCycleRank < curCycleRank) {
        return PlanTransitionCheck(
          allowed: false,
          isCurrent: false,
          buttonLabel: 'Shorter Cycle Locked',
          helperMessage:
              'Available after $expiryText when your current cycle ends.',
        );
      }
      return const PlanTransitionCheck(
        allowed: true,
        isCurrent: false,
        isUpgrade: true,
        buttonLabel: '',
      );
    }

    return const PlanTransitionCheck(
      allowed: true,
      isCurrent: false,
      isUpgrade: true,
      buttonLabel: '',
    );
  }
}

class PlanTransitionCheck {
  final bool allowed;
  final bool isCurrent;
  final bool isUpgrade;
  final String buttonLabel;
  final String? helperMessage;

  const PlanTransitionCheck({
    required this.allowed,
    required this.isCurrent,
    this.isUpgrade = false,
    required this.buttonLabel,
    this.helperMessage,
  });
}
