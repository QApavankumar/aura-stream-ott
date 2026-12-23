import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/config/api_config.dart';
import 'secure_token_storage.dart';

class AuthApiException implements Exception {
  final int statusCode;
  final String? code;
  final String message;
  final int? retryAfterSeconds;

  AuthApiException({
    required this.statusCode,
    required this.message,
    this.code,
    this.retryAfterSeconds,
  });

  @override
  String toString() => message;
}

class AuthApiService {
  final SecureTokenStorage _storage;
  final http.Client _client;

  AuthApiService({
    SecureTokenStorage? storage,
    http.Client? client,
  })  : _storage = storage ?? SecureTokenStorage(),
        _client = client ?? http.Client();

  String get _baseUrl => ApiConfig.authBaseUrl.replaceAll(RegExp(r'/$'), '');
  static const Duration _requestTimeout = Duration(seconds: 45);

  /// Fires a silent health ping so sleeping cloud backends (e.g. Render Free)
  /// begin waking up while the user fills out auth forms.
  Future<void> warmUpServer() async {
    try {
      final uri = Uri.parse('$_baseUrl/health');
      await _client.get(uri).timeout(_requestTimeout);
    } catch (_) {}
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool requiresAuth = false,
    bool allowRefreshRetry = true,
  }) async {
    final uri = Uri.parse('$_baseUrl$path');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };

    if (requiresAuth) {
      final access = await _storage.getAccessToken();
      if (access != null && access.isNotEmpty) {
        headers['Authorization'] = 'Bearer $access';
      }
    }

    http.Response response;
    try {
      final encoded = body != null ? jsonEncode(body) : null;
      switch (method) {
        case 'GET':
          response = await _client
              .get(uri, headers: headers)
              .timeout(_requestTimeout);
          break;
        case 'PUT':
          response = await _client
              .put(uri, headers: headers, body: encoded)
              .timeout(_requestTimeout);
          break;
        case 'DELETE':
          response = await _client
              .delete(uri, headers: headers, body: encoded)
              .timeout(_requestTimeout);
          break;
        default:
          response = await _client
              .post(uri, headers: headers, body: encoded)
              .timeout(_requestTimeout);
          break;
      }
    } on TimeoutException {
      throw AuthApiException(
        statusCode: 408,
        message: 'Server request timed out. Please check your connection.',
      );
    } catch (_) {
      throw AuthApiException(
        statusCode: 0,
        message: 'Unable to reach authentication server ($_baseUrl).',
      );
    }

    Map<String, dynamic> decoded = {};
    try {
      if (response.body.isNotEmpty) {
        decoded = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
      }
    } catch (_) {}

    // Automatically refresh expired access token once if a refresh token exists
    if (response.statusCode == 401 && requiresAuth && allowRefreshRetry) {
      final refreshed = await tryRefreshSession();
      if (refreshed != null) {
        return _request(
          method,
          path,
          body: body,
          requiresAuth: true,
          allowRefreshRetry: false,
        );
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return decoded;
    }

    throw AuthApiException(
      statusCode: response.statusCode,
      code: decoded['code']?.toString(),
      message: decoded['message']?.toString() ??
          'Request failed (${response.statusCode}).',
      retryAfterSeconds: decoded['retryAfterSeconds'] is int
          ? decoded['retryAfterSeconds'] as int
          : int.tryParse(decoded['retryAfterSeconds']?.toString() ?? ''),
    );
  }

  Future<Map<String, dynamic>> _deleteRequest(String path) async {
    final uri = Uri.parse('$_baseUrl$path');
    final access = await _storage.getAccessToken();
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (access != null && access.isNotEmpty) 'Authorization': 'Bearer $access',
    };
    final res = await _client
        .delete(uri, headers: headers)
        .timeout(_requestTimeout);
    if (res.statusCode == 401) {
      final refreshed = await tryRefreshSession();
      if (refreshed != null) return _deleteRequest(path);
    }
    return res.body.isNotEmpty
        ? Map<String, dynamic>.from(jsonDecode(res.body) as Map)
        : <String, dynamic>{};
  }

  Future<bool> hasNodeSession() async {
    final token = await _storage.getAccessToken();
    return token != null && token.isNotEmpty;
  }

  Future<List<Map<String, dynamic>>> getViewerProfiles() async {
    final res = await _request('GET', '/api/viewer/profiles', requiresAuth: true);
    final raw = (res['data']?['profiles'] as List?) ?? [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>?> createViewerProfile({
    required String name,
    required String avatarIcon,
    required String themeColorHex,
    required bool isKids,
    required String contentRating,
    String? kidsPin,
  }) async {
    final res = await _request(
      'POST',
      '/api/viewer/profiles',
      requiresAuth: true,
      body: {
        'name': name,
        'avatarIcon': avatarIcon,
        'themeColorHex': themeColorHex,
        'isKids': isKids,
        'contentRating': contentRating,
        'kidsPin': kidsPin,
      },
    );
    final p = res['data']?['profile'];
    return p is Map ? Map<String, dynamic>.from(p) : null;
  }

  Future<Map<String, dynamic>?> updateViewerProfile({
    required String profileId,
    required String name,
    required String avatarIcon,
    required String themeColorHex,
    required bool isKids,
    required String contentRating,
    String? kidsPin,
  }) async {
    final res = await _request(
      'PUT',
      '/api/viewer/profiles/$profileId',
      requiresAuth: true,
      body: {
        'name': name,
        'avatarIcon': avatarIcon,
        'themeColorHex': themeColorHex,
        'isKids': isKids,
        'contentRating': contentRating,
        'kidsPin': kidsPin,
      },
    );
    final p = res['data']?['profile'];
    return p is Map ? Map<String, dynamic>.from(p) : null;
  }

  Future<void> updateViewerProfilePin(String profileId, String? kidsPin) async {
    await _request(
      'PUT',
      '/api/viewer/profiles/$profileId/pin',
      requiresAuth: true,
      body: {'kidsPin': kidsPin},
    );
  }

  Future<void> deleteViewerProfile(String profileId) async {
    await _deleteRequest('/api/viewer/profiles/$profileId');
  }

  Future<List<Map<String, dynamic>>> getViewerWatchlist(String profileId) async {
    final res = await _request(
      'GET',
      '/api/viewer/watchlist?profileId=$profileId',
      requiresAuth: true,
    );
    final raw = (res['data']?['items'] as List?) ?? [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<bool> toggleViewerWatchlist(String profileId, String movieId) async {
    final res = await _request(
      'POST',
      '/api/viewer/watchlist/toggle',
      requiresAuth: true,
      body: {'profileId': profileId, 'movieId': movieId},
    );
    return res['data']?['isInWatchlist'] == true;
  }

  Future<List<Map<String, dynamic>>> getViewerWatchHistory(
      String profileId) async {
    final res = await _request(
      'GET',
      '/api/viewer/watch-history?profileId=$profileId',
      requiresAuth: true,
    );
    final raw = (res['data']?['items'] as List?) ?? [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> upsertViewerWatchHistory({
    required String profileId,
    required String movieId,
    required double progress,
    required String remainingTime,
    int? seasonNumber,
    int? episodeNumber,
  }) async {
    await _request(
      'PUT',
      '/api/viewer/watch-history',
      requiresAuth: true,
      body: {
        'profileId': profileId,
        'movieId': movieId,
        'progress': progress,
        'remainingTime': remainingTime,
        if (seasonNumber != null) 'seasonNumber': seasonNumber,
        if (episodeNumber != null) 'episodeNumber': episodeNumber,
      },
    );
  }

  Future<void> deleteViewerWatchHistory(
      String profileId, String movieId) async {
    await _deleteRequest(
        '/api/viewer/watch-history/$movieId?profileId=$profileId');
  }

  Future<Map<String, dynamic>> getViewerSettings() async {
    final res =
        await _request('GET', '/api/viewer/settings', requiresAuth: true);
    final s = res['data']?['settings'];
    return s is Map ? Map<String, dynamic>.from(s) : {};
  }

  Future<Map<String, dynamic>> updateViewerSettings(
      Map<String, dynamic> settings) async {
    final res = await _request(
      'PUT',
      '/api/viewer/settings',
      requiresAuth: true,
      body: settings,
    );
    final s = res['data']?['settings'];
    return s is Map ? Map<String, dynamic>.from(s) : settings;
  }

  Future<List<Map<String, dynamic>>> getActiveSessions() async {
    final res =
        await _request('GET', '/api/viewer/sessions', requiresAuth: true);
    final raw = (res['data']?['sessions'] as List?) ?? [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> revokeSessionById(String sessionId) async {
    await _deleteRequest('/api/viewer/sessions/$sessionId');
  }

  Future<Map<String, dynamic>> getSubscription() async {
    final res =
        await _request('GET', '/api/viewer/subscription', requiresAuth: true);
    final sub = res['data']?['subscription'];
    return sub is Map ? Map<String, dynamic>.from(sub) : {};
  }

  Future<Map<String, dynamic>> upgradeSubscription(String plan) async {
    final res = await _request(
      'POST',
      '/api/viewer/subscription/upgrade',
      requiresAuth: true,
      body: {'plan': plan},
    );
    final sub = res['data']?['subscription'];
    return sub is Map ? Map<String, dynamic>.from(sub) : {};
  }

  // ---- Razorpay Payment Gateway & Billing Lifecycle ----

  Future<Map<String, dynamic>> getPaymentPlans() async {
    final res = await _request('GET', '/api/payments/plans');
    final data = res['data'];
    return data is Map ? Map<String, dynamic>.from(data) : {};
  }

  Future<Map<String, dynamic>> createRazorpayOrder({
    required String plan,
    required String billingCycle,
  }) async {
    final res = await _request(
      'POST',
      '/api/payments/razorpay/create-order',
      requiresAuth: true,
      body: {
        'plan': plan,
        'billingCycle': billingCycle,
      },
    );
    final data = res['data'];
    return data is Map ? Map<String, dynamic>.from(data) : {};
  }

  Future<Map<String, dynamic>> verifyRazorpayPayment({
    required String orderId,
    required String paymentId,
    required String signature,
  }) async {
    final res = await _request(
      'POST',
      '/api/payments/razorpay/verify',
      requiresAuth: true,
      body: {
        'razorpay_order_id': orderId,
        'razorpay_payment_id': paymentId,
        'razorpay_signature': signature,
      },
    );
    final data = res['data'];
    return data is Map ? Map<String, dynamic>.from(data) : {};
  }

  Future<List<Map<String, dynamic>>> getPaymentHistory() async {
    final res = await _request(
      'GET',
      '/api/payments/history',
      requiresAuth: true,
    );
    final raw = (res['data']?['transactions'] as List?) ?? [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>> cancelSubscription() async {
    final res = await _request(
      'POST',
      '/api/payments/cancel',
      requiresAuth: true,
    );
    final sub = res['data']?['subscription'];
    return sub is Map ? Map<String, dynamic>.from(sub) : {};
  }

  Future<Map<String, dynamic>> signup({
    required String fullName,
    required String username,
    required String email,
    required String password,
    required String confirmPassword,
  }) async {
    return _request('POST', '/api/auth/signup', body: {
      'fullName': fullName.trim(),
      'username': username.trim(),
      'email': email.trim(),
      'password': password,
      'confirmPassword': confirmPassword,
    });
  }

  Future<Map<String, dynamic>> verifySignupOtp({
    required String email,
    required String otp,
  }) async {
    final res = await _request('POST', '/api/auth/verify-signup-otp', body: {
      'email': email.trim(),
      'otp': otp.trim(),
    });
    final data = res['data'] as Map<String, dynamic>?;
    if (data != null &&
        data['accessToken'] != null &&
        data['refreshToken'] != null) {
      await _storage.saveSession(
        accessToken: data['accessToken'].toString(),
        refreshToken: data['refreshToken'].toString(),
        user: data['user'] is Map
            ? Map<String, dynamic>.from(data['user'] as Map)
            : null,
      );
    }
    return res;
  }

  Future<Map<String, dynamic>> resendSignupOtp({required String email}) async {
    return _request('POST', '/api/auth/resend-signup-otp', body: {
      'email': email.trim(),
    });
  }

  Future<Map<String, dynamic>> login({
    required String identifier,
    required String password,
  }) async {
    final res = await _request('POST', '/api/auth/login', body: {
      'identifier': identifier.trim(),
      'password': password,
    });
    final data = res['data'] as Map<String, dynamic>?;
    if (data != null &&
        data['accessToken'] != null &&
        data['refreshToken'] != null) {
      await _storage.saveSession(
        accessToken: data['accessToken'].toString(),
        refreshToken: data['refreshToken'].toString(),
        user: data['user'] is Map
            ? Map<String, dynamic>.from(data['user'] as Map)
            : null,
      );
    }
    return res;
  }

  Future<Map<String, dynamic>?> tryRefreshSession() async {
    final refresh = await _storage.getRefreshToken();
    if (refresh == null || refresh.isEmpty) return null;
    try {
      final res = await _request(
        'POST',
        '/api/auth/refresh-token',
        body: {'refreshToken': refresh},
        allowRefreshRetry: false,
      );
      final data = res['data'] as Map<String, dynamic>?;
      if (data != null &&
          data['accessToken'] != null &&
          data['refreshToken'] != null) {
        await _storage.saveSession(
          accessToken: data['accessToken'].toString(),
          refreshToken: data['refreshToken'].toString(),
          user: data['user'] is Map
              ? Map<String, dynamic>.from(data['user'] as Map)
              : null,
        );
        return data;
      }
      return null;
    } on AuthApiException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403) {
        await _storage.clearSession();
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> logout() async {
    final refresh = await _storage.getRefreshToken();
    if (refresh != null && refresh.isNotEmpty) {
      try {
        await _request(
          'POST',
          '/api/auth/logout',
          body: {'refreshToken': refresh},
          allowRefreshRetry: false,
        );
      } catch (_) {}
    }
    await _storage.clearSession();
  }

  Future<bool> logoutAll() async {
    bool revokedOnServer = false;
    try {
      final token = await _storage.getAccessToken();
      if (token != null && token.isNotEmpty) {
        await _request(
          'POST',
          '/api/auth/logout-all',
          requiresAuth: true,
        );
        revokedOnServer = true;
      }
    } catch (_) {
      revokedOnServer = false;
    } finally {
      await _storage.clearSession();
    }
    return revokedOnServer;
  }

  Future<Map<String, dynamic>> forgotPassword({required String email}) async {
    return _request('POST', '/api/auth/forgot-password', body: {
      'email': email.trim(),
    });
  }

  Future<Map<String, dynamic>> verifyResetOtp({
    required String email,
    required String otp,
  }) async {
    return _request('POST', '/api/auth/verify-reset-otp', body: {
      'email': email.trim(),
      'otp': otp.trim(),
    });
  }

  Future<Map<String, dynamic>> resetPassword({
    required String email,
    String? resetToken,
    String? otp,
    required String newPassword,
    required String confirmPassword,
  }) async {
    return _request('POST', '/api/auth/reset-password', body: {
      'email': email.trim(),
      if (resetToken != null && resetToken.isNotEmpty) 'resetToken': resetToken,
      if (otp != null && otp.isNotEmpty) 'otp': otp,
      'newPassword': newPassword,
      'confirmPassword': confirmPassword,
    });
  }

  Future<Map<String, dynamic>> getProfile() async {
    return _request('GET', '/api/users/profile', requiresAuth: true);
  }

  Future<Map<String, dynamic>> updateProfile({
    required String fullName,
    required String username,
  }) async {
    return _request(
      'PUT',
      '/api/users/profile',
      requiresAuth: true,
      body: {
        'fullName': fullName.trim(),
        'username': username.trim(),
      },
    );
  }

  Future<Map<String, dynamic>> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    return _request(
      'PUT',
      '/api/users/change-password',
      requiresAuth: true,
      body: {
        'currentPassword': currentPassword,
        'newPassword': newPassword,
        'confirmPassword': confirmPassword,
      },
    );
  }

  Future<Map<String, dynamic>> deleteAccount({
    required String password,
  }) async {
    return _request(
      'DELETE',
      '/api/users/account',
      requiresAuth: true,
      body: {'password': password},
    );
  }

  Future<void> clearLocalSession() => _storage.clearSession();

  Future<Map<String, dynamic>?> getCachedUser() => _storage.getCachedUser();
  Future<String?> getAccessToken() => _storage.getAccessToken();
  Future<String?> getRefreshToken() => _storage.getRefreshToken();
}
