import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/config/api_config.dart';
import '../core/config/supabase_config.dart';

/// Admin Backend Service for Aura Stream.
/// Handles role verification, analytics RPCs, user/subscription management,
/// full CRUD for movies/seasons/episodes/live_channels/live_programs,
/// and direct uploads to the Supabase Storage `media` bucket.
class SupabaseAdminService {
  static final SupabaseAdminService _instance =
      SupabaseAdminService._internal();
  factory SupabaseAdminService() => _instance;
  SupabaseAdminService._internal();

  static const String mediaBucket = 'media';

  SupabaseClient? get _client {
    if (!SupabaseConfig.isConfigured) return null;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  bool get isReady => _client != null;

  /// Checks whether the currently signed-in user has `role = 'admin'`
  /// in `public.user_roles` via the `is_admin()` RPC.
  Future<bool> isAdmin() async {
    if (_client == null || _client!.auth.currentUser == null) return false;
    try {
      final result = await _client!.rpc('is_admin');
      return result == true;
    } catch (e) {
      debugPrint('SupabaseAdminService.isAdmin error: $e');
      return false;
    }
  }

  // =========================================================================
  // 1. OVERVIEW & ANALYTICS RPCs
  // =========================================================================

  Future<Map<String, dynamic>> fetchOverviewStats() async {
    if (_client == null) return {};
    try {
      final res = await _client!.rpc('admin_get_overview');
      if (res is Map<String, dynamic>) return res;
      if (res is Map) return Map<String, dynamic>.from(res);
      return {};
    } catch (e) {
      debugPrint('fetchOverviewStats error: $e');
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> fetchRecentWatchActivity() async {
    if (_client == null) return [];
    try {
      final res = await _client!.rpc('admin_get_recent_activity');
      if (res is List) {
        return res
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      return [];
    } catch (e) {
      debugPrint('fetchRecentWatchActivity error: $e');
      return [];
    }
  }

  // =========================================================================
  // 2. USERS, ROLES & VIP SUBSCRIPTIONS
  // =========================================================================

  Future<List<Map<String, dynamic>>> fetchUsersOverview() async {
    if (_client == null) return [];
    try {
      final res = await _client!.rpc('admin_get_users_overview');
      if (res is List) {
        return res
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      return [];
    } catch (e) {
      debugPrint('fetchUsersOverview error: $e');
      rethrow;
    }
  }

  Future<void> setUserRole(String userId, String role) async {
    if (_client == null) return;
    await _client!.rpc('admin_set_user_role', params: {
      'target_user_id': userId,
      'new_role': role,
    });
  }

  Future<void> setUserSubscription({
    required String userId,
    required String plan,
    required String status,
    int daysValid = 30,
  }) async {
    if (_client == null) return;
    await _client!.rpc('admin_set_user_subscription', params: {
      'target_user_id': userId,
      'new_plan': plan,
      'new_status': status,
      'days_valid': daysValid,
    });
  }

  Future<void> setUserAccountStatus({
    required String userId,
    required String source,
    required String status,
  }) async {
    if (_client == null) return;
    await _client!.rpc('admin_set_user_account_status', params: {
      'target_user_id': userId,
      'source_type': source,
      'new_status': status,
    });
  }

  // =========================================================================
  // 3. SUPABASE STORAGE (`media` BUCKET)
  // =========================================================================

  /// Uploads raw bytes to `media/<folder>/<timestamp>_<sanitizedFileName>`
  /// and returns the public URL.
  Future<String> uploadToMediaBucket({
    required String folder,
    required String fileName,
    required Uint8List bytes,
    required String contentType,
  }) async {
    if (_client == null) {
      throw Exception('Supabase is not configured.');
    }

    final cleanName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final objectPath =
        '$folder/${DateTime.now().millisecondsSinceEpoch}_$cleanName';

    await _client!.storage.from(mediaBucket).uploadBinary(
          objectPath,
          bytes,
          fileOptions: FileOptions(
            contentType: contentType,
            upsert: true,
          ),
        );

    return _client!.storage.from(mediaBucket).getPublicUrl(objectPath);
  }

  Future<List<FileObject>> listMediaBucketFiles(String folder) async {
    if (_client == null) return [];
    try {
      final files = await _client!.storage.from(mediaBucket).list(
            path: folder,
            searchOptions: const SearchOptions(
              limit: 200,
              sortBy: SortBy(column: 'created_at', order: 'desc'),
            ),
          );
      return files
          .where((f) => f.name.isNotEmpty && f.name != '.emptyFolderPlaceholder')
          .toList();
    } catch (e) {
      debugPrint('listMediaBucketFiles($folder) error: $e');
      return [];
    }
  }

  String getMediaPublicUrl(String folder, String fileName) {
    if (_client == null) return '';
    return _client!.storage
        .from(mediaBucket)
        .getPublicUrl('$folder/$fileName');
  }

  Future<void> deleteMediaBucketFile(String folder, String fileName) async {
    if (_client == null) return;
    await _client!.storage
        .from(mediaBucket)
        .remove(['$folder/$fileName']);
  }

  /// Replaces an existing object at the exact same path, preserving its public URL.
  Future<String> replaceMediaBucketFile({
    required String folder,
    required String existingFileName,
    required Uint8List bytes,
    required String contentType,
  }) async {
    if (_client == null) {
      throw Exception('Supabase is not configured.');
    }
    final objectPath = '$folder/$existingFileName';
    await _client!.storage.from(mediaBucket).uploadBinary(
          objectPath,
          bytes,
          fileOptions: FileOptions(
            contentType: contentType,
            upsert: true,
          ),
        );
    return _client!.storage.from(mediaBucket).getPublicUrl(objectPath);
  }

  // =========================================================================
  // 4. MOVIES & HERO CAROUSEL CRUD
  // =========================================================================

  Future<List<Map<String, dynamic>>> fetchAllMovies() async {
    if (_client == null) return [];
    final data = await _client!
        .from('movies')
        .select()
        .order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(data);
  }

  Future<void> upsertMovie(Map<String, dynamic> movieData) async {
    if (_client == null) return;
    await _client!.from('movies').upsert(movieData);
  }

  Future<void> deleteMovie(String id) async {
    if (_client == null) return;
    await _client!.from('movies').delete().eq('id', id);
  }

  Future<void> toggleMovieFlag(String id, String field, bool value) async {
    if (_client == null) return;
    await _client!.from('movies').update({field: value}).eq('id', id);
  }

  // =========================================================================
  // 5. SEASONS & EPISODES CRUD
  // =========================================================================

  Future<List<Map<String, dynamic>>> fetchSeasonsWithEpisodes(
      String movieId) async {
    if (_client == null) return [];
    final data = await _client!
        .from('seasons')
        .select('*, episodes(*)')
        .eq('movie_id', movieId)
        .order('season_number', ascending: true);
    final seasons = List<Map<String, dynamic>>.from(data);
    for (final s in seasons) {
      final eps = (s['episodes'] as List?) ?? [];
      eps.sort((a, b) =>
          ((a['episode_number'] ?? 0) as int)
              .compareTo((b['episode_number'] ?? 0) as int));
    }
    return seasons;
  }

  Future<void> createSeason({
    required String movieId,
    required int seasonNumber,
    required String seasonTitle,
  }) async {
    if (_client == null) return;
    await _client!.from('seasons').insert({
      'movie_id': movieId,
      'season_number': seasonNumber,
      'season_title': seasonTitle,
    });
  }

  Future<void> deleteSeason(String seasonId) async {
    if (_client == null) return;
    await _client!.from('seasons').delete().eq('id', seasonId);
  }

  Future<void> upsertEpisode(Map<String, dynamic> episodeData) async {
    if (_client == null) return;
    await _client!.from('episodes').upsert(episodeData);
  }

  Future<void> deleteEpisode(String episodeId) async {
    if (_client == null) return;
    await _client!.from('episodes').delete().eq('id', episodeId);
  }

  // =========================================================================
  // 6. LIVE TV CHANNELS & EPG PROGRAMS CRUD
  // =========================================================================

  Future<List<Map<String, dynamic>>> fetchAllChannelsWithPrograms() async {
    if (_client == null) return [];
    final data = await _client!
        .from('live_channels')
        .select('*, live_programs(*)')
        .order('number', ascending: true);
    return List<Map<String, dynamic>>.from(data);
  }

  Future<void> upsertChannel(Map<String, dynamic> channelData) async {
    if (_client == null) return;
    await _client!.from('live_channels').upsert(channelData);
  }

  Future<void> deleteChannel(String channelId) async {
    if (_client == null) return;
    await _client!.from('live_channels').delete().eq('id', channelId);
  }

  Future<void> upsertProgram(Map<String, dynamic> programData) async {
    if (_client == null) return;
    await _client!.from('live_programs').upsert(programData);
  }

  Future<void> deleteProgram(String programId) async {
    if (_client == null) return;
    await _client!.from('live_programs').delete().eq('id', programId);
  }

  // =========================================================================
  // 7. PLATFORM SETTINGS (`app_settings`)
  // =========================================================================

  Future<Map<String, dynamic>> fetchHomepageSettings() async {
    if (_client == null) return {};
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
      debugPrint('fetchHomepageSettings error: $e');
      return {};
    }
  }

  Future<void> saveHomepageSettings(Map<String, dynamic> settings) async {
    if (_client == null) return;
    await _client!.from('app_settings').upsert({
      'key': 'homepage_config',
      'value': settings,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  // =========================================================================
  // 8. ADMIN REVENUE, ALL PAYMENTS & RAZORPAY REFUNDS (via Node.js Backend)
  // =========================================================================

  String _requireAdminAccessToken() {
    final token = _client?.auth.currentSession?.accessToken;
    if (token == null || token.isEmpty) {
      throw Exception('Admin session expired. Please sign in again.');
    }
    return token;
  }

  String get _backendBaseUrl =>
      ApiConfig.authBaseUrl.replaceAll(RegExp(r'/$'), '');

  Future<Map<String, dynamic>> fetchAdminRevenueTransactions({
    String status = 'all',
    String search = '',
  }) async {
    final token = _requireAdminAccessToken();
    final uri = Uri.parse('$_backendBaseUrl/api/payments/admin/transactions')
        .replace(queryParameters: {
      'status': status,
      if (search.trim().isNotEmpty) 'search': search.trim(),
    });

    final response = await http.get(
      uri,
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      },
    ).timeout(const Duration(seconds: 45));

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 400 || decoded['success'] == false) {
      throw Exception(
        decoded['message']?.toString() ?? 'Failed to load revenue records.',
      );
    }
    return Map<String, dynamic>.from(decoded['data'] as Map);
  }

  Future<Map<String, dynamic>> issueAdminRefund({
    required String transactionId,
    String? reason,
    bool revokeSubscription = true,
  }) async {
    final token = _requireAdminAccessToken();
    final uri = Uri.parse('$_backendBaseUrl/api/payments/admin/refund');

    final response = await http
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'transactionId': transactionId,
            if (reason != null && reason.trim().isNotEmpty)
              'reason': reason.trim(),
            'revokeSubscription': revokeSubscription,
          }),
        )
        .timeout(const Duration(seconds: 45));

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 400 || decoded['success'] == false) {
      throw Exception(
        decoded['message']?.toString() ?? 'Refund request failed.',
      );
    }
    return decoded;
  }

  // =========================================================================
  // 9. MUX VIDEO CLOUD (DIRECT UPLOAD, STATUS POLLING & ASSET CLEANUP)
  // =========================================================================

  Future<Map<String, dynamic>> createMuxDirectUpload({
    required String targetType,
    String? targetId,
  }) async {
    final token = _requireAdminAccessToken();
    final uri = Uri.parse('$_backendBaseUrl/api/video/mux/direct-upload');
    final response = await http
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'targetType': targetType,
            if (targetId != null && targetId.trim().isNotEmpty)
              'targetId': targetId.trim(),
          }),
        )
        .timeout(const Duration(seconds: 45));

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 400 || decoded['success'] == false) {
      throw Exception(
        decoded['message']?.toString() ?? 'Could not create Mux upload URL.',
      );
    }
    return Map<String, dynamic>.from(decoded['data'] as Map);
  }

  Future<Map<String, dynamic>> fetchMuxUploadStatus({
    required String uploadId,
    String? targetType,
    String? targetId,
  }) async {
    final token = _requireAdminAccessToken();
    final uri = Uri.parse('$_backendBaseUrl/api/video/mux/status/$uploadId')
        .replace(queryParameters: {
      if (targetType != null && targetType.isNotEmpty) 'targetType': targetType,
      if (targetId != null && targetId.isNotEmpty) 'targetId': targetId,
    });

    final response = await http.get(
      uri,
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      },
    ).timeout(const Duration(seconds: 45));

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 400 || decoded['success'] == false) {
      throw Exception(
        decoded['message']?.toString() ?? 'Unable to check Mux status.',
      );
    }
    return Map<String, dynamic>.from(decoded['data'] as Map);
  }

  Future<void> deleteMuxAsset(String assetId) async {
    final token = _requireAdminAccessToken();
    final uri = Uri.parse('$_backendBaseUrl/api/video/mux/asset/$assetId');
    final response = await http.delete(
      uri,
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      },
    ).timeout(const Duration(seconds: 45));

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 400 || decoded['success'] == false) {
      throw Exception(
        decoded['message']?.toString() ?? 'Failed to delete Mux asset.',
      );
    }
  }
}
