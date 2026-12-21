import 'package:flutter_test/flutter_test.dart';
import 'package:aura_stream/models/auth_state.dart';
import 'package:aura_stream/models/media_item.dart';
import 'package:aura_stream/models/user_profile.dart';
import 'package:aura_stream/core/utils/content_filter.dart';
import 'package:aura_stream/core/utils/subscription_access.dart';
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

  group('SubscriptionAccess - Top Rated & New Movies Gating Tests', () {
    test('Free classic movie plays without subscription', () {
      const classicFree = Movie(
        id: 'c1',
        title: 'Classic Drama',
        synopsis: '',
        backdropUrl: '',
        posterUrl: '',
        genres: ['Drama'],
        rating: '7.4',
        year: '2021',
        maturityRating: 'UA 13+',
        duration: '2h 05m',
      );
      expect(SubscriptionAccess.requiresSubscription(classicFree), isFalse);
      expect(SubscriptionAccess.canWatch(classicFree, isVip: false), isTrue);
    });

    test('Top Rated (>= 8.5) and New Release (>= 2025) movies require subscription', () {
      const topRated = Movie(
        id: 't1',
        title: 'Masterpiece Film',
        synopsis: '',
        backdropUrl: '',
        posterUrl: '',
        genres: ['Drama'],
        rating: '9.1',
        year: '2020',
        maturityRating: 'UA 16+',
        duration: '2h 30m',
      );
      const newRelease = Movie(
        id: 'n1',
        title: 'Brand New Action',
        synopsis: '',
        backdropUrl: '',
        posterUrl: '',
        genres: ['Action'],
        rating: '7.2',
        year: '2026',
        maturityRating: 'UA 13+',
        duration: '2h 12m',
      );
      const explicitFree = Movie(
        id: 'f1',
        title: 'Free Premiere Highlight',
        synopsis: '',
        backdropUrl: '',
        posterUrl: '',
        genres: ['Comedy'],
        rating: '8.9',
        year: '2026',
        maturityRating: 'ALL',
        duration: '1h 45m',
        badge: 'FREE',
      );

      expect(SubscriptionAccess.requiresSubscription(topRated), isTrue);
      expect(SubscriptionAccess.lockBadgeLabel(topRated), equals('TOP RATED'));
      expect(SubscriptionAccess.canWatch(topRated, isVip: false), isFalse);
      expect(SubscriptionAccess.canWatch(topRated, isVip: true), isTrue);

      expect(SubscriptionAccess.requiresSubscription(newRelease), isTrue);
      expect(SubscriptionAccess.lockBadgeLabel(newRelease), equals('NEW'));
      expect(SubscriptionAccess.canWatch(newRelease, isVip: false), isFalse);
      expect(SubscriptionAccess.canWatch(newRelease, isVip: true), isTrue);

      expect(SubscriptionAccess.requiresSubscription(explicitFree), isFalse);
      expect(SubscriptionAccess.canWatch(explicitFree, isVip: false), isTrue);
    });

    test('Maps plan IDs to Aura Stream tier names', () {
      expect(SubscriptionAccess.planDisplayName('mobile_free'), equals('Mobile Free'));
      expect(SubscriptionAccess.planDisplayName('super'), equals('Super'));
      expect(SubscriptionAccess.planDisplayName('premium_4k'), equals('Premium 4K'));
      expect(SubscriptionAccess.isPremium4k('premium_4k'), isTrue);
      expect(SubscriptionAccess.isPremium4k('super'), isFalse);
    });

    test('Enforces no downgrade, no duplicate, and no shorter-cycle while active', () {
      final future = DateTime.now().add(const Duration(days: 60));
      final past = DateTime.now().subtract(const Duration(days: 1));

      // Active Premium 4K blocks Super & Mobile Free
      expect(
        SubscriptionAccess.validateTransition(
          isVip: true,
          currentPlan: 'premium_4k',
          currentCycle: 'quarterly',
          expiresAt: future,
          targetPlan: 'super',
          targetCycle: 'annual',
        ).allowed,
        isFalse,
      );
      expect(
        SubscriptionAccess.validateTransition(
          isVip: true,
          currentPlan: 'premium_4k',
          currentCycle: 'quarterly',
          expiresAt: future,
          targetPlan: 'mobile_free',
          targetCycle: 'quarterly',
        ).allowed,
        isFalse,
      );

      // Active Super (quarterly) blocks duplicate & monthly, allows annual & Premium 4K
      expect(
        SubscriptionAccess.validateTransition(
          isVip: true,
          currentPlan: 'super',
          currentCycle: 'quarterly',
          expiresAt: future,
          targetPlan: 'super',
          targetCycle: 'quarterly',
        ).allowed,
        isFalse,
      );
      expect(
        SubscriptionAccess.validateTransition(
          isVip: true,
          currentPlan: 'super',
          currentCycle: 'quarterly',
          expiresAt: future,
          targetPlan: 'super',
          targetCycle: 'monthly',
        ).allowed,
        isFalse,
      );
      expect(
        SubscriptionAccess.validateTransition(
          isVip: true,
          currentPlan: 'super',
          currentCycle: 'quarterly',
          expiresAt: future,
          targetPlan: 'super',
          targetCycle: 'annual',
        ).allowed,
        isTrue,
      );
      expect(
        SubscriptionAccess.validateTransition(
          isVip: true,
          currentPlan: 'super',
          currentCycle: 'quarterly',
          expiresAt: future,
          targetPlan: 'premium_4k',
          targetCycle: 'monthly',
        ).allowed,
        isTrue,
      );

      // Expired Premium 4K allows picking Super again
      expect(
        SubscriptionAccess.validateTransition(
          isVip: true,
          currentPlan: 'premium_4k',
          currentCycle: 'annual',
          expiresAt: past,
          targetPlan: 'super',
          targetCycle: 'monthly',
        ).allowed,
        isTrue,
      );
    });
  });
}
