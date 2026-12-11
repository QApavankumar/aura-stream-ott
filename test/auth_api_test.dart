import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:aura_stream/services/auth_api_service.dart';
import 'package:aura_stream/services/secure_token_storage.dart';

class InMemoryTokenStorage extends SecureTokenStorage {
  String? _access;
  String? _refresh;
  Map<String, dynamic>? _user;

  @override
  Future<void> saveSession({
    required String accessToken,
    required String refreshToken,
    Map<String, dynamic>? user,
  }) async {
    _access = accessToken;
    _refresh = refreshToken;
    _user = user;
  }

  @override
  Future<String?> getAccessToken() async => _access;

  @override
  Future<String?> getRefreshToken() async => _refresh;

  @override
  Future<Map<String, dynamic>?> getCachedUser() async => _user;

  @override
  Future<void> clearSession() async {
    _access = null;
    _refresh = null;
    _user = null;
  }
}

void main() {
  group('AuthApiService Tests', () {
    test('signup -> verifySignupOtp stores tokens in secure storage', () async {
      final storage = InMemoryTokenStorage();
      final client = MockClient((req) async {
        if (req.url.path == '/api/auth/signup') {
          return http.Response(
            jsonEncode({
              'success': true,
              'message': 'OTP sent',
              'data': {'email': 'alex@cinema.io'},
            }),
            201,
          );
        }
        if (req.url.path == '/api/auth/verify-signup-otp') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'accessToken': 'jwt-access-1',
                'refreshToken': 'refresh-1',
                'user': {
                  'id': 'u1',
                  'fullName': 'Alex Mercer',
                  'username': 'alex_cinema',
                  'email': 'alex@cinema.io',
                  'isEmailVerified': true,
                },
              },
            }),
            201,
          );
        }
        return http.Response('{}', 404);
      });

      final api = AuthApiService(storage: storage, client: client);
      final signupRes = await api.signup(
        fullName: 'Alex Mercer',
        username: 'alex_cinema',
        email: 'alex@cinema.io',
        password: 'CinemaUser@2026',
        confirmPassword: 'CinemaUser@2026',
      );
      expect(signupRes['success'], isTrue);

      await api.verifySignupOtp(email: 'alex@cinema.io', otp: '123456');
      expect(await storage.getAccessToken(), equals('jwt-access-1'));
      expect(await storage.getRefreshToken(), equals('refresh-1'));
    });

    test('expired access token triggers automatic refresh-token retry', () async {
      final storage = InMemoryTokenStorage();
      await storage.saveSession(
        accessToken: 'expired-jwt',
        refreshToken: 'refresh-initial',
      );

      final client = MockClient((req) async {
        if (req.url.path == '/api/users/profile') {
          if (req.headers['Authorization'] == 'Bearer expired-jwt') {
            return http.Response(
              jsonEncode({'success': false, 'code': 'TOKEN_EXPIRED_OR_INVALID'}),
              401,
            );
          }
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'user': {'id': 'u1', 'username': 'alex_cinema'}
              },
            }),
            200,
          );
        }
        if (req.url.path == '/api/auth/refresh-token') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'accessToken': 'fresh-jwt',
                'refreshToken': 'refresh-rotated',
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final api = AuthApiService(storage: storage, client: client);
      final profile = await api.getProfile();
      expect(profile['data']['user']['username'], equals('alex_cinema'));
      expect(await storage.getAccessToken(), equals('fresh-jwt'));
      expect(await storage.getRefreshToken(), equals('refresh-rotated'));
    });

    test('logout clears secure token storage', () async {
      final storage = InMemoryTokenStorage();
      await storage.saveSession(
        accessToken: 'jwt-1',
        refreshToken: 'refresh-1',
      );
      final client = MockClient((req) async {
        return http.Response(jsonEncode({'success': true}), 200);
      });

      final api = AuthApiService(storage: storage, client: client);
      await api.logout();
      expect(await storage.getAccessToken(), isNull);
      expect(await storage.getRefreshToken(), isNull);
    });
  });
}
