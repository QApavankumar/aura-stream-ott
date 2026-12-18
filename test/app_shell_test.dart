import 'package:flutter_test/flutter_test.dart';
import 'package:aura_stream/models/auth_state.dart';
import 'package:aura_stream/models/media_item.dart';
import 'package:aura_stream/models/user_profile.dart';
import 'package:aura_stream/core/utils/content_filter.dart';
import 'package:aura_stream/providers/auth_provider.dart';
import 'package:aura_stream/providers/profile_provider.dart';
import 'package:aura_stream/core/constants/app_constants.dart';
import 'package:flutter/material.dart';

void main() {
  group('Member 3 - AuthProvider Tests', () {
    test('Initial auth state is unauthenticated', () {
      final auth = AuthProvider();
      expect(auth.isAuthenticated, isFalse);
      expect(auth.status, equals(AuthStatus.unauthenticated));
      expect(auth.currentUser, isNull);
    });

    test('sendOtp transitions state to otpSent for valid phone', () async {
      final auth = AuthProvider();
      final result = await auth.sendOtp('+1 (555) 019-2834', isPhone: true);
      expect(result, isTrue);
      expect(auth.status, equals(AuthStatus.otpSent));
      expect(auth.pendingIdentifier, equals('+1 (555) 019-2834'));
    });

    test('verifyOtp succeeds with demo OTP code', () async {
      final auth = AuthProvider();
      await auth.sendOtp('+1 (555) 019-2834');
      final verified = await auth.verifyOtp(AppConstants.demoOtp);
      expect(verified, isTrue);
      expect(auth.isAuthenticated, isTrue);
      expect(auth.currentUser, isNotNull);
    });

    test('verifyOtp fails with invalid short code', () async {
      final auth = AuthProvider();
      await auth.sendOtp('+1 (555) 019-2834');
      final verified = await auth.verifyOtp('123');
      expect(verified, isFalse);
      expect(auth.isAuthenticated, isFalse);
      expect(auth.errorMessage, isNotNull);
    });
  });

  group('Member 3 - ProfileProvider & Kids PIN Tests', () {
    test('Loads 4 default profiles with CyberKid as Kids profile', () {
      final profileProvider = ProfileProvider();
      expect(profileProvider.profiles.length, equals(4));

      final kidsProfile = profileProvider.profiles.firstWhere((p) => p.isKids);
      expect(kidsProfile.name, equals('CyberKid'));
      expect(kidsProfile.isKids, isTrue);
    });

    test('Kids PIN validation passes with default PIN 1234', () {
      final profileProvider = ProfileProvider();
      expect(profileProvider.verifyKidsPin(AppConstants.defaultKidsPin), isTrue);
      expect(profileProvider.verifyKidsPin('9999'), isFalse);
    });

    test('Kids PIN settings update', () {
      final profileProvider = ProfileProvider();
      profileProvider.updateKidsPinSettings(isEnabled: true, newPin: '5678');
      expect(profileProvider.verifyKidsPin('5678'), isTrue);
      expect(profileProvider.verifyKidsPin('1234'), isFalse);
    });

    test('Can add a new profile and select it', () {
      final profileProvider = ProfileProvider();
      final initialCount = profileProvider.profiles.length;

      profileProvider.addProfile(
        name: 'Sci-Fi Explorer',
        color: const Color(0xFF00F2FE),
        icon: 'rocket_launch',
        isKids: false,
      );

      expect(profileProvider.profiles.length, equals(initialCount + 1));
      final newProfile = profileProvider.profiles.last;
      expect(newProfile.name, equals('Sci-Fi Explorer'));

      profileProvider.selectProfile(newProfile);
      expect(profileProvider.activeProfile?.id, equals(newProfile.id));
    });

    test('Can update profile name, maturity rating, and Profile Lock PIN', () async {
      final profileProvider = ProfileProvider();
      final target = profileProvider.profiles.first;
      final ok = await profileProvider.updateProfile(
        id: target.id,
        name: 'Pavan Studio',
        color: const Color(0xFF7C3AED),
        icon: 'star',
        isKids: false,
        contentRating: '13+ (PG-13)',
        kidsPin: '2468',
      );
      expect(ok, isTrue);
      final updated =
          profileProvider.profiles.firstWhere((p) => p.id == target.id);
      expect(updated.name, equals('Pavan Studio'));
      expect(updated.contentRating, equals('13+ (PG-13)'));
      expect(updated.kidsPin, equals('2468'));
    });

    test('ContentFilter enforces Kids and 13+ maturity ratings uniformly', () {
      const kidsSafe = Movie(
        id: 'm1',
        title: 'Kids Film',
        synopsis: '',
        backdropUrl: '',
        posterUrl: '',
        genres: ['Animation', 'Family'],
        rating: '8.2',
        year: '2026',
        maturityRating: 'ALL',
        duration: '1h 30m',
      );
      const teenFilm = Movie(
        id: 'm2',
        title: 'Teen Action',
        synopsis: '',
        backdropUrl: '',
        posterUrl: '',
        genres: ['Action'],
        rating: '8.0',
        year: '2026',
        maturityRating: '13+',
        duration: '2h 00m',
      );
      const adultFilm = Movie(
        id: 'm3',
        title: 'Adult Thriller',
        synopsis: '',
        backdropUrl: '',
        posterUrl: '',
        genres: ['Thriller'],
        rating: '8.5',
        year: '2026',
        maturityRating: '18+',
        duration: '2h 10m',
      );

      const kidsProfile = UserProfile(
        id: 'k1',
        name: 'Kid',
        avatarIcon: 'child_care',
        themeColor: Color(0xFFF59E0B),
        isKids: true,
        contentRating: 'PG • Kids Hub Animated',
      );
      const teenProfile = UserProfile(
        id: 't1',
        name: 'Teen',
        avatarIcon: 'person',
        themeColor: Color(0xFF2563EB),
        contentRating: '13+ (PG-13)',
      );

      expect(ContentFilter.isAllowedForProfile(kidsSafe, kidsProfile), isTrue);
      expect(ContentFilter.isAllowedForProfile(teenFilm, kidsProfile), isFalse);
      expect(ContentFilter.isAllowedForProfile(adultFilm, kidsProfile), isFalse);

      expect(ContentFilter.isAllowedForProfile(teenFilm, teenProfile), isTrue);
      expect(ContentFilter.isAllowedForProfile(adultFilm, teenProfile), isFalse);
    });
  });
}
