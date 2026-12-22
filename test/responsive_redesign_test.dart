import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:aura_stream/core/responsive/responsive_layout.dart';
import 'package:aura_stream/models/media_item.dart';
import 'package:aura_stream/providers/auth_provider.dart';
import 'package:aura_stream/providers/profile_provider.dart';
import 'package:aura_stream/screens/details/movie_detail_screen.dart';
import 'package:aura_stream/widgets/common/responsive_hero_artwork.dart';
import 'package:aura_stream/widgets/dialogs/vip_upgrade_dialog.dart';
import 'package:aura_stream/widgets/feed/media_carousel_section.dart';
import 'package:aura_stream/widgets/feed/noir_media_card.dart';

void main() {
  const sampleMovie = Movie(
    id: 'mov_1',
    title: 'Chrono Horizon: Void Odyssey',
    synopsis: 'A cinematic voyage across the edge of deep orbit.',
    backdropUrl: 'https://example.com/desktop-hero.jpg',
    posterUrl: 'https://example.com/poster.jpg',
    tabletHeroUrl: 'https://example.com/tablet-hero.jpg',
    mobileHeroUrl: 'https://example.com/mobile-hero.jpg',
    genres: ['Sci-Fi', 'Action'],
    rating: '9.4',
    year: '2026',
    maturityRating: '16+',
    duration: '2h 18m',
    isVip: true,
    progress: 0.45,
  );

  group('ResponsiveLayout Breakpoints & Hero Selection', () {
    test('Breakpoints classify 320..1920 cleanly', () {
      expect(ResponsiveLayout.isMobile(320), isTrue);
      expect(ResponsiveLayout.isMobile(430), isTrue);
      expect(ResponsiveLayout.isTablet(768), isTrue);
      expect(ResponsiveLayout.isDesktop(1024), isTrue);
      expect(ResponsiveLayout.isDesktop(1920), isTrue);
      expect(ResponsiveLayout.gridColumns(320), equals(2));
      expect(ResponsiveLayout.gridColumns(768), equals(4));
      expect(ResponsiveLayout.gridColumns(1366), equals(6));
    });

    test('Hero artwork selects device-specific image with fallback', () {
      expect(
        sampleMovie.heroArtworkForWidth(375),
        equals('https://example.com/mobile-hero.jpg'),
      );
      expect(
        sampleMovie.heroArtworkForWidth(768),
        equals('https://example.com/tablet-hero.jpg'),
      );
      expect(
        sampleMovie.heroArtworkForWidth(1366),
        equals('https://example.com/desktop-hero.jpg'),
      );

      const fallbackOnly = Movie(
        id: 'mov_2',
        title: 'Fallback Film',
        synopsis: 'Test',
        backdropUrl: 'https://example.com/main-banner.jpg',
        posterUrl: 'https://example.com/poster.jpg',
        genres: ['Drama'],
        rating: '8.5',
        year: '2025',
        maturityRating: '13+',
        duration: '1h 55m',
      );
      expect(
        fallbackOnly.heroArtworkForWidth(375),
        equals('https://example.com/main-banner.jpg'),
      );
      expect(
        fallbackOnly.heroArtworkForWidth(768),
        equals('https://example.com/main-banner.jpg'),
      );
    });
  });

  group('Noir Responsive UI Render Tests Across 7 Viewports', () {
    const widths = [320.0, 375.0, 430.0, 768.0, 1024.0, 1366.0, 1920.0];
    const renderMovie = Movie(
      id: 'mov_render',
      title: 'Chrono Horizon: Void Odyssey',
      synopsis: 'A cinematic voyage across the edge of deep orbit.',
      backdropUrl: '',
      posterUrl: '',
      genres: ['Sci-Fi', 'Action'],
      rating: '9.4',
      year: '2026',
      maturityRating: '16+',
      duration: '2h 18m',
      isVip: true,
      progress: 0.45,
    );

    for (final w in widths) {
      testWidgets('Renders Noir carousel & card cleanly at ${w.toInt()}px',
          (tester) async {
        tester.view.physicalSize = Size(w, 840);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => AuthProvider()),
              ChangeNotifierProvider(create: (_) => ProfileProvider()),
            ],
            child: MaterialApp(
              theme: ThemeData.dark(),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: MaxContentWidth(
                    child: Column(
                      children: [
                        SizedBox(
                          height: ResponsiveLayout.heroHeight(w, 840),
                          child: const ResponsiveHeroArtwork(movie: renderMovie),
                        ),
                        MediaCarouselSection(
                          title: 'Trending Now',
                          items: const [renderMovie],
                          onMovieTap: (_) {},
                        ),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: NoirMediaCard(
                            movie: renderMovie,
                            width: ResponsiveLayout.posterCardWidth(w),
                            height: ResponsiveLayout.posterCardWidth(w) * 1.48,
                            onTap: () {},
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Trending Now'), findsOneWidget);
        expect(find.text('Chrono Horizon: Void Odyssey'), findsWidgets);
        expect(tester.takeException(), isNull);
      });
    }

    for (final w in const [320.0, 768.0, 1366.0]) {
      testWidgets('Renders MovieDetailScreen cleanly at ${w.toInt()}px',
          (tester) async {
        tester.view.physicalSize = Size(w, 840);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => AuthProvider()),
              ChangeNotifierProvider(create: (_) => ProfileProvider()),
            ],
            child: const MaterialApp(
              home: MovieDetailScreen(item: renderMovie),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Chrono Horizon: Void Odyssey'), findsOneWidget);
        expect(find.text('Subscribe to Watch'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Renders free MovieDetailScreen with Play Now CTA', (tester) async {
      const freeClassic = Movie(
        id: 'mov_free',
        title: 'Vintage Classic',
        synopsis: 'Free catalog movie test.',
        backdropUrl: '',
        posterUrl: '',
        genres: ['Drama'],
        rating: '7.4',
        year: '2021',
        maturityRating: 'UA 13+',
        duration: '1h 58m',
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => ProfileProvider()),
          ],
          child: const MaterialApp(
            home: MovieDetailScreen(item: freeClassic),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Play Now'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('VipUpgradeDialog guides Guest users clearly to Sign In', (tester) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => ProfileProvider()),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: VipUpgradeDialog(
                titleContext: 'Chandramukhi',
                reasonLabel: 'Top Rated (8.5 IMDb)',
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Sign in required to subscribe'), findsOneWidget);
      expect(find.text('Sign In to Subscribe'), findsOneWidget);
      expect(find.text('Create Free Account'), findsOneWidget);
      expect(find.text('View All Plans (Monthly / Quarterly / Annual)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
