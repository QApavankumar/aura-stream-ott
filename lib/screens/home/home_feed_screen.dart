import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/responsive/responsive_layout.dart';
import '../../core/router/route_names.dart';
import '../../core/utils/content_filter.dart';
import '../../core/utils/subscription_access.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/media_item.dart';
import '../../providers/auth_provider.dart';
import '../../providers/profile_provider.dart';
import '../../services/supabase_media_service.dart';
import '../../widgets/common/cinema_image.dart';
import '../../widgets/common/noir_states.dart';
import '../../widgets/common/responsive_hero_artwork.dart';
import '../../widgets/dialogs/vip_upgrade_dialog.dart';
import '../../widgets/feed/media_carousel_section.dart';
import '../../widgets/feed/modern_top_app_bar.dart';
import '../details/movie_detail_screen.dart';
import '../subscription/subscription_plans_screen.dart';

/// Shared notifier allowing Desktop navbar (`Home | Cinema`) to filter Home feed.
final ValueNotifier<String> homeFeedFilterNotifier = ValueNotifier<String>('Home');

/// Minimal Cinema Noir Responsive Home Screen Feed for Aura Stream.
/// - Responsive Hero Banner switching automatically between Desktop (16:9),
///   Tablet, and Mobile artwork with fallback chain.
/// - Reusable Supabase-driven content carousels across 12 curated categories.
/// - Live Watchlist toggle, Continue Watching sync & remove, loading skeletons,
///   and Realtime catalog refresh.
class HomeScreenFeed extends StatefulWidget {
  final bool showAppBar;
  final void Function(Movie item)? onMovieSelected;
  final void Function(Movie item)? onPlayMovie;
  final void Function(StoryHub hub)? onHubSelected;

  const HomeScreenFeed({
    super.key,
    this.showAppBar = true,
    this.onMovieSelected,
    this.onPlayMovie,
    this.onHubSelected,
  });

  @override
  State<HomeScreenFeed> createState() => _HomeScreenFeedState();
}

/// Backward compatibility alias.
typedef HomeFeedScreen = HomeScreenFeed;

class _HomeScreenFeedState extends State<HomeScreenFeed> {
  final SupabaseMediaService _mediaService = SupabaseMediaService();
  final PageController _heroPageCtrl = PageController();

  StreamSubscription? _moviesSubscription;
  Timer? _heroAutoTimer;
  bool _isLoading = true;
  String? _errorMessage;

  List<Movie> _heroMovies = [];
  List<Movie> _allMovies = [];
  List<Movie> _continueWatching = [];
  List<Movie> _top10 = [];
  Set<String> _watchlistIds = {};
  Map<String, dynamic> _homepageConfig = {};
  int _heroIndex = 0;
  String? _loadedProfileId;

  @override
  void initState() {
    super.initState();
    homeFeedFilterNotifier.addListener(_onFilterChanged);
    _loadedProfileId = context.read<ProfileProvider>().activeProfile?.id;
    _loadFeedData();
    _initRealtimeStream();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final currentProfileId =
        context.watch<ProfileProvider>().activeProfile?.id;
    if (currentProfileId != _loadedProfileId) {
      _loadedProfileId = currentProfileId;
      _loadFeedData(silent: true);
    }
  }

  void _onFilterChanged() {
    if (mounted) setState(() {});
  }

  void _initRealtimeStream() {
    final stream = _mediaService.watchMovies();
    if (stream != null) {
      _moviesSubscription = stream.listen((_) {
        _loadFeedData(silent: true);
      });
    }
  }

