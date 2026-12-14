import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/live_tv_channel.dart';
import '../models/media_item.dart';
import '../widgets/feed/modern_hero_banner.dart';
import '../widgets/feed/live_match_card.dart';
import '../widgets/feed/popular_4k_card.dart';
import 'auth_api_service.dart';
import 'supabase_service.dart';

class SupabaseMediaService {
  final SupabaseService _service = SupabaseService.instance;
  final AuthApiService _apiService = AuthApiService();

  SupabaseClient? get _client => _service.client;

  bool get isReady => _service.isReady && _client != null;

  Future<bool> get _useNodeApi async => _apiService.hasNodeSession();

  /// Fetch homepage curation flags from `public.app_settings`.
  Future<Map<String, dynamic>> fetchHomepageConfig() async {
    if (!isReady) return {};
    try {
      final row = await _client!
          .from('app_settings')
          .select('value')
          .eq('key', 'homepage_config')
          .maybeSingle();
      if (row != null && row['value'] is Map) {
        return Map<String, dynamic>.from(row['value'] as Map);
      }
      return {};
    } catch (e) {
      debugPrint('[SupabaseMediaService] fetchHomepageConfig error: $e');
      return {};
    }
  }

  /// Stream changes to the movies table for real-time live synchronization.
  Stream<List<Map<String, dynamic>>>? watchMovies() {
    if (!isReady) return null;
    try {
      return _client!.from('movies').stream(primaryKey: ['id']);
    } catch (e) {
      debugPrint('[SupabaseMediaService] watchMovies error: $e');
      return null;
    }
  }

  /// Fetch paginated published movies sorted by display_priority ASC, created_at DESC.
  Future<List<Movie>> fetchMovies({int limit = 60, int offset = 0}) async {
    if (!isReady) return [];

    try {
      final response = await _client!
          .from('movies')
          .select()
          .order('created_at', ascending: false)
          .range(offset, offset + limit - 1);
      final List<dynamic> data = response as List<dynamic>;
      final list = data
          .where((json) => (json as Map)['is_published'] != false)
          .map((json) => _mapJsonToMovie(json as Map<String, dynamic>))
          .toList();
      list.sort((a, b) => a.displayPriority.compareTo(b.displayPriority));
      return list;
    } catch (e) {
      debugPrint('[SupabaseMediaService] fetchMovies error: $e');
      return [];
    }
  }

  /// Fetch hero movies as full [Movie] models (supporting responsive artwork fallback).
  Future<List<Movie>> fetchHeroMovies({int limit = 6}) async {
    if (!isReady) return [];

    try {
      var response = await _client!
          .from('movies')
          .select()
          .eq('is_hero', true)
          .order('created_at', ascending: false)
          .limit(limit);

      List<dynamic> data = response as List<dynamic>;
      if (data.isEmpty) {
        data = await _client!
            .from('movies')
            .select()
            .order('created_at', ascending: false)
            .limit(limit) as List<dynamic>;
      }
      final list = data
          .where((json) => (json as Map)['is_published'] != false)
          .map((json) => _mapJsonToMovie(json as Map<String, dynamic>))
          .toList();
      list.sort((a, b) => a.displayPriority.compareTo(b.displayPriority));
      return list;
    } catch (e) {
      debugPrint('[SupabaseMediaService] fetchHeroMovies error: $e');
      return [];
    }
  }

  /// Fetch a single movie by ID from Supabase.
  Future<Movie?> fetchMovieById(String id) async {
    if (!isReady) return null;

    try {
      final response = await _client!
          .from('movies')
          .select()
          .eq('id', id)
          .maybeSingle();
      if (response == null) return null;
      return _mapJsonToMovie(response);
    } catch (e) {
      debugPrint('[SupabaseMediaService] fetchMovieById error: $e');
      return null;
    }
  }

