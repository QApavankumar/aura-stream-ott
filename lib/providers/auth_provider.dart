import 'package:flutter/foundation.dart';
import '../core/constants/app_constants.dart';
import '../models/auth_state.dart';
import '../services/auth_api_service.dart';
import '../services/supabase_admin_service.dart';
import '../services/supabase_auth_service.dart';

class AuthProvider extends ChangeNotifier {
  final SupabaseAuthService _authService = SupabaseAuthService();
  final AuthApiService _apiService = AuthApiService();
  final SupabaseAdminService _adminService = SupabaseAdminService();

  AuthStatus _status = AuthStatus.unauthenticated;
  AuthUser? _currentUser;
  String? _pendingIdentifier;
  String? _pendingResetEmail;
  String? _pendingResetToken;
  bool _isLoading = false;
  String? _errorMessage;
  bool _sessionRestored = false;
  Future<void>? _restoreFuture;
  bool _isVip = false;
  bool _isAdmin = false;
  String _subscriptionPlan = 'mobile_free';
  String _billingCycle = 'quarterly';
  String _maxQuality = '720p HD';
  int _maxScreens = 1;
  bool _isAdFree = false;
  DateTime? _subscriptionExpiresAt;

  AuthStatus get status => _status;
  AuthUser? get currentUser => _currentUser;
  String? get pendingIdentifier => _pendingIdentifier;
  String? get pendingResetEmail => _pendingResetEmail;
  String? get pendingResetToken => _pendingResetToken;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get isAuthenticated => _status == AuthStatus.authenticated;
  bool get sessionRestored => _sessionRestored;
  bool get isLiveBackend => _authService.isReady;
  bool get isVip => _isVip;
  bool get isAdmin => _isAdmin;
  String get subscriptionPlan => _subscriptionPlan;
  String get billingCycle => _billingCycle;
  String get maxQuality => _maxQuality;
  int get maxScreens => _maxScreens;
  bool get isAdFree => _isAdFree;
  DateTime? get subscriptionExpiresAt => _subscriptionExpiresAt;

  AuthProvider() {
    if (_authService.isReady && _authService.currentUser != null) {
      final user = _authService.currentUser!;
      _currentUser = AuthUser(
        id: user.id,
        identifier: user.phone ?? user.email ?? 'Aura VIP User',
        isPhone: user.phone != null,
        email: user.email,
      );
      _status = AuthStatus.authenticated;
    }
  }

  void warmUpBackend() {
    _apiService.warmUpServer();
  }

  /// Restores persisted Node.js JWT/Refresh session from `flutter_secure_storage` on startup.
  /// Memoized via `_restoreFuture` so concurrent callers never double-rotate a single-use refresh token.
  Future<void> restoreSession() {
    if (_sessionRestored) return Future.value();
    if (_restoreFuture != null) return _restoreFuture!;
    _restoreFuture = _performRestoreSession().whenComplete(() {
      _sessionRestored = true;
      _restoreFuture = null;
      notifyListeners();
    });
    return _restoreFuture!;
  }