  Future<void> _loadFeedData({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final profile = context.read<ProfileProvider>().activeProfile;
      final profileId = profile?.id;

      final results = await Future.wait([
        _mediaService.fetchHeroMovies(limit: 8),
        _mediaService.fetchMovies(limit: 100),
        _mediaService.fetchTop10(),
        _mediaService.fetchHomepageConfig(),
        if (profileId != null)
          _mediaService.fetchContinueWatching(profileId: profileId)
        else
          Future.value(<Movie>[]),
        if (profileId != null)
          _mediaService.fetchWatchlist(profileId: profileId)
        else
          Future.value(<Movie>[]),
      ]);

      if (!mounted) return;
      final config = results[3] as Map<String, dynamic>;
      final maxHero = (config['max_hero_items'] as num?)?.toInt() ?? 5;
      final watchlist = results[5] as List<Movie>;

      setState(() {
        _homepageConfig = config;
        _heroMovies = (results[0] as List<Movie>).take(maxHero.clamp(1, 10)).toList();
        _allMovies = results[1] as List<Movie>;
        _top10 = results[2] as List<Movie>;
        _continueWatching = results[4] as List<Movie>;
        _watchlistIds = watchlist.map((m) => m.id).toSet();
        if (_heroIndex >= _heroMovies.length) _heroIndex = 0;
        _isLoading = false;
      });
      _startHeroAutoScroll();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not load Aura Stream catalog. Please retry.';
        _isLoading = false;
      });
    }
  }

  void _startHeroAutoScroll() {
    _heroAutoTimer?.cancel();
    if (_heroMovies.length <= 1) return;
    _heroAutoTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || !_heroPageCtrl.hasClients || _heroMovies.length <= 1) {
        return;
      }
      final nextIndex = (_heroIndex + 1) % _heroMovies.length;
      _heroPageCtrl.animateToPage(
        nextIndex,
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  void _jumpToHeroSlide(int index, int count) {
    if (count <= 1 || !_heroPageCtrl.hasClients) return;
    final target = ((index % count) + count) % count;
    _heroPageCtrl.animateToPage(
      target,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
    _startHeroAutoScroll();
  }

  @override
  void dispose() {
    _heroAutoTimer?.cancel();
    homeFeedFilterNotifier.removeListener(_onFilterChanged);
    _moviesSubscription?.cancel();
    _heroPageCtrl.dispose();
    super.dispose();
  }

  Future<void> _playMovie(Movie movie) async {
    final auth = context.read<AuthProvider>();
    if (!SubscriptionAccess.canWatch(movie, isVip: auth.isVip)) {
      final unlocked = await VipUpgradeDialog.show(
        context,
        titleContext: movie.title,
        reasonLabel: SubscriptionAccess.lockReason(movie),
      );
      if (!unlocked || !mounted) return;
    }
    if (widget.onPlayMovie != null) {
      widget.onPlayMovie!(movie);
      return;
    }
    context.push(RouteNames.player, extra: movie);
  }

  List<Movie> _applyActiveFilters(List<Movie> source) {
    final profile = context.read<ProfileProvider>().activeProfile;
    final activePill = homeFeedFilterNotifier.value;

    Iterable<Movie> list = ContentFilter.filterMovies(source, profile);
    if (activePill == 'Cinema') {
      list = list.where((m) =>
          m.isPopular4k ||
          m.genres.any((g) =>
              g.toLowerCase().contains('drama') ||
              g.toLowerCase().contains('action') ||
              g.toLowerCase().contains('sci-fi')));
    }
    return list.toList();
  }

  void _openDetails(Movie movie) {
    if (widget.onMovieSelected != null) {
      widget.onMovieSelected!(movie);
      return;
    }
    try {
      context.push('/movie/${movie.id}', extra: movie);
    } catch (_) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => MovieDetailScreen(item: movie)),
      );
    }
  }

  Future<void> _toggleWatchlist(Movie movie) async {
    final profile = context.read<ProfileProvider>().activeProfile;
    if (profile == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select a profile to manage Watchlist.')),
      );
      return;
    }
    final added = await _mediaService.toggleWatchlist(
      profileId: profile.id,
      movieId: movie.id,
    );
    if (!mounted) return;
    setState(() {
      if (added) {
        _watchlistIds.add(movie.id);
      } else {
        _watchlistIds.remove(movie.id);
      }
    });
  }

  Future<void> _removeContinueWatching(Movie movie) async {
    final profile = context.read<ProfileProvider>().activeProfile;
    if (profile == null) return;
    setState(() {
      _continueWatching.removeWhere((m) => m.id == movie.id);
    });
    await _mediaService.removeFromContinueWatching(
      profileId: profile.id,
      movieId: movie.id,
    );
  }

  List<Movie> _filterByGenres(List<Movie> source, List<String> keywords) {
    final lower = keywords.map((k) => k.toLowerCase()).toList();
    return source.where((m) {
      final genresLower = m.genres.map((g) => g.toLowerCase()).toList();
      return lower.any((k) => genresLower.any((g) => g.contains(k)));
    }).toList();
  }

  List<({String title, List<Movie> items, bool isLandscape})> _buildCarousels() {
    final showLiveRail = _homepageConfig['show_live_tv_rail'] != false;
    final movies = _applyActiveFilters(_allMovies)
        .where((m) => showLiveRail || !m.isLiveMatch)
        .toList();
    final showTrending = _homepageConfig['show_trending_rail'] != false;
    final trending = movies
        .where((m) => m.isHero || m.isFeatured || m.isPopular4k)
        .toList();
    final popular = movies.where((m) => m.isPopular4k).toList();
    final kids = movies
        .where((m) =>
            m.maturityRating.toUpperCase() == 'ALL' ||
            m.maturityRating.toUpperCase().contains('7+') ||
            m.genres.any((g) =>
                g.toLowerCase().contains('family') ||
                g.toLowerCase().contains('kids') ||
                g.toLowerCase().contains('animation')))
        .toList();
    final originals = movies
        .where((m) =>
            m.isVip ||
            (m.badge ?? '').toLowerCase().contains('original') ||
            m.genres.any((g) => g.toLowerCase().contains('original')))
        .toList();

    final recommended = movies.reversed.toList();

    final sections = <({String title, List<Movie> items, bool isLandscape})>[
      if (showTrending)
        (
          title: 'Trending Now',
          items: trending.isNotEmpty ? trending : movies.take(10).toList(),
          isLandscape: false,
        ),
      if (_continueWatching.isNotEmpty)
        (
          title: 'Continue Watching',
          items: _applyActiveFilters(_continueWatching),
          isLandscape: true,
        ),
      (
        title: 'Popular Movies',
        items: popular.isNotEmpty ? popular : movies.take(12).toList(),
        isLandscape: false,
      ),
      (
        title: 'Recently Added',
        items: movies,
        isLandscape: false,
      ),
      (
        title: 'Recommended For You',
        items: recommended,
        isLandscape: false,
      ),
      (
        title: 'Top Rated',
        items: _applyActiveFilters(_top10),
        isLandscape: false,
      ),
      (
        title: 'Action & Adventure',
        items: _filterByGenres(movies, ['action', 'adventure', 'sci-fi']),
        isLandscape: false,
      ),
      (
        title: 'Comedy',
        items: _filterByGenres(movies, ['comedy']),
        isLandscape: false,
      ),
      (
        title: 'Drama',
        items: _filterByGenres(movies, ['drama', 'history', 'epic']),
        isLandscape: false,
      ),
      (
        title: 'Thriller',
        items: _filterByGenres(movies, ['thriller', 'mystery', 'crime']),
        isLandscape: false,
      ),
      (
        title: 'Original Content',
        items: originals,
        isLandscape: false,
      ),
      (
        title: 'Kids & Family',
        items: kids,
        isLandscape: false,
      ),
    ];

    return sections.where((s) => s.items.isNotEmpty).toList();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = size.width;
    final hPad = ResponsiveLayout.horizontalPadding(width);
    final isMobile = ResponsiveLayout.isMobile(width);
    final heroHeight = ResponsiveLayout.heroHeight(width, size.height);

    if (_isLoading) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: ListView(
          padding: EdgeInsets.zero,
          children: [
            NoirSkeletonBox(
              width: width,
              height: heroHeight,
              borderRadius: BorderRadius.zero,
            ),
            const SizedBox(height: 28),
            NoirCarouselSkeleton(
              cardWidth: ResponsiveLayout.posterCardWidth(width),
              cardHeight: ResponsiveLayout.posterCardWidth(width) * 1.48,
              padding: EdgeInsets.symmetric(horizontal: hPad),
            ),
            const SizedBox(height: 28),
            NoirCarouselSkeleton(
              cardWidth: ResponsiveLayout.posterCardWidth(width),
              cardHeight: ResponsiveLayout.posterCardWidth(width) * 1.48,
              padding: EdgeInsets.symmetric(horizontal: hPad),
            ),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: NoirErrorView(
          message: _errorMessage!,
          onRetry: _loadFeedData,
        ),
      );
    }

    if (_allMovies.isEmpty && _heroMovies.isEmpty) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: NoirEmptyState(
          icon: Icons.movie_creation_outlined,
          title: 'Catalog is empty',
          subtitle:
              'Add movies or series inside the Admin Portal (/admin) to populate Aura Stream.',
          actionLabel: 'Reload Catalog',
          onAction: _loadFeedData,
        ),
      );
    }

    final heroSlides =
        _heroMovies.isNotEmpty ? _heroMovies : [_allMovies.first];
    final carousels = _buildCarousels();

    return Scaffold(
      backgroundColor: AppColors.background,
      body: RefreshIndicator(
        color: AppColors.noirWhite,
        backgroundColor: AppColors.surfaceDark,
        onRefresh: () => _loadFeedData(),
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            if (widget.showAppBar)
              SliverToBoxAdapter(
                child: ModernTopAppBar(
                  onSearch: (_) {},
                ),
              ),

            // 1. Responsive Hero Section
            SliverToBoxAdapter(
              child: SizedBox(
                height: heroHeight,
                child: Stack(
                  children: [
                    PageView.builder(
                      controller: _heroPageCtrl,
                      itemCount: heroSlides.length,
                      onPageChanged: (i) {
                        setState(() => _heroIndex = i);
                        _startHeroAutoScroll();
                      },
                      itemBuilder: (context, idx) {
                        final movie = heroSlides[idx];
                        return _HeroSlideView(
                          movie: movie,
                          isMobile: isMobile,
                          hPad: hPad,
                          hasThumbStrip: heroSlides.length > 1,
                          isInWatchlist: _watchlistIds.contains(movie.id),
                          onPlay: () => _playMovie(movie),
                          onInfo: () => _openDetails(movie),
                          onToggleWatchlist: () => _toggleWatchlist(movie),
                        );
                      },
                    ),

                    // Mobile Top Overlay: Brand wordmark + Upgrade pill
                    if (isMobile && !widget.showAppBar)
                      Positioned(
                        top: MediaQuery.of(context).padding.top + 10,
                        left: hPad,
                        right: hPad,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'AURA',
                              style: AppTypography.brandLogo(
                                fontSize: 18,
                                letterSpacing: 4,
                              ),
                            ),
                            Builder(
                              builder: (ctx) {
                                final auth = ctx.watch<AuthProvider>();
                                final isPrem = auth.isVip &&
                                    SubscriptionAccess.isPremium4k(
                                        auth.subscriptionPlan);
                                return GestureDetector(
                                  onTap: () =>
                                      ctx.push(RouteNames.subscribe),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      gradient:
                                          isPrem ? null : kUpgradeGradient,
                                      color: isPrem
                                          ? kUpgradeAmber.withValues(alpha: 0.2)
                                          : null,
                                      borderRadius: BorderRadius.circular(999),
                                      border: isPrem
                                          ? Border.all(color: kUpgradeAmber)
                                          : null,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          isPrem
                                              ? Icons.workspace_premium_rounded
                                              : Icons.auto_awesome_rounded,
                                          size: 13,
                                          color: isPrem
                                              ? kUpgradeAmber
                                              : Colors.white,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          !auth.isVip
                                              ? 'Upgrade'
                                              : isPrem
                                                  ? 'Premium'
                                                  : 'Upgrade 4K',
                                          style: TextStyle(
                                            color: isPrem
                                                ? kUpgradeAmber
                                                : Colors.white,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),

                    // Compact Bottom-Right Hero Thumbnail Carousel Strip (`< [thumbs] >`)
                    if (heroSlides.length > 1)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: isMobile ? 12 : 20,
                        child: MaxContentWidth(
                          child: Align(
                            alignment: Alignment.bottomRight,
                            child: Padding(
                              padding: EdgeInsets.symmetric(horizontal: hPad),
                              child: _HeroThumbnailStrip(
                                slides: heroSlides,
                                activeIndex: _heroIndex,
                                screenWidth: width,
                                onSelectIndex: (idx) =>
                                    _jumpToHeroSlide(idx, heroSlides.length),
                                onPrev: () => _jumpToHeroSlide(
                                    _heroIndex - 1, heroSlides.length),
                                onNext: () => _jumpToHeroSlide(
                                    _heroIndex + 1, heroSlides.length),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),

            // 2. Reusable Supabase-Driven Content Carousels
            SliverToBoxAdapter(
              child: MaxContentWidth(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_homepageConfig['maintenance_mode'] == true)
                      Padding(
                        padding: EdgeInsets.fromLTRB(hPad, 14, hPad, 0),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceDark,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.kidsModeAmber.withValues(alpha: 0.6),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.engineering_rounded,
                                color: AppColors.kidsModeAmber,
                                size: 20,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Scheduled Platform Maintenance: Catalog updates are in progress.',
                                  style: AppTypography.bodySmall.copyWith(
                                    color: AppColors.noirWhite,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    ...carousels.map(
                      (section) => MediaCarouselSection(
                        title: section.title,
                        items: section.items,
                        isLandscape: section.isLandscape,
                        watchlistIds: _watchlistIds,
                        onMovieTap: _openDetails,
                        onPlayTap: _playMovie,
                        onWatchlistToggle: _toggleWatchlist,
                        onRemoveContinueWatching:
                            section.title == 'Continue Watching'
                                ? _removeContinueWatching
                                : null,
                      ),
                    ),
                    SizedBox(height: isMobile ? 110 : 48),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroSlideView extends StatelessWidget {
  final Movie movie;
  final bool isMobile;
  final double hPad;
  final bool hasThumbStrip;
  final bool isInWatchlist;
  final VoidCallback onPlay;
  final VoidCallback onInfo;
  final VoidCallback onToggleWatchlist;

  const _HeroSlideView({
    required this.movie,
    required this.isMobile,
    required this.hPad,
    required this.hasThumbStrip,
    required this.isInWatchlist,
    required this.onPlay,
    required this.onInfo,
    required this.onToggleWatchlist,
  });

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final auth = context.watch<AuthProvider>();
    final isLocked = !SubscriptionAccess.canWatch(movie, isVip: auth.isVip);
    final contentMaxWidth = isMobile
        ? double.infinity
        : (width < 1024 ? 420.0 : 600.0);

    return Stack(
      fit: StackFit.expand,
      children: [
        ResponsiveHeroArtwork(movie: movie),
        MaxContentWidth(
          child: Align(
            alignment: Alignment.bottomLeft,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                hPad,
                20,
                hPad,
                isMobile && hasThumbStrip ? 52 : 26,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: contentMaxWidth,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Featured + Subscription pill row
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: AppColors.glassBorderBright),
                          ),
                          child: Text(
                            (movie.badge ?? '').isNotEmpty
                                ? movie.badge!.toUpperCase()
                                : 'FEATURED PREMIERE',
                            style: AppTypography.badge.copyWith(
                              color: AppColors.noirWhite,
                              fontSize: 10,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ),
                        if (isLocked)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              gradient: kUpgradeGradient,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.lock_rounded,
                                    size: 11, color: Colors.black),
                                const SizedBox(width: 4),
                                Text(
                                  SubscriptionAccess.lockBadgeLabel(movie),
                                  style: AppTypography.badge.copyWith(
                                    color: Colors.black,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    Text(
                      movie.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.h1.copyWith(
                        fontSize: isMobile ? 28 : 42,
                        height: 1.08,
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Metadata row
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '★ ${movie.rating}',
                          style: AppTypography.bodySmall.copyWith(
                            color: AppColors.noirWhite,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Text('•',
                            style: TextStyle(color: AppColors.textMuted)),
                        Text(movie.year, style: AppTypography.bodySmall),
                        const Text('•',
                            style: TextStyle(color: AppColors.textMuted)),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: AppColors.glassBorder),
                          ),
                          child: Text(
                            movie.maturityRating,
                            style: AppTypography.badge.copyWith(fontSize: 10),
                          ),
                        ),
                        const Text('•',
                            style: TextStyle(color: AppColors.textMuted)),
                        Text(movie.duration, style: AppTypography.bodySmall),
                        if (movie.genres.isNotEmpty) ...[
                          const Text('•',
                              style: TextStyle(color: AppColors.textMuted)),
                          Text(
                            movie.genres.take(2).join(' / '),
                            style: AppTypography.bodySmall,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),

                    Text(
                      movie.synopsis,
                      maxLines: isMobile ? 2 : 3,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyMedium.copyWith(
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                    ),
                    const SizedBox(height: 18),

                    // CTAs (Play Now + More Info + Watchlist)
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: isLocked
                                ? kUpgradeAmber
                                : AppColors.noirWhite,
                            foregroundColor: AppColors.background,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          onPressed: onPlay,
                          icon: Icon(
                            isLocked
                                ? Icons.lock_open_rounded
                                : Icons.play_arrow_rounded,
                            size: 20,
                          ),
                          label: Text(
                            isLocked ? 'Subscribe to Watch' : 'Play Now',
                            style: AppTypography.button.copyWith(
                              color: AppColors.background,
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.noirWhite,
                            backgroundColor: Colors.black.withValues(alpha: 0.5),
                            side: const BorderSide(
                                color: AppColors.glassBorderBright),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          onPressed: onInfo,
                          icon: const Icon(Icons.info_outline_rounded, size: 18),
                          label: const Text('More Info'),
                        ),
                        IconButton.outlined(
                          tooltip: isInWatchlist
                              ? 'In Watchlist'
                              : 'Add to Watchlist',
                          style: IconButton.styleFrom(
                            foregroundColor: AppColors.noirWhite,
                            backgroundColor: isInWatchlist
                                ? AppColors.noirWhite.withValues(alpha: 0.2)
                                : Colors.black.withValues(alpha: 0.45),
                            side: const BorderSide(
                                color: AppColors.glassBorderBright),
                          ),
                          onPressed: onToggleWatchlist,
                          icon: Icon(
                            isInWatchlist
                                ? Icons.bookmark_rounded
                                : Icons.bookmark_add_outlined,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HeroThumbnailStrip extends StatefulWidget {
  final List<Movie> slides;
  final int activeIndex;
  final double screenWidth;
  final ValueChanged<int> onSelectIndex;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  const _HeroThumbnailStrip({
    required this.slides,
    required this.activeIndex,
    required this.screenWidth,
    required this.onSelectIndex,
    required this.onPrev,
    required this.onNext,
  });

  @override
  State<_HeroThumbnailStrip> createState() => _HeroThumbnailStripState();
}

class _HeroThumbnailStripState extends State<_HeroThumbnailStrip> {
  final ScrollController _scrollCtrl = ScrollController();

  double get _thumbWidth {
    if (widget.screenWidth >= 1024) return 68;
    if (widget.screenWidth >= 768) return 54;
    return 44;
  }

  double get _thumbHeight {
    if (widget.screenWidth >= 1024) return 40;
    if (widget.screenWidth >= 768) return 32;
    return 26;
  }

  double get _gap => widget.screenWidth >= 768 ? 6 : 4;

  @override
  void didUpdateWidget(covariant _HeroThumbnailStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeIndex != widget.activeIndex) {
      _scrollToActive();
    }
  }

  void _scrollToActive() {
    if (!mounted ||
        !_scrollCtrl.hasClients ||
        !_scrollCtrl.position.hasContentDimensions) {
      return;
    }
    final itemExtent = _thumbWidth + _gap;
    final viewport = _scrollCtrl.position.viewportDimension;
    final desiredOffset =
        (widget.activeIndex * itemExtent) - (viewport / 2) + (_thumbWidth / 2);
    final clamped =
        desiredOffset.clamp(0.0, _scrollCtrl.position.maxScrollExtent);
    _scrollCtrl.animateTo(
      clamped,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = widget.screenWidth < 768;
    final visibleThumbs = widget.slides.length.clamp(1, isCompact ? 3 : 4);
    final maxListWidth =
        (visibleThumbs * _thumbWidth) + ((visibleThumbs - 1) * _gap);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isCompact ? 4 : 6,
        vertical: isCompact ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.14),
          width: 0.9,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StripArrow(
            icon: Icons.chevron_left_rounded,
            compact: isCompact,
            onTap: widget.onPrev,
          ),
          SizedBox(width: isCompact ? 3 : 5),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: maxListWidth,
              maxHeight: _thumbHeight,
            ),
            child: ListView.separated(
              controller: _scrollCtrl,
              shrinkWrap: true,
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: widget.slides.length,
              separatorBuilder: (_, __) => SizedBox(width: _gap),
              itemBuilder: (context, index) {
                final slide = widget.slides[index];
                final active = index == widget.activeIndex;
                final imgUrl = slide.heroArtworkForWidth(1280);
                return MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => widget.onSelectIndex(index),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: _thumbWidth,
                      height: _thumbHeight,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: active
                              ? AppColors.noirWhite
                              : Colors.white.withValues(alpha: 0.18),
                          width: active ? 1.8 : 0.8,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4.5),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            CinemaImage(
                              imageUrl: imgUrl,
                              fit: BoxFit.cover,
                            ),
                            if (!active)
                              Container(
                                color: Colors.black.withValues(alpha: 0.36),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          SizedBox(width: isCompact ? 3 : 5),
          _StripArrow(
            icon: Icons.chevron_right_rounded,
            compact: isCompact,
            onTap: widget.onNext,
          ),
        ],
      ),
    );
  }
}

class _StripArrow extends StatelessWidget {
  final IconData icon;
  final bool compact;
  final VoidCallback onTap;

  const _StripArrow({
    required this.icon,
    required this.compact,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final size = compact ? 20.0 : 24.0;
    return Material(
      color: Colors.white.withValues(alpha: 0.12),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(
            icon,
            color: AppColors.noirWhite,
            size: compact ? 15 : 18,
          ),
        ),
      ),
    );
  }
}