  /// Fetch dynamic Hero items for the Top Hero Banner from Supabase.
  Future<List<ModernHeroItem>> fetchHeroItems() async {
    if (!isReady) return [];

    try {
      var response = await _client!
          .from('movies')
          .select()
          .eq('is_hero', true)
          .order('created_at', ascending: false);

      List<dynamic> data = response;
      // If no movies explicitly flagged is_hero, grab first available titles
      if (data.isEmpty) {
        response = await _client!
            .from('movies')
            .select()
            .order('created_at', ascending: false)
            .limit(3);
        data = response;
      }

      if (data.isEmpty) return [];

      return data.map((json) {
        return ModernHeroItem(
          id: json['id'] as String? ?? 'hero',
          title: json['title'] as String? ?? 'Untitled',
          subtitle: json['synopsis'] as String? ?? '',
          badgeText: json['badge'] as String? ?? 'LIVE PREMIERE',
          formatInfo: '4K Ultra HD • Dolby Atmos',
          imageUrl: json['backdrop_url'] as String? ?? json['poster_url'] as String? ?? '',
          videoUrl: _resolveStreamUrl(json),
        );
      }).toList();
    } catch (e) {
      debugPrint('[SupabaseMediaService] fetchHeroItems error: $e');
      return [];
    }
  }

  /// Fetch Rail 1: Live Channels & Matches from Supabase.
  Future<List<LiveMatchItem>> fetchLiveMatches() async {
    if (!isReady) return [];

    try {
      final response = await _client!
          .from('movies')
          .select()
          .eq('is_live_match', true)
          .order('created_at', ascending: false);

      final List<dynamic> data = response as List<dynamic>;
      if (data.isEmpty) return [];

      return data.map((json) {
        final title = json['title'] as String? ?? 'Live Match';
        final isRed = title.toLowerCase().contains('premier') || title.toLowerCase().contains('finals');

        return LiveMatchItem(
          id: json['id'] as String? ?? 'match',
          title: title,
          subtitle: json['synopsis'] as String? ?? 'Live Broadcast',
          imageUrl: json['backdrop_url'] as String? ?? json['poster_url'] as String? ?? '',
          isRedBadge: isRed,
          statusText: 'LIVE',
          channel: 'Aura Sport 4K',
          videoUrl: _resolveStreamUrl(json),
        );
      }).toList();
    } catch (e) {
      debugPrint('[SupabaseMediaService] fetchLiveMatches error: $e');
      return [];
    }
  }

  /// Fetch Rail 2: Popular in 4K UHD from Supabase.
  Future<List<Popular4kItem>> fetchPopular4k() async {
    if (!isReady) return [];

    try {
      var response = await _client!
          .from('movies')
          .select()
          .eq('is_popular_4k', true)
          .order('rating', ascending: false);

      List<dynamic> data = response;
      // Fallback: If no movies are flagged is_popular_4k, return any movies in catalog
      if (data.isEmpty) {
        response = await _client!
            .from('movies')
            .select()
            .order('created_at', ascending: false)
            .limit(10);
        data = response;
      }

      if (data.isEmpty) return [];

      return data.map((json) {
        return Popular4kItem(
          id: json['id'] as String? ?? 'pop',
          title: json['title'] as String? ?? 'Untitled',
          subtitle: json['synopsis'] as String? ?? '4K Ultra HD',
          tag: json['badge'] as String? ?? '4K HDR',
          imageUrl: json['poster_url'] as String? ?? json['backdrop_url'] as String? ?? '',
          rating: json['rating'] as String? ?? '9.5',
          year: json['year'] as String? ?? '2026',
          videoUrl: _resolveStreamUrl(json),
        );
      }).toList();
    } catch (e) {
      debugPrint('[SupabaseMediaService] fetchPopular4k error: $e');
      return [];
    }
  }

  /// Fetch Top 10 movies ordered by rating.
  Future<List<Movie>> fetchTop10() async {
    if (!isReady) return [];

    try {
      final response = await _client!
          .from('movies')
          .select()
          .order('rating', ascending: false)
          .limit(10);

      final List<dynamic> data = response as List<dynamic>;
      return data.asMap().entries.map((entry) {
        final index = entry.key;
        final json = entry.value as Map<String, dynamic>;
        return _mapJsonToMovie(json, rank: index + 1);
      }).toList();
    } catch (e) {
      debugPrint('[SupabaseMediaService] fetchTop10 error: $e');
      return [];
    }
  }

  /// Filter movies by genre from Supabase.
  Future<List<Movie>> fetchMoviesByGenre(String genre) async {
    if (!isReady) return [];

    try {
      final response = await _client!
          .from('movies')
          .select()
          .contains('genres', [genre]);

      final List<dynamic> data = response as List<dynamic>;
      return data.map((json) => _mapJsonToMovie(json)).toList();
    } catch (e) {
      debugPrint('[SupabaseMediaService] fetchMoviesByGenre error: $e');
      return [];
    }
  }

