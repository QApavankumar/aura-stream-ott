import '../../models/live_tv_channel.dart';
import '../../models/media_item.dart';
import '../../models/user_profile.dart';

/// Shared profile-based maturity & Kids Mode filtering helper across Home,
/// Search, Details recommendations, Library, and Live TV.
class ContentFilter {
  ContentFilter._();

  static int _movieAgeTier(Movie movie) {
    final raw = movie.maturityRating.toUpperCase().trim();
    if (raw.contains('18') ||
        raw.contains('TV-MA') ||
        raw.contains('NC-17') ||
        raw.contains('ADULT') ||
        raw == 'R' ||
        raw == 'A') {
      return 18;
    }
    if (raw.contains('16') || raw.contains('TV-14')) {
      return 16;
    }
    if (raw.contains('13') || raw.contains('PG-13') || raw.contains('12')) {
      return 13;
    }
    if (raw.contains('7') || raw == 'PG') {
      return 7;
    }
    if (raw.contains('ALL') || raw == 'G' || raw == 'U') {
      return 0;
    }
    // Neutral / unlabelled items are safe unless explicitly adult-rated
    return 7;
  }

  static int _profileMaxAgeTier(UserProfile profile) {
    if (profile.isKids) return 7;
    final raw = profile.contentRating.toUpperCase();
    if (raw.contains('ALL ACCESS') || raw.contains('4K ULTRA') || raw.contains('18+')) {
      return 99;
    }
    if (raw.contains('ALL (G)') || raw.contains('KIDS')) {
      return 7;
    }
    if (raw.contains('7+')) return 7;
    if (raw.contains('13+') || raw.contains('PG-13')) return 13;
    if (raw.contains('16+') || raw.contains('TV-14')) return 16;
    return 99;
  }

  static bool isAllowedForProfile(Movie movie, UserProfile? profile) {
    if (profile == null) return true;
    final maxTier = _profileMaxAgeTier(profile);
    if (maxTier >= 99) return true;

    final movieTier = _movieAgeTier(movie);
    if (profile.isKids) {
      if (movieTier > 7) return false;
      final hasAdultTag = movie.genres.any((g) {
        final low = g.toLowerCase();
        return low.contains('horror') ||
            low.contains('crime') ||
            low.contains('erotic') ||
            low.contains('adult');
      });
      return !hasAdultTag;
    }

    return movieTier <= maxTier;
  }

  static List<Movie> filterMovies(List<Movie> movies, UserProfile? profile) {
    if (profile == null) return movies;
    return movies.where((m) => isAllowedForProfile(m, profile)).toList();
  }

  static bool isLiveChannelAllowed(LiveChannel channel, UserProfile? profile) {
    if (profile == null || !profile.isKids) return true;
    final text =
        '${channel.category} ${channel.name} ${channel.currentProgram?.title ?? ''}'
            .toLowerCase();
    if (text.contains('18+') ||
        text.contains('adult') ||
        text.contains('crime') ||
        text.contains('horror')) {
      return false;
    }
    return true;
  }
}
