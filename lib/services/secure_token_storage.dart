import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Encrypted token storage backed exclusively by `flutter_secure_storage`.
/// Never uses SharedPreferences or plain-text local storage for auth tokens.
class SecureTokenStorage {
  static const String _keyAccessToken = 'aura_auth_access_token';
  static const String _keyRefreshToken = 'aura_auth_refresh_token';
  static const String _keyUserJson = 'aura_auth_user_json';
  static const String _keyActiveProfileId = 'aura_active_profile_id';
  static const String _keyKidsModeLocked = 'aura_kids_mode_locked';

  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  Future<void> saveSession({
    required String accessToken,
    required String refreshToken,
    Map<String, dynamic>? user,
  }) async {
    try {
      await _storage.write(key: _keyAccessToken, value: accessToken);
      await _storage.write(key: _keyRefreshToken, value: refreshToken);
      if (user != null) {
        await _storage.write(key: _keyUserJson, value: jsonEncode(user));
      }
    } catch (e) {
      debugPrint('[SecureTokenStorage] saveSession skipped: $e');
    }
  }

  Future<String?> getAccessToken() async {
    try {
      return await _storage.read(key: _keyAccessToken);
    } catch (_) {
      return null;
    }
  }

  Future<String?> getRefreshToken() async {
    try {
      return await _storage.read(key: _keyRefreshToken);
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> getCachedUser() async {
    try {
      final raw = await _storage.read(key: _keyUserJson);
      if (raw == null || raw.isEmpty) return null;
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveActiveProfileId(String profileId) async {
    try {
      await _storage.write(key: _keyActiveProfileId, value: profileId);
    } catch (_) {}
  }

  Future<String?> getActiveProfileId() async {
    try {
      return await _storage.read(key: _keyActiveProfileId);
    } catch (_) {
      return null;
    }
  }

  Future<void> clearActiveProfileId() async {
    try {
      await _storage.delete(key: _keyActiveProfileId);
    } catch (_) {}
  }

  Future<void> saveKidsModeLocked(bool locked) async {
    try {
      if (locked) {
        await _storage.write(key: _keyKidsModeLocked, value: 'true');
      } else {
        await _storage.delete(key: _keyKidsModeLocked);
      }
    } catch (_) {}
  }

  Future<bool> isKidsModeLocked() async {
    try {
      return (await _storage.read(key: _keyKidsModeLocked)) == 'true';
    } catch (_) {
      return false;
    }
  }

  Future<void> clearSession() async {
    try {
      await _storage.delete(key: _keyAccessToken);
      await _storage.delete(key: _keyRefreshToken);
      await _storage.delete(key: _keyUserJson);
      await _storage.delete(key: _keyActiveProfileId);
      await _storage.delete(key: _keyKidsModeLocked);
    } catch (e) {
      debugPrint('[SecureTokenStorage] clearSession skipped: $e');
    }
  }
}
