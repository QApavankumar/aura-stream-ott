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
              .timeout(const Duration(seconds: 15));
          break;
        case 'PUT':
          response = await _client
              .put(uri, headers: headers, body: encoded)
              .timeout(const Duration(seconds: 15));
          break;
        default:
          response = await _client
              .post(uri, headers: headers, body: encoded)
              .timeout(const Duration(seconds: 15));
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

  Future<void> logoutAll() async {
    try {
      await _request('POST', '/api/auth/logout-all', requiresAuth: true);
    } finally {
      await _storage.clearSession();
    }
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

  Future<Map<String, dynamic>?> getCachedUser() => _storage.getCachedUser();
  Future<String?> getAccessToken() => _storage.getAccessToken();
  Future<String?> getRefreshToken() => _storage.getRefreshToken();
}