  Future<void> _performRestoreSession() async {
    _apiService.warmUpServer();

    try {
      // Restore active Supabase session first (if admin logged in directly via Supabase Auth)
      if (_authService.isReady && _authService.currentUser != null) {
        final adminOk = await _adminService.isAdmin();
        if (adminOk) {
          final sbUser = _authService.currentUser!;
          _currentUser = AuthUser(
            id: sbUser.id,
            identifier: sbUser.email ?? sbUser.phone ?? 'Admin',
            isPhone: sbUser.phone != null,
            email: sbUser.email,
          );
          _status = AuthStatus.authenticated;
          _isAdmin = true;
          notifyListeners();
        }
      }

      final refresh = await _apiService.getRefreshToken();
      if (refresh == null || refresh.isEmpty) return;

      final refreshedData = await _apiService.tryRefreshSession();
      if (refreshedData != null && refreshedData['user'] is Map) {
        _currentUser = AuthUser.fromApiJson(
          Map<String, dynamic>.from(refreshedData['user'] as Map),
        );
        _status = AuthStatus.authenticated;
        if (_authService.isReady && _authService.currentUser != null) {
          _isAdmin = await _adminService.isAdmin();
        }
        await refreshSubscription();
        notifyListeners();
        return;
      }

      // If refresh endpoint is offline temporarily, verify if cached session exists
      final access = await _apiService.getAccessToken();
      final cachedUser = await _apiService.getCachedUser();
      if (access != null && cachedUser != null) {
        _currentUser = AuthUser.fromApiJson(cachedUser);
        _status = AuthStatus.authenticated;
        if (_authService.isReady && _authService.currentUser != null) {
          _isAdmin = await _adminService.isAdmin();
        }
        await refreshSubscription();
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[AuthProvider] restoreSession error: $e');
    }
  }

  // =========================================================================
  // NODE.JS AUTH BACKEND FLOWS (SIGNUP / EMAIL OTP / LOGIN / FORGOT PASSWORD)
  // =========================================================================

  Future<bool> signup({
    required String fullName,
    required String username,
    required String email,
    required String password,
    required String confirmPassword,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _apiService.signup(
        fullName: fullName,
        username: username,
        email: email,
        password: password,
        confirmPassword: confirmPassword,
      );
      _pendingIdentifier = email.trim().toLowerCase();
      _status = AuthStatus.otpSent;
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> verifySignupOtp({
    required String email,
    required String otp,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final res = await _apiService.verifySignupOtp(email: email, otp: otp);
      final data = res['data'] as Map<String, dynamic>?;
      if (data?['user'] is Map) {
        _currentUser = AuthUser.fromApiJson(
          Map<String, dynamic>.from(data!['user'] as Map),
        );
      }
      _pendingIdentifier = null;
      _status = AuthStatus.authenticated;
      _isLoading = false;
      await refreshSubscription();
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> resendSignupOtp({required String email}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _apiService.resendSignupOtp(email: email);
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Signs in using Email OR Username + Password against Node.js backend,
  /// and automatically verifies Supabase Admin role (`user_roles.role = 'admin'`)
  /// so administrator credentials open `/admin` directly from the main Login page.
  Future<bool> loginWithCredentials({
    required String identifier,
    required String password,
  }) async {
    final trimmed = identifier.trim();
    if (trimmed.isEmpty || password.isEmpty) {
      _errorMessage = 'Please enter your email or username and password.';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    _errorMessage = null;
    _isAdmin = false;
    notifyListeners();

    try {
      final res = await _apiService.login(
        identifier: trimmed,
        password: password,
      );
      final data = res['data'] as Map<String, dynamic>?;
      if (data?['user'] is Map) {
        _currentUser = AuthUser.fromApiJson(
          Map<String, dynamic>.from(data!['user'] as Map),
        );
      }
      _status = AuthStatus.authenticated;

      // Sync Supabase Auth session silently when credentials match so admins
      // authenticated by username or email unlock protected Admin RPCs seamlessly.
      final resolvedEmail = _currentUser?.email ?? (trimmed.contains('@') ? trimmed : null);
      if (_authService.isReady && resolvedEmail != null && resolvedEmail.isNotEmpty) {
        try {
          await _authService.signInWithPassword(
            email: resolvedEmail,
            password: password,
          );
          _isAdmin = await _adminService.isAdmin();
        } catch (_) {
          // Regular viewers registered only in Node.js do not need a Supabase Auth row.
        }
      }

      _isLoading = false;
      await refreshSubscription();
      notifyListeners();
      return true;
    } catch (e) {
      // Allow dedicated Supabase Administrator accounts (`user_roles.role = 'admin'`)
      // to sign in directly from the unified login screen.
      if (_authService.isReady && trimmed.contains('@')) {
        try {
          final sbRes = await _authService.signInWithPassword(
            email: trimmed,
            password: password,
          );
          if (sbRes?.user != null) {
            final adminOk = await _adminService.isAdmin();
            if (adminOk) {
              _currentUser = AuthUser(
                id: sbRes!.user!.id,
                identifier: sbRes.user!.email ?? trimmed,
                isPhone: false,
                email: sbRes.user!.email,
              );
              _status = AuthStatus.authenticated;
              _isAdmin = true;
              _isLoading = false;
              notifyListeners();
              return true;
            }
            // Non-admin accounts must still pass standard Node.js auth rules.
            await _authService.signOut();
          }
        } catch (_) {}
      }

      _isAdmin = false;
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> forgotPassword({required String email}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _apiService.forgotPassword(email: email);
      _pendingResetEmail = email.trim().toLowerCase();
      _pendingResetToken = null;
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> verifyResetOtp({
    required String email,
    required String otp,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final res = await _apiService.verifyResetOtp(email: email, otp: otp);
      final data = res['data'] as Map<String, dynamic>?;
      _pendingResetEmail = email.trim().toLowerCase();
      _pendingResetToken = data?['resetToken']?.toString();
      _isLoading = false;
      notifyListeners();
      return _pendingResetToken != null;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> resetPassword({
    required String email,
    String? resetToken,
    String? otp,
    required String newPassword,
    required String confirmPassword,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _apiService.resetPassword(
        email: email,
        resetToken: resetToken ?? _pendingResetToken,
        otp: otp,
        newPassword: newPassword,
        confirmPassword: confirmPassword,
      );
      _pendingResetEmail = null;
      _pendingResetToken = null;
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  // =========================================================================
  // LEGACY OTP / GUEST / SUPABASE ADMIN SIGN-IN (PRESERVED)
  // =========================================================================

  // Step 1: Send OTP to Phone or Email
  Future<bool> sendOtp(String identifier, {bool isPhone = true}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    if (identifier.trim().isEmpty) {
      _isLoading = false;
      _errorMessage = 'Please enter a valid phone number or email address';
      notifyListeners();
      return false;
    }

    _pendingIdentifier = identifier.trim();

    if (_authService.isReady) {
      try {
        final success =
            await _authService.sendOtp(identifier: _pendingIdentifier!);
        if (success) {
          _status = AuthStatus.otpSent;
          _isLoading = false;
          notifyListeners();
          return true;
        }
      } catch (e) {
        if (e.toString().contains('phone_provider_disabled') ||
            e.toString().contains('Unsupported phone provider')) {
          debugPrint(
            '[AuthProvider] Supabase Phone provider disabled. Falling back to test verification mode (code: ${AppConstants.demoOtp}).',
          );
          _status = AuthStatus.otpSent;
          _isLoading = false;
          _errorMessage = null;
          notifyListeners();
          return true;
        }

        _isLoading = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
        notifyListeners();
        return false;
      }
    }

    await Future.delayed(const Duration(milliseconds: 600));
    _status = AuthStatus.otpSent;
    _isLoading = false;
    notifyListeners();
    return true;
  }

  // Step 2: Verify OTP
  Future<bool> verifyOtp(String otp) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    if (_authService.isReady && otp != AppConstants.demoOtp) {
      try {
        final response = await _authService.verifyOtp(
          identifier: _pendingIdentifier ?? '',
          token: otp,
        );
        if (response?.user != null) {
          final user = response!.user!;
          _currentUser = AuthUser(
            id: user.id,
            identifier: user.phone ??
                user.email ??
                _pendingIdentifier ??
                '+1 (555) 019-2834',
            isPhone: user.phone != null,
          );
          _status = AuthStatus.authenticated;
          _isLoading = false;
          notifyListeners();
          return true;
        }
      } catch (e) {
        _isLoading = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
        notifyListeners();
        return false;
      }
    }

    await Future.delayed(const Duration(milliseconds: 500));

    if (otp == AppConstants.demoOtp || otp.length == AppConstants.otpLength) {
      _currentUser = AuthUser(
        id: 'user_aura_vip_001',
        identifier: _pendingIdentifier ?? '+1 (555) 019-2834',
        isPhone: true,
      );
      _status = AuthStatus.authenticated;
      _isLoading = false;
      notifyListeners();
      return true;
    } else {
      _isLoading = false;
      _errorMessage =
          'Invalid verification code. Use demo code ${AppConstants.demoOtp}';
      notifyListeners();
      return false;
    }
  }

  // Quick Guest Login for frictionless exploration
  Future<void> loginAsGuest() async {
    _isLoading = true;
    notifyListeners();
    await Future.delayed(const Duration(milliseconds: 400));
    _currentUser = const AuthUser(
      id: 'guest_user',
      identifier: 'Guest Streamer',
      isPhone: false,
    );
    _status = AuthStatus.authenticated;
    _isLoading = false;
    notifyListeners();
  }

  /// Signs in using Email & Password (used by the Admin Portal login gate).
  Future<bool> signInWithPassword(String email, String password) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final response = await _authService.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      if (response?.user != null) {
        _currentUser = AuthUser(
          id: response!.user!.id,
          identifier: response.user!.email ?? email.trim(),
          isPhone: false,
          email: response.user!.email,
        );
        _status = AuthStatus.authenticated;
        _isAdmin = await _adminService.isAdmin();
        _isLoading = false;
        notifyListeners();
        return true;
      }
      _errorMessage = 'Invalid email or password.';
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = e.toString().replaceAll('Exception: ', '');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  // Logout (revokes backend session + signs out Supabase cleanly)
  Future<void> logout() async {
    await _apiService.logout();
    if (_authService.isReady) {
      await _authService.signOut();
    }
    _status = AuthStatus.unauthenticated;
    _currentUser = null;
    _pendingIdentifier = null;
    _pendingResetEmail = null;
    _pendingResetToken = null;
    _errorMessage = null;
    _isVip = false;
    _isAdmin = false;
    _subscriptionPlan = 'mobile_free';
    _billingCycle = 'quarterly';
    _maxQuality = '720p HD';
    _maxScreens = 1;
    _isAdFree = false;
    _subscriptionExpiresAt = null;
    notifyListeners();
  }

  void applyVerifiedSubscription(Map<String, dynamic> sub) {
    _isVip = sub['isVip'] == true;
    _subscriptionPlan = (sub['plan'] ?? 'mobile_free').toString();
    _billingCycle = (sub['billing_cycle'] ?? 'quarterly').toString();
    _maxQuality = (sub['maxQuality'] ?? sub['max_quality'] ?? '720p HD').toString();
    _maxScreens = (sub['maxScreens'] ?? sub['max_screens'] ?? 1) is num
        ? ((sub['maxScreens'] ?? sub['max_screens']) as num).toInt()
        : 1;
    _isAdFree = sub['isAdFree'] == true || sub['is_ad_free'] == true;
    _subscriptionExpiresAt = sub['expires_at'] != null
        ? DateTime.tryParse(sub['expires_at'].toString())
        : null;
    notifyListeners();
  }

  Future<void> refreshSubscription() async {
    try {
      if (await _apiService.hasNodeSession()) {
        final sub = await _apiService.getSubscription();
        applyVerifiedSubscription(sub);
      }
    } catch (_) {}
  }

  Future<bool> upgradeSubscription(String plan) async {
    try {
      final sub = await _apiService.upgradeSubscription(plan);
      applyVerifiedSubscription(sub);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> cancelToFreePlan() async {
    try {
      final sub = await _apiService.cancelSubscription();
      applyVerifiedSubscription(sub);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> logoutAllSessions() async {
    bool revokedOnServer = false;
    try {
      revokedOnServer = await _apiService.logoutAll();
    } catch (_) {}
    try {
      if (_authService.isReady) {
        await _authService.signOut();
      }
    } catch (_) {}
    _status = AuthStatus.unauthenticated;
    _currentUser = null;
    _pendingIdentifier = null;
    _pendingResetEmail = null;
    _pendingResetToken = null;
    _errorMessage = null;
    _isVip = false;
    _isAdmin = false;
    _subscriptionPlan = 'mobile_free';
    _billingCycle = 'quarterly';
    _maxQuality = '720p HD';
    _maxScreens = 1;
    _isAdFree = false;
    _subscriptionExpiresAt = null;
    notifyListeners();
    return revokedOnServer;
  }

  Future<void> deleteAccount({required String password}) async {
    if (_currentUser?.id == 'guest_user') {
      throw Exception('Guest accounts cannot be deleted. Sign in with a registered account.');
    }
    await _apiService.deleteAccount(password: password);
    await _apiService.clearLocalSession();
    try {
      if (_authService.isReady) {
        await _authService.signOut();
      }
    } catch (_) {}
    _status = AuthStatus.unauthenticated;
    _currentUser = null;
    _pendingIdentifier = null;
    _pendingResetEmail = null;
    _pendingResetToken = null;
    _errorMessage = null;
    _isVip = false;
    _isAdmin = false;
    _subscriptionPlan = 'mobile_free';
    _billingCycle = 'quarterly';
    _maxQuality = '720p HD';
    _maxScreens = 1;
    _isAdFree = false;
    _subscriptionExpiresAt = null;
    notifyListeners();
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }
}