  /// Check if a movie is bookmarked in My List.
  Future<bool> isMovieInWatchlist({
    required String profileId,
    required String movieId,
  }) async {
    try {
      if (await _useNodeApi) {
        final list = await _apiService.getViewerWatchlist(profileId);
        return list.any((m) => m['id']?.toString() == movieId);
      }
      if (!isReady) return false;
      final response = await _client!
          .from('watchlist')
          .select('id')
          .eq('profile_id', profileId)
          .eq('movie_id', movieId)
          .maybeSingle();

      return response != null;
    } catch (e) {
      debugPrint('[SupabaseMediaService] isMovieInWatchlist error: $e');
      return false;
    }
  }

  /// Toggle a movie in My List (inserts if not present, deletes if present).
  Future<bool> toggleWatchlist({
    required String profileId,
    required String movieId,
  }) async {
    try {
      if (await _useNodeApi) {
        return await _apiService.toggleViewerWatchlist(profileId, movieId);
      }
      if (!isReady) return false;
      final userId = _client!.auth.currentUser?.id;
      final isSaved = await isMovieInWatchlist(
        profileId: profileId,
        movieId: movieId,
      );

      if (isSaved) {
        await _client!
            .from('watchlist')
            .delete()
            .eq('profile_id', profileId)
            .eq('movie_id', movieId);
        return false; // Removed
      } else {
        await _client!.from('watchlist').insert({
          'user_id': userId,
          'profile_id': profileId,
          'movie_id': movieId,
        });
        return true; // Added
      }
    } catch (e) {
      debugPrint('[SupabaseMediaService] toggleWatchlist error: $e');
      return false;
    }
  }

