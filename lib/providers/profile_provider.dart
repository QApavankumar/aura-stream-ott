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
  bool _isKidsLocked = false;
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
  bool get isKidsLocked => _isKidsLocked;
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

    _isKidsLocked =
        _activeProfile?.isKids == true || await _tokenStorage.isKidsModeLocked();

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
    _isKidsLocked = profile.isKids;
    if (!_isGuestMode) {
      _tokenStorage.saveActiveProfileId(profile.id);
      _tokenStorage.saveKidsModeLocked(profile.isKids);
    }
    notifyListeners();
    return true;
  }

  void setActiveProfileDirectly(UserProfile profile) {
    _activeProfile = profile;
    _isKidsLocked = profile.isKids;
    if (!_isGuestMode) {
      _tokenStorage.saveActiveProfileId(profile.id);
      _tokenStorage.saveKidsModeLocked(profile.isKids);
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

    final targets = _profiles.where((p) => p.isKids).toList();
    if (_hasLiveSession || _profileService.isReady) {
      if (targets.isNotEmpty) {
        for (final kp in targets) {
          await _profileService.updateKidsPin(
            profileId: kp.id,
            newPin: isEnabled ? _kidsPin : null,
          );
        }
      } else if (_activeProfile != null) {
        await _profileService.updateKidsPin(
          profileId: _activeProfile!.id,
          newPin: isEnabled ? _kidsPin : null,
        );
      }
    }

    _profiles = _profiles
        .map((p) => p.isKids ? p.copyWith(kidsPin: isEnabled ? _kidsPin : null) : p)
        .toList();
    if (_activeProfile != null && _activeProfile!.isKids) {
      _activeProfile = _activeProfile!.copyWith(kidsPin: isEnabled ? _kidsPin : null);
    }
    if (!isEnabled) {
      _isKidsLocked = false;
      await _tokenStorage.saveKidsModeLocked(false);
    }
    notifyListeners();
  }

  // Update existing profile (Phase 2: Edit Profile & Per-Profile PIN)
  Future<bool> updateProfile({
    required String id,
    required String name,
    required Color color,
    required String icon,
    required bool isKids,
    required String contentRating,
    String? kidsPin,
  }) async {
    final normalizedPin =
        (kidsPin != null && kidsPin.trim().length == AppConstants.kidsPinLength)
            ? kidsPin.trim()
            : null;

    if (_hasLiveSession || _profileService.isReady) {
      final updated = await _profileService.updateProfile(
        profileId: id,
        name: name,
        avatarIcon: icon,
        themeColor: color,
        isKids: isKids,
        contentRating: contentRating,
        kidsPin: normalizedPin,
      );
      if (updated == null) {
        _errorMessage = 'Unable to update profile. Please retry.';
        notifyListeners();
        return false;
      }
      _profiles = _profiles.map((p) => p.id == id ? updated : p).toList();
      if (_activeProfile?.id == id) {
        _activeProfile = updated;
        _isKidsLocked = updated.isKids;
        if (!_isGuestMode) {
          await _tokenStorage.saveKidsModeLocked(updated.isKids);
        }
      }
      _errorMessage = null;
      notifyListeners();
      return true;
    }

    // Local / Offline / Unit-Test fallback
    _profiles = _profiles.map((p) {
      if (p.id != id) return p;
      return UserProfile(
        id: p.id,
        name: name.trim(),
        avatarIcon: icon,
        themeColor: color,
        isKids: p.isPrimary ? false : isKids,
        isPrimary: p.isPrimary,
        contentRating: contentRating,
        kidsPin: normalizedPin,
      );
    }).toList();
    if (_activeProfile?.id == id) {
      _activeProfile = _profiles.firstWhere((p) => p.id == id);
    }
    notifyListeners();
    return true;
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

  Future<void> clearActiveProfile({bool preserveKidsLock = false}) async {
    final wasKids = _activeProfile?.isKids == true;
    _activeProfile = null;
    await _tokenStorage.clearActiveProfileId();
    if (!preserveKidsLock && !wasKids) {
      _isKidsLocked = false;
      await _tokenStorage.saveKidsModeLocked(false);
    }
    notifyListeners();
  }

  Future<void> resetOnLogout() async {
    _profiles = [];
    _activeProfile = null;
    _isEditMode = false;
    _isCloudSynced = false;
    _hasLiveSession = false;
    _isGuestMode = false;
    _isKidsLocked = false;
    _errorMessage = null;
    await _tokenStorage.clearActiveProfileId();
    await _tokenStorage.saveKidsModeLocked(false);
    notifyListeners();
  }
}
