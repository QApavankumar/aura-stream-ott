import 'package:flutter/material.dart';
import '../models/user_profile.dart';
import '../core/constants/app_constants.dart';
import '../services/secure_token_storage.dart';
import '../services/supabase_profile_service.dart';

class ProfileProvider extends ChangeNotifier {
  final SupabaseProfileService _profileService = SupabaseProfileService();
  final SecureTokenStorage _tokenStorage = SecureTokenStorage();

  List<UserProfile> _profiles = List.from(UserProfile.defaultProfiles);
  UserProfile? _activeProfile;
  bool _isEditMode = false;
  String _kidsPin = AppConstants.defaultKidsPin;
  bool _isKidsPinEnabled = true;
  bool _isLoading = false;
  bool _isCloudSynced = false;
  bool _hasLiveSession = false;
  bool _isGuestMode = false;
  String? _errorMessage;

  List<UserProfile> get profiles => List.unmodifiable(_profiles);
  UserProfile? get activeProfile => _activeProfile;
  bool get isEditMode => _isEditMode;
  String get kidsPin => _kidsPin;
  bool get isKidsPinEnabled => _isKidsPinEnabled;
  bool get isLoading => _isLoading;
  bool get isCloudSynced => _isCloudSynced;
  bool get isGuestMode => _isGuestMode;
  String? get errorMessage => _errorMessage;

  ProfileProvider() {
    // Only auto-load at boot if an authenticated cloud session already exists
    loadCloudProfiles(autoRestoreSaved: true);
  }

  /// Load real viewer profiles from Node.js API or Supabase without falling
  /// back to mock households once a user has authenticated.
  Future<void> loadCloudProfiles({
    bool isGuest = false,
    bool autoRestoreSaved = false,
  }) async {
    if (isGuest) {
      const guestProfile = UserProfile(
        id: 'guest_profile',
        name: 'Guest',
        avatarIcon: 'person',
        themeColor: Color(0xFFFFFFFF),
        isPrimary: true,
        contentRating: '4K Ultra HD • Guest Mode',
      );
      _isGuestMode = true;
      _isCloudSynced = false;
      _isEditMode = false;
      _errorMessage = null;
      _isLoading = false;
      _profiles = [guestProfile];
      _activeProfile = guestProfile;
      notifyListeners();
      return;
    }

    final hasSession = await _profileService.hasLiveSession();
    _hasLiveSession = hasSession;
    if (!hasSession) return;

    // Immediately clear any mock/previous-account profiles before network fetch
    _profiles = [];
    _isGuestMode = false;
    _isEditMode = false;
    _errorMessage = null;
    _isLoading = true;
    notifyListeners();

    final res = await _profileService.fetchProfilesResult();
    if (res.error != null) {
      _errorMessage = res.error;
      _isCloudSynced = false;
      _isLoading = false;
      notifyListeners();
      return;
    }

    _profiles = res.profiles;
    _isCloudSynced = true;

    final savedId = await _tokenStorage.getActiveProfileId();
    if (autoRestoreSaved && savedId != null && savedId.isNotEmpty) {
      final matched = _profiles.where((p) => p.id == savedId);
      _activeProfile = matched.isNotEmpty ? matched.first : null;
    } else if (_activeProfile != null) {
      final matched = _profiles.where((p) => p.id == _activeProfile!.id);
      _activeProfile = matched.isNotEmpty ? matched.first : null;
    }

    // Keep Kids PIN synced with any stored PIN on a Kids profile
    final kidsWithPin = _profiles.where(
      (p) => p.isKids && p.kidsPin != null && p.kidsPin!.isNotEmpty,
    );
    if (kidsWithPin.isNotEmpty) {
      _kidsPin = kidsWithPin.first.kidsPin!;
      _isKidsPinEnabled = true;
    }

    _isLoading = false;
    notifyListeners();
  }

  void toggleEditMode() {
    _isEditMode = !_isEditMode;
    notifyListeners();
  }

  // Profile Selection Logic
  bool selectProfile(UserProfile profile) {
    _activeProfile = profile;
    if (!_isGuestMode) {
      _tokenStorage.saveActiveProfileId(profile.id);
    }
    notifyListeners();
    return true;
  }

  void setActiveProfileDirectly(UserProfile profile) {
    _activeProfile = profile;
    if (!_isGuestMode) {
      _tokenStorage.saveActiveProfileId(profile.id);
    }
    notifyListeners();
  }

  // Verify PIN entered by user
  bool verifyKidsPin(String enteredPin) {
    if (_activeProfile?.kidsPin != null) {
      return enteredPin == _activeProfile!.kidsPin;
    }
    return enteredPin == _kidsPin;
  }

  // Update Kids PIN and Toggle
  Future<void> updateKidsPinSettings({
    required bool isEnabled,
    String? newPin,
  }) async {
    _isKidsPinEnabled = isEnabled;
    if (newPin != null && newPin.length == AppConstants.kidsPinLength) {
      _kidsPin = newPin;
    }
    if (_activeProfile != null && await _profileService.hasLiveSession()) {
      await _profileService.updateKidsPin(
        profileId: _activeProfile!.id,
        newPin: isEnabled ? _kidsPin : null,
      );
    }
    notifyListeners();
  }

  // Add new Profile
  Future<void> addProfile({
    required String name,
    required Color color,
    required String icon,
    bool isKids = false,
  }) async {
    if (_hasLiveSession || _profileService.isReady) {
      final cloudProfile = await _profileService.createProfile(
        name: name,
        avatarIcon: icon,
        themeColor: color,
        isKids: isKids,
        contentRating: isKids ? 'PG • Kids Hub Animated' : '4K Ultra HD • General',
        kidsPin: isKids ? _kidsPin : null,
      );
      if (cloudProfile != null) {
        _profiles.add(cloudProfile);
        _errorMessage = null;
        notifyListeners();
        return;
      }
      _errorMessage = 'Unable to save new profile. Please retry.';
      notifyListeners();
      return;
    }

    // Fallback: Offline / Demo / Unit-Test Mock Profile
    final newProfile = UserProfile(
      id: 'profile_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      avatarIcon: icon,
      themeColor: color,
      isKids: isKids,
      contentRating: isKids ? 'PG • Kids Hub Animated' : '4K Ultra HD • General',
      kidsPin: isKids ? _kidsPin : null,
    );
    _profiles.add(newProfile);
    notifyListeners();
  }

  // Delete Profile
  Future<void> deleteProfile(String id) async {
    if (_hasLiveSession || _profileService.isReady) {
      final ok = await _profileService.deleteProfile(id);
      if (!ok) return;
    }
    _profiles.removeWhere((p) => p.id == id && !p.isPrimary);
    if (_activeProfile?.id == id) {
      _activeProfile = _profiles.isNotEmpty ? _profiles.first : null;
      if (_activeProfile != null && !_isGuestMode) {
        await _tokenStorage.saveActiveProfileId(_activeProfile!.id);
      } else {
        await _tokenStorage.clearActiveProfileId();
      }
    }
    notifyListeners();
  }

  Future<void> clearActiveProfile() async {
    _activeProfile = null;
    await _tokenStorage.clearActiveProfileId();
    notifyListeners();
  }

  Future<void> resetOnLogout() async {
    _profiles = [];
    _activeProfile = null;
    _isEditMode = false;
    _isCloudSynced = false;
    _hasLiveSession = false;
    _isGuestMode = false;
    _errorMessage = null;
    await _tokenStorage.clearActiveProfileId();
    notifyListeners();
  }
}
