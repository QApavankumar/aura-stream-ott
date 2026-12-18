import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/user_profile.dart';
import 'auth_api_service.dart';
import 'supabase_service.dart';

/// Unified Profile Service supporting both:
/// 1) Node.js Backend Users (`public.users` via `/api/viewer/profiles`)
/// 2) Supabase Auth Users (`auth.users` via `profiles` table)
class SupabaseProfileService {
  final SupabaseService _service = SupabaseService.instance;
  final AuthApiService _apiService = AuthApiService();

  SupabaseClient? get _client => _service.client;

  bool get isReady => _service.isReady && _client != null;

  Future<bool> get _useNodeApi async => _apiService.hasNodeSession();

  Future<bool> hasLiveSession() async {
    if (await _useNodeApi) return true;
    return isReady && _client!.auth.currentUser != null;
  }

  Future<({List<UserProfile> profiles, String? error})>
      fetchProfilesResult() async {
    try {
      if (await _useNodeApi) {
        final rows = await _apiService.getViewerProfiles();
        return (profiles: rows.map(_mapJsonToProfile).toList(), error: null);
      }

      if (!isReady) {
        return (profiles: <UserProfile>[], error: 'Cloud profile service unavailable.');
      }
      final userId = _client!.auth.currentUser?.id;
      if (userId == null) {
        return (profiles: <UserProfile>[], error: 'No active authenticated user.');
      }

      final response = await _client!
          .from('profiles')
          .select()
          .eq('user_id', userId)
          .order('created_at', ascending: true);

      final List<dynamic> data = response as List<dynamic>;
      if (data.isEmpty) {
        final primaryProfile = await createProfile(
          name: 'Main Profile',
          avatarIcon: 'person',
          themeColor: const Color(0xFFFFFFFF),
          isPrimary: true,
          contentRating: '4K Ultra HD • All Access',
        );
        return (
          profiles: primaryProfile != null ? [primaryProfile] : <UserProfile>[],
          error: null,
        );
      }

      return (
        profiles: data
            .map((json) => _mapJsonToProfile(json as Map<String, dynamic>))
            .toList(),
        error: null,
      );
    } catch (e) {
      debugPrint('[SupabaseProfileService] fetchProfiles error: $e');
      final msg = e.toString().replaceFirst('Exception: ', '');
      return (profiles: <UserProfile>[], error: msg);
    }
  }

  Future<List<UserProfile>> fetchProfiles() async {
    final res = await fetchProfilesResult();
    return res.profiles;
  }

  Future<UserProfile?> createProfile({
    required String name,
    required String avatarIcon,
    required Color themeColor,
    bool isKids = false,
    bool isPrimary = false,
    String contentRating = '4K Ultra HD • All Access',
    String? kidsPin,
  }) async {
    final hexColor =
        '#${themeColor.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';

    try {
      if (await _useNodeApi) {
        final created = await _apiService.createViewerProfile(
          name: name.trim(),
          avatarIcon: avatarIcon,
          themeColorHex: hexColor,
          isKids: isKids,
          contentRating: contentRating,
          kidsPin: kidsPin,
        );
        return created != null ? _mapJsonToProfile(created) : null;
      }

      if (!isReady) return null;
      final userId = _client!.auth.currentUser?.id;
      if (userId == null) return null;

      final response = await _client!
          .from('profiles')
          .insert({
            'user_id': userId,
            'name': name.trim(),
            'avatar_icon': avatarIcon,
            'theme_color_hex': hexColor,
            'is_kids': isKids,
            'is_primary': isPrimary,
            'content_rating': contentRating,
            'kids_pin': kidsPin,
          })
          .select()
          .single();

      return _mapJsonToProfile(response);
    } catch (e) {
      debugPrint('[SupabaseProfileService] createProfile error: $e');
      return null;
    }
  }

  Future<UserProfile?> updateProfile({
    required String profileId,
    required String name,
    required String avatarIcon,
    required Color themeColor,
    required bool isKids,
    required String contentRating,
    String? kidsPin,
  }) async {
    final hexColor =
        '#${themeColor.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';

    try {
      if (await _useNodeApi) {
        final updated = await _apiService.updateViewerProfile(
          profileId: profileId,
          name: name.trim(),
          avatarIcon: avatarIcon,
          themeColorHex: hexColor,
          isKids: isKids,
          contentRating: contentRating,
          kidsPin: kidsPin,
        );
        return updated != null ? _mapJsonToProfile(updated) : null;
      }

      if (!isReady) return null;
      final response = await _client!
          .from('profiles')
          .update({
            'name': name.trim(),
            'avatar_icon': avatarIcon,
            'theme_color_hex': hexColor,
            'is_kids': isKids,
            'content_rating': contentRating,
            'kids_pin': kidsPin,
          })
          .eq('id', profileId)
          .select()
          .single();

      return _mapJsonToProfile(response);
    } catch (e) {
      debugPrint('[SupabaseProfileService] updateProfile error: $e');
      return null;
    }
  }

  Future<bool> updateKidsPin({
    required String profileId,
    required String? newPin,
  }) async {
    try {
      if (await _useNodeApi) {
        await _apiService.updateViewerProfilePin(profileId, newPin);
        return true;
      }
      if (!isReady) return false;
      await _client!
          .from('profiles')
          .update({'kids_pin': newPin})
          .eq('id', profileId);
      return true;
    } catch (e) {
      debugPrint('[SupabaseProfileService] updateKidsPin error: $e');
      return false;
    }
  }

  Future<bool> deleteProfile(String profileId) async {
    try {
      if (await _useNodeApi) {
        await _apiService.deleteViewerProfile(profileId);
        return true;
      }
      if (!isReady) return false;
      await _client!.from('profiles').delete().eq('id', profileId);
      return true;
    } catch (e) {
      debugPrint('[SupabaseProfileService] deleteProfile error: $e');
      return false;
    }
  }

  UserProfile _mapJsonToProfile(Map<String, dynamic> json) {
    Color parsedColor = const Color(0xFFFFFFFF);
    final hexString = json['theme_color_hex'] as String?;
    if (hexString != null && hexString.startsWith('#')) {
      final buffer = StringBuffer();
      if (hexString.length == 7) buffer.write('ff');
      buffer.write(hexString.replaceFirst('#', ''));
      parsedColor =
          Color(int.tryParse(buffer.toString(), radix: 16) ?? 0xFFFFFFFF);
    }

    return UserProfile(
      id: json['id'].toString(),
      name: json['name'] as String? ?? 'Viewer',
      avatarIcon: json['avatar_icon'] as String? ?? 'person',
      themeColor: parsedColor,
      isKids: json['is_kids'] == true,
      isPrimary: json['is_primary'] == true,
      contentRating: json['content_rating'] as String? ?? '4K Ultra HD',
      kidsPin: json['kids_pin'] as String?,
    );
  }
}
