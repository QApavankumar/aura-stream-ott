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
}