  /// Save playback progress for cross-device "Continue Watching".
  Future<void> saveWatchProgress({
    required String profileId,
    required String movieId,
    required double progress,
    required String remainingTime,
    int? seasonNumber,
    int? episodeNumber,
  }) async {
    try {
      if (await _useNodeApi) {
        await _apiService.upsertViewerWatchHistory(
          profileId: profileId,
          movieId: movieId,
          progress: progress,
          remainingTime: remainingTime,
          seasonNumber: seasonNumber,
          episodeNumber: episodeNumber,
        );
        return;
      }
      if (!isReady) return;
      final userId = _client!.auth.currentUser?.id;
      await _client!.from('watch_history').upsert({
        'user_id': userId,
        'profile_id': profileId,
        'movie_id': movieId,
        'progress': progress,
        'remaining_time': remainingTime,
        if (seasonNumber != null) 'season_number': seasonNumber,
        if (episodeNumber != null) 'episode_number': episodeNumber,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'profile_id,movie_id');
    } catch (e) {
      debugPrint('[SupabaseMediaService] saveWatchProgress error: $e');
    }
  }

  /// Fetch all "Continue Watching" items for the active profile.
  Future<List<Movie>> fetchContinueWatching({required String profileId}) async {
    try {
      if (await _useNodeApi) {
        final items = await _apiService.getViewerWatchHistory(profileId);
        return items
            .map((json) => _mapJsonToMovie(
                  json,
                  progress: (json['progress'] as num?)?.toDouble(),
                  remainingTime: json['remaining_time'] as String?,
                ))
            .toList();
      }
      if (!isReady) return [];

      final response = await _client!
          .from('watch_history')
          .select('progress, remaining_time, movies(*)')
          .eq('profile_id', profileId)
          .order('updated_at', ascending: false);

      final List<dynamic> data = response as List<dynamic>;
      final List<Movie> list = [];

      for (final item in data) {
        final movieData = item['movies'] as Map<String, dynamic>?;
        if (movieData != null) {
          final movie = _mapJsonToMovie(
            movieData,
            progress: (item['progress'] as num?)?.toDouble(),
            remainingTime: item['remaining_time'] as String?,
          );
          list.add(movie);
        }
      }

      return list;
    } catch (e) {
      debugPrint('[SupabaseMediaService] fetchContinueWatching error: $e');
      return [];
    }
  }

  /// Remove a single item from Continue Watching (`watch_history`).
  Future<void> removeFromContinueWatching({
    required String profileId,
    required String movieId,
  }) async {
    try {
      if (await _useNodeApi) {
        await _apiService.deleteViewerWatchHistory(profileId, movieId);
        return;
      }
      if (!isReady) return;
      await _client!
          .from('watch_history')
          .delete()
          .eq('profile_id', profileId)
          .eq('movie_id', movieId);
    } catch (e) {
      debugPrint('[SupabaseMediaService] removeFromContinueWatching error: $e');
    }
  }

  /// Fetch saved Watchlist movies for the active profile.
  Future<List<Movie>> fetchWatchlist({required String profileId}) async {
    try {
      if (await _useNodeApi) {
        final items = await _apiService.getViewerWatchlist(profileId);
        return items.map((json) => _mapJsonToMovie(json)).toList();
      }
      if (!isReady) return [];
      final response = await _client!
          .from('watchlist')
          .select('added_at, movies(*)')
          .eq('profile_id', profileId)
          .order('added_at', ascending: false);

      final List<dynamic> data = response as List<dynamic>;
      final List<Movie> list = [];
      for (final item in data) {
        final movieData = item['movies'] as Map<String, dynamic>?;
        if (movieData != null) {
          list.add(_mapJsonToMovie(movieData));
        }
      }
      return list;
    } catch (e) {
      debugPrint('[SupabaseMediaService] fetchWatchlist error: $e');
      return [];
    }
  }

  /// Fetch saved playback progress fraction (0.0..1.0) for resume support.
  Future<double?> fetchWatchProgress({
    required String profileId,
    required String movieId,
  }) async {
    final state =
        await fetchWatchState(profileId: profileId, movieId: movieId);
    return state?.progress;
  }

  /// Fetch full saved playback state (`progress`, `seasonNumber`, `episodeNumber`).
  Future<({double progress, int? seasonNumber, int? episodeNumber})?>
      fetchWatchState({
    required String profileId,
    required String movieId,
  }) async {
    try {
      if (await _useNodeApi) {
        final history = await _apiService.getViewerWatchHistory(profileId);
        final match = history.where((h) => h['id']?.toString() == movieId);
        if (match.isNotEmpty) {
          final row = match.first;
          return (
            progress: (row['progress'] as num?)?.toDouble() ?? 0.0,
            seasonNumber: (row['season_number'] as num?)?.toInt(),
            episodeNumber: (row['episode_number'] as num?)?.toInt(),
          );
        }
        return null;
      }
      if (!isReady) return null;
      final row = await _client!
          .from('watch_history')
          .select('progress, season_number, episode_number')
          .eq('profile_id', profileId)
          .eq('movie_id', movieId)
          .maybeSingle();
      if (row == null) return null;
      return (
        progress: (row['progress'] as num?)?.toDouble() ?? 0.0,
        seasonNumber: (row['season_number'] as num?)?.toInt(),
        episodeNumber: (row['episode_number'] as num?)?.toInt(),
      );
    } catch (_) {
      return null;
    }
  }

  /// Fetch seasons and episodes for a series/movie from Supabase.
  Future<List<Season>> fetchSeasonsWithEpisodes(String movieId) async {
    if (!isReady) return [];

    try {
      final response = await _client!
          .from('seasons')
          .select('*, episodes(*)')
          .eq('movie_id', movieId)
          .order('season_number', ascending: true);

      final List<dynamic> data = response as List<dynamic>;
      return data.map((s) {
        final rawEpisodes = (s['episodes'] as List<dynamic>?) ?? [];
        rawEpisodes.sort((a, b) => ((a['episode_number'] as int?) ?? 0)
            .compareTo((b['episode_number'] as int?) ?? 0));

        final episodes = rawEpisodes.map((ep) {
          return Episode(
            episodeNumber: ep['episode_number'] as int? ?? 1,
            title: ep['title'] as String? ?? 'Episode',
            duration: ep['duration'] as String? ?? '45m',
            synopsis: ep['synopsis'] as String? ?? '',
            thumbnailUrl: ep['thumbnail_url'] as String? ?? '',
            videoUrl: _resolveStreamUrl(ep as Map<String, dynamic>),
          );
        }).toList();

        return Season(
          seasonNumber: s['season_number'] as int? ?? 1,
          seasonTitle: s['season_title'] as String? ?? 'Season 1',
          episodes: episodes,
        );
      }).toList();
    } catch (e) {
      debugPrint('[SupabaseMediaService] fetchSeasonsWithEpisodes error: $e');
      return [];
    }
  }

  /// Fetch Live TV channels and their scheduled programs from Supabase.
  Future<List<LiveChannel>> fetchLiveChannelsWithPrograms() async {
    if (!isReady) return [];

    try {
      final response = await _client!
          .from('live_channels')
          .select('*, live_programs(*)')
          .order('number', ascending: true);

      final List<dynamic> data = response as List<dynamic>;
      return data.map((ch) {
        final rawProgs = (ch['live_programs'] as List<dynamic>?) ?? [];
        final schedule = rawProgs.map((p) {
          return LiveProgram(
            id: p['id'] as String? ?? '',
            title: p['title'] as String? ?? 'Program',
            description: p['description'] as String? ?? '',
            startTime: p['start_time'] as String? ?? '12:00 PM',
            endTime: p['end_time'] as String? ?? '01:00 PM',
            progress: (p['progress'] as num?)?.toDouble() ?? 0.0,
            isLiveNow: p['is_live_now'] as bool? ?? false,
            category: p['category'] as String? ?? (ch['category'] as String? ?? ''),
            resolution: p['resolution'] as String? ?? '4K UHD',
          );
        }).toList();

        final hex = (ch['theme_color_hex'] as String? ?? '#FFFFFF').replaceFirst('#', '');
        final parsedColor = hex.length == 6
            ? Color(int.parse('FF$hex', radix: 16))
            : Colors.white;

        return LiveChannel(
          id: ch['id'] as String? ?? '',
          number: ch['number']?.toString() ?? '101',
          name: ch['name'] as String? ?? 'Channel',
          category: ch['category'] as String? ?? 'Live',
          logoUrl: ch['logo_url'] as String? ?? '',
          streamUrl: ch['stream_url'] as String? ?? '',
          currentViewers: ch['current_viewers']?.toString() ?? '0',
          themeColor: parsedColor,
          isActive: ch['is_active'] != false,
          schedule: schedule,
        );
      }).where((c) => c.isActive).toList();
    } catch (e) {
      debugPrint('[SupabaseMediaService] fetchLiveChannelsWithPrograms error: $e');
      return [];
    }
  }

  String? _resolveStreamUrl(Map<String, dynamic> json) {
    final v = json['video_url'] as String?;
    if (v != null && v.trim().isNotEmpty) return v.trim();
    final s = json['stream_url'] as String?;
    if (s != null && s.trim().isNotEmpty) return s.trim();
    return null;
  }

  Movie _mapJsonToMovie(
    Map<String, dynamic> json, {
    double? progress,
    String? remainingTime,
    int? rank,
  }) {
    List<String> parsedGenres = [];
    if (json['genres'] is List) {
      parsedGenres = (json['genres'] as List).map((g) => g.toString()).toList();
    }

    List<CastMember> parsedCast = [];
    final rawCast = json['cast_crew'] ?? json['cast'];
    if (rawCast is List) {
      parsedCast = rawCast
          .whereType<Map>()
          .map((c) => CastMember.fromJson(Map<String, dynamic>.from(c)))
          .toList();
    }

    return Movie(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? 'Untitled',
      synopsis: json['synopsis'] as String? ?? '',
      backdropUrl: json['backdrop_url'] as String? ?? '',
      posterUrl: json['poster_url'] as String? ?? '',
      tabletHeroUrl: json['tablet_hero_url'] as String?,
      mobileHeroUrl: json['mobile_hero_url'] as String? ??
          json['mobile_poster_url'] as String?,
      trailerThumbnailUrl: json['trailer_thumbnail_url'] as String?,
      genres: parsedGenres,
      rating: json['rating']?.toString() ?? '9.0',
      year: json['year']?.toString() ?? '2026',
      maturityRating: json['maturity_rating'] as String? ?? '16+',
      duration: json['duration'] as String? ?? '2h 15m',
      badge: json['badge'] as String?,
      videoUrl: _resolveStreamUrl(json),
      trailerUrl: json['trailer_url'] as String?,
      isHero: json['is_hero'] == true,
      isPopular4k: json['is_popular_4k'] == true,
      isLiveMatch: json['is_live_match'] == true,
      isVip: json['is_vip'] == true,
      isFeatured: json['is_featured'] == true,
      displayPriority: (json['display_priority'] as num?)?.toInt() ?? 100,
      cast: parsedCast,
      rank: rank,
      progress: progress,
      remainingTime: remainingTime,
    );
  }
}
