import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import '../player/video_player_screen.dart';
import '../subscription/subscription_plans_screen.dart';

/// Minimal Cinema Noir Movie & Series Detail Screen for Aura Stream.
/// - Top-weighted hero artwork (`Alignment(0, -0.78)`) so actor faces & heads are never cropped.
/// - Side-by-side Poster + Metadata + Compact CTAs on Tablet/Desktop (>= 768 px).
/// - Touch-friendly full-width stack on Mobile (< 768 px).
/// - Integrated Watchlist, Trailer preview, Season/Episode selector, and MediaCarouselSection recommendations.
class MovieDetailScreen extends StatefulWidget {
  final Movie? item;
  final String? movieId;
  final void Function(Movie item)? onPlayPressed;

  const MovieDetailScreen({
    super.key,
    this.item,
    this.movieId,
    this.onPlayPressed,
  });

  @override
  State<MovieDetailScreen> createState() => _MovieDetailScreenState();
}

class _MovieDetailScreenState extends State<MovieDetailScreen> {
  final ScrollController _scrollCtrl = ScrollController();

  Movie? _resolvedMovie;
  bool _isLoading = false;
  int _selectedSeasonIndex = 0;
  bool _isInWatchlist = false;
  List<Movie> _moreLikeThis = [];
  List<Season> _cloudSeasons = [];

  @override
  void initState() {
    super.initState();
    if (widget.item != null) {
      _resolvedMovie = widget.item;
      _loadRecommendations();
      _checkCloudWatchlist();
      _loadCloudSeasons();
    } else if (widget.movieId != null) {
      _loadMovieById(widget.movieId!);
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadCloudSeasons() async {
    final movie = _resolvedMovie;
    if (movie == null) return;
    final seasons =
        await SupabaseMediaService().fetchSeasonsWithEpisodes(movie.id);
    if (mounted) {
      setState(() {
        _cloudSeasons = seasons;
        _selectedSeasonIndex = 0;
      });
    }
  }

  Future<void> _checkCloudWatchlist() async {
    final movie = _resolvedMovie;
    if (movie == null) return;
    try {
      final profile = context.read<ProfileProvider>().activeProfile;
      if (profile != null) {
        final isSaved = await SupabaseMediaService().isMovieInWatchlist(
          profileId: profile.id,
          movieId: movie.id,
        );
        if (mounted) {
          setState(() => _isInWatchlist = isSaved);
        }
      }
    } catch (_) {}
  }

  Future<void> _loadRecommendations() async {
    try {
      final movies = await SupabaseMediaService().fetchMovies(limit: 24);
      if (!mounted) return;
      final profile = context.read<ProfileProvider>().activeProfile;
      final filtered = ContentFilter.filterMovies(movies, profile);
      setState(() {
        _moreLikeThis = filtered
            .where((m) => m.id != _resolvedMovie?.id)
            .take(12)
            .toList();
      });
    } catch (_) {}
  }

  Future<void> _loadMovieById(String id) async {
    setState(() => _isLoading = true);
    final found = await SupabaseMediaService().fetchMovieById(id);

    if (mounted) {
      setState(() {
        _resolvedMovie = found;
        _isLoading = false;
      });
      _loadRecommendations();
      _checkCloudWatchlist();
      _loadCloudSeasons();
    }
  }

  void _selectRelatedMovie(Movie movie) {
    setState(() {
      _resolvedMovie = movie;
      _cloudSeasons = [];
      _isInWatchlist = false;
    });
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.animateTo(
        0,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
    _loadRecommendations();
    _checkCloudWatchlist();
    _loadCloudSeasons();
  }

  Future<void> _playMovie([Movie? movie]) async {
    final target = movie ?? _resolvedMovie;
    if (target == null) return;

    final auth = context.read<AuthProvider>();
    if (!SubscriptionAccess.canWatch(target, isVip: auth.isVip)) {
      final unlocked = await VipUpgradeDialog.show(
        context,
        titleContext: target.title,
        reasonLabel: SubscriptionAccess.lockReason(target),
      );
      if (!unlocked || !mounted) return;
    }

    if (widget.onPlayPressed != null) {
      widget.onPlayPressed!(target);
    } else {
      if (target.id == _resolvedMovie?.id && _seasons.isNotEmpty) {
        final allEntries = <PlayerPlaylistEntry>[];
        for (final s in _seasons) {
          for (final ep in s.episodes) {
            final url = (ep.videoUrl ?? '').trim();
            if (url.isEmpty) continue;
            allEntries.add(PlayerPlaylistEntry(
              title: '${target.title} • ${ep.title}',
              subtitle:
                  'S${s.seasonNumber} : E${ep.episodeNumber} • ${ep.duration}',
              videoUrl: url,
              thumbnailUrl: ep.thumbnailUrl.isNotEmpty
                  ? ep.thumbnailUrl
                  : target.backdropUrl,
              seasonNumber: s.seasonNumber,
              episodeNumber: ep.episodeNumber,
            ));
          }
        }
        if (allEntries.isNotEmpty) {
          var startIndex = 0;
          final profile = context.read<ProfileProvider>().activeProfile;
          if (profile != null) {
            final state = await SupabaseMediaService().fetchWatchState(
              profileId: profile.id,
              movieId: target.id,
            );
            if (!mounted) return;
            if (state != null &&
                state.seasonNumber != null &&
                state.episodeNumber != null) {
              final idx = allEntries.indexWhere((e) =>
                  e.seasonNumber == state.seasonNumber &&
                  e.episodeNumber == state.episodeNumber);
              if (idx >= 0) startIndex = idx;
            }
          }
          try {
            context.push(
              RouteNames.player,
              extra: PlayerLaunchArgs(
                movieId: target.id,
                playlist: allEntries,
                initialIndex: startIndex,
              ),
            );
            return;
          } catch (_) {}
        }
      }
      try {
        context.push(RouteNames.player, extra: target);
      } catch (_) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.surfaceDark,
            content: Text('Starting player for "${target.title}"...'),
          ),
        );
      }
    }
  }

  List<Season> get _seasons {
    if (_cloudSeasons.isNotEmpty) return _cloudSeasons;
    final item = _resolvedMovie;
    if (item != null && item.seasons.isNotEmpty) return item.seasons;
    return [];
  }

  Future<void> _toggleWatchlist([Movie? target]) async {
    final movie = target ?? _resolvedMovie;
    if (movie == null) return;

    final isCurrent = movie.id == _resolvedMovie?.id;
    if (isCurrent) {
      setState(() => _isInWatchlist = !_isInWatchlist);
    }

    final profile = context.read<ProfileProvider>().activeProfile;
    if (profile != null) {
      final result = await SupabaseMediaService().toggleWatchlist(
        profileId: profile.id,
        movieId: movie.id,
      );
      if (mounted && isCurrent) {
        setState(() => _isInWatchlist = result);
      }
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppColors.surfaceDark,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: AppColors.glassBorderBright, width: 0.8),
        ),
        content: Text(
          _isInWatchlist ? 'Added to your Watchlist' : 'Removed from Watchlist',
          style:
              const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showTrailerDialog(Movie media) {
    final playableTrailer = Movie(
      id: '${media.id}_trailer',
      title: '${media.title} (Trailer)',
      synopsis: media.synopsis,
      backdropUrl: media.resolvedTrailerThumb,
      posterUrl: media.posterUrl,
      genres: media.genres,
      rating: media.rating,
      year: media.year,
      maturityRating: media.maturityRating,
      duration: 'Trailer',
      videoUrl: (media.trailerUrl != null && media.trailerUrl!.trim().isNotEmpty)
          ? media.trailerUrl!.trim()
          : media.videoUrl,
    );

    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.88),
      builder: (context) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 720),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              color: AppColors.surfaceDark,
              border:
                  Border.all(color: AppColors.glassBorderBright, width: 1.0),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(17),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    children: [
                      AspectRatio(
                        aspectRatio: 16 / 9,
                        child: CinemaImage(
                          imageUrl: media.resolvedTrailerThumb,
                          fit: BoxFit.cover,
                          alignment: const Alignment(0, -0.5),
                        ),
                      ),
                      Positioned.fill(
                        child: Container(
                          color: Colors.black.withValues(alpha: 0.35),
                          child: Center(
                            child: InkWell(
                              onTap: () {
                                Navigator.pop(context);
                                _playMovie(playableTrailer);
                              },
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                width: 64,
                                height: 64,
                                decoration: const BoxDecoration(
                                  color: AppColors.noirWhite,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.play_arrow_rounded,
                                  color: AppColors.background,
                                  size: 38,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 10,
                        right: 10,
                        child: IconButton(
                          style: IconButton.styleFrom(
                            backgroundColor:
                                Colors.black.withValues(alpha: 0.6),
                          ),
                          icon: const Icon(Icons.close_rounded,
                              color: Colors.white),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${media.title} — Official Preview',
                          style: AppTypography.titleLarge,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Streaming in 4K Ultra HD with Dolby Atmos on Aura Stream.',
                          style: AppTypography.bodySmall,
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.noirWhite,
                            foregroundColor: AppColors.background,
                            minimumSize: const Size(180, 44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          onPressed: () {
                            Navigator.pop(context);
                            _playMovie(playableTrailer);
                          },
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text(
                            'Watch Trailer',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _shareMovie(Movie media) async {
    final origin = Uri.base.hasAuthority ? Uri.base.origin : '';
    final link = origin.isNotEmpty
        ? '$origin/#/movie/${media.id}'
        : '/movie/${media.id}';
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppColors.surfaceDark,
        content: Text('Share link copied: $link'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: CircularProgressIndicator(color: AppColors.noirWhite),
        ),
      );
    }

    final media = _resolvedMovie;
    if (media == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(backgroundColor: Colors.transparent),
        body: NoirEmptyState(
          icon: Icons.movie_creation_outlined,
          title: 'Title not found',
          subtitle: 'This movie or series may have been removed from the catalog.',
          actionLabel: 'Back to Home',
          onAction: () => context.go(RouteNames.home),
        ),
      );
    }

    final size = MediaQuery.sizeOf(context);
    final width = size.width;
    final hPad = ResponsiveLayout.horizontalPadding(width);
    final isWide = width >= ResponsiveLayout.tabletBreakpoint;
    final seasons = _seasons;
    final currentSeason = seasons.isNotEmpty
        ? seasons[_selectedSeasonIndex.clamp(0, seasons.length - 1)]
        : null;

    return Scaffold(
      backgroundColor: AppColors.background,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.only(left: 14),
          child: _FloatingCircleButton(
            icon: Icons.arrow_back_ios_new_rounded,
            size: 18,
            onPressed: () {
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              } else {
                context.go(RouteNames.home);
              }
            },
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: _FloatingCircleButton(
              icon: Icons.share_outlined,
              size: 20,
              onPressed: () => _shareMovie(media),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        controller: _scrollCtrl,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 96),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Hero Artwork + Responsive Title/Showcase Header
            _buildResponsiveHero(context, media, isWide: isWide, hPad: hPad),

            // 2. Main Detail Body inside MaxContentWidth
            MaxContentWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // On Mobile, show Specs, Metadata, CTAs & Synopsis cleanly below hero
                  if (!isWide)
                    Padding(
                      padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildSoundAndVisionRow(),
                          const SizedBox(height: 12),
                          _buildMetadataRow(media),
                          const SizedBox(height: 18),
                          _buildActionButtons(media, isMobile: true),
                          const SizedBox(height: 22),
                          _buildSynopsisAndGenres(media),
                        ],
                      ),
                    ),

                  // 3. Cast & Crew Rail
                  if (media.cast.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 28),
                      child: _buildCastList(media.cast),
                    ),

                  // 4. Seasons & Episodes List
                  if (currentSeason != null)
                    Padding(
                      padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 32),
                      child: _buildSeasonAndEpisodes(seasons, currentSeason),
                    ),

                  // 5. "More Like This" Reusable Carousel
                  if (_moreLikeThis.isNotEmpty)
                    MediaCarouselSection(
                      title: 'More Like This',
                      items: _moreLikeThis,
                      onMovieTap: _selectRelatedMovie,
                      onPlayTap: _playMovie,
                      onWatchlistToggle: _toggleWatchlist,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResponsiveHero(
    BuildContext context,
    Movie media, {
    required bool isWide,
    required double hPad,
  }) {
    final screenH = MediaQuery.sizeOf(context).height;
    final screenW = MediaQuery.sizeOf(context).width;
    final heroHeight = isWide
        ? (screenH * 0.66).clamp(460.0, 620.0)
        : (screenH * 0.44).clamp(320.0, 420.0);

    return SizedBox(
      height: heroHeight,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Top-weighted crop (`Alignment(0, -0.78)`) preserves actors' heads & eyes!
          ResponsiveHeroArtwork(
            movie: media,
            fit: BoxFit.cover,
            alignment: const Alignment(0, -0.78),
          ),

          // Mobile: Title neatly anchored at bottom of hero
          if (!isWide)
            Align(
              alignment: Alignment.bottomLeft,
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 14),
                child: Text(
                  media.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.h1.copyWith(fontSize: 30, height: 1.1),
                ),
              ),
            ),

          // Tablet & Desktop: Side-by-side Framed Poster + Full Info & Compact CTAs
          if (isWide)
            MaxContentWidth(
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(hPad, 80, hPad, 32),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      // Framed 2:3 Poster Card
                      Container(
                        width: screenW >= 1024 ? 168 : 136,
                        height: screenW >= 1024 ? 252 : 204,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border:
                              Border.all(color: AppColors.glassBorderBright),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.7),
                              blurRadius: 24,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(11),
                          child: CinemaImage(
                            imageUrl: media.cardPosterUrl,
                            fit: BoxFit.cover,
                            alignment: Alignment.topCenter,
                          ),
                        ),
                      ),
                      const SizedBox(width: 28),

                      // Metadata, Synopsis & Compact CTAs
                      Expanded(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 680),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                media.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.h1.copyWith(
                                  fontSize: screenW >= 1024 ? 42 : 34,
                                  height: 1.08,
                                ),
                              ),
                              const SizedBox(height: 10),
                              _buildMetadataRow(media),
                              const SizedBox(height: 12),
                              _buildSoundAndVisionRow(),
                              const SizedBox(height: 12),
                              _buildSynopsisAndGenres(media, compact: true),
                              const SizedBox(height: 18),
                              _buildActionButtons(media, isMobile: false),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSoundAndVisionRow() {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        _buildTechBadge('4K ULTRA HD', AppColors.noirWhite, Icons.hd_rounded),
        _buildTechBadge(
            'DOLBY VISION', AppColors.noirSilver, Icons.remove_red_eye_outlined),
        _buildTechBadge(
            'DOLBY ATMOS', AppColors.noirSilver, Icons.surround_sound_outlined),
        _buildTechBadge(
            'IMAX ENHANCED', AppColors.textSecondary, Icons.aspect_ratio_rounded),
      ],
    );
  }

  Widget _buildTechBadge(String label, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
      decoration: BoxDecoration(
        color: AppColors.surfaceDark.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.5, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetadataRow(Movie media) {
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
          decoration: BoxDecoration(
            color: AppColors.surfaceDark,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: AppColors.glassBorderBright),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.star_rounded,
                  size: 14, color: AppColors.kidsModeAmber),
              const SizedBox(width: 4),
              Text(
                '${media.rating} IMDb',
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 11.5),
              ),
            ],
          ),
        ),
        Text(
          media.year,
          style: const TextStyle(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
              fontSize: 13),
        ),
        const Text('•', style: TextStyle(color: AppColors.textMuted)),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            media.maturityRating,
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w700, fontSize: 11),
          ),
        ),
        const Text('•', style: TextStyle(color: AppColors.textMuted)),
        Text(
          media.duration,
          style: const TextStyle(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w500,
              fontSize: 13),
        ),
      ],
    );
  }

  Widget _buildActionButtons(Movie media, {required bool isMobile}) {
    final auth = context.watch<AuthProvider>();
    final isLocked = !SubscriptionAccess.canWatch(media, isVip: auth.isVip);

    final playButton = isLocked
        ? InkWell(
            onTap: () => _playMovie(media),
            borderRadius: BorderRadius.circular(999),
            child: Container(
              height: 46,
              width: isMobile ? double.infinity : null,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              decoration: BoxDecoration(
                gradient: kUpgradeGradient,
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.lock_open_rounded, color: Colors.white, size: 20),
                  SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Subscribe to Watch',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        : SizedBox(
            height: 46,
            width: isMobile ? double.infinity : null,
            child: FilledButton.icon(
              onPressed: () => _playMovie(media),
              icon: const Icon(Icons.play_arrow_rounded,
                  color: AppColors.background, size: 24),
              label: const Text(
                'Play Now',
                style: TextStyle(
                  color: AppColors.background,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.noirWhite,
                foregroundColor: AppColors.background,
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          );

    final secondaryActions = Wrap(
      spacing: 10,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.noirWhite,
            backgroundColor: Colors.black.withValues(alpha: 0.52),
            side: const BorderSide(color: AppColors.glassBorderBright),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          onPressed: () => _showTrailerDialog(media),
          icon: const Icon(Icons.play_circle_outline_rounded, size: 18),
          label: const Text('Trailer'),
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor:
                _isInWatchlist ? AppColors.background : AppColors.noirWhite,
            backgroundColor: _isInWatchlist
                ? AppColors.noirWhite
                : Colors.black.withValues(alpha: 0.52),
            side: BorderSide(
              color: _isInWatchlist
                  ? AppColors.noirWhite
                  : AppColors.glassBorderBright,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          onPressed: _toggleWatchlist,
          icon: Icon(
            _isInWatchlist ? Icons.check_rounded : Icons.add_rounded,
            size: 18,
          ),
          label: Text(_isInWatchlist ? 'In Watchlist' : 'Watchlist'),
        ),
      ],
    );

    final entitlementStrip = isLocked
        ? Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.auto_awesome_rounded,
                    size: 14, color: kUpgradeAmber),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '${SubscriptionAccess.lockReason(media)} • Included in Super & Premium 4K',
                    style: AppTypography.bodySmall.copyWith(
                      color: const Color(0xFFFDE68A),
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          )
        : const SizedBox.shrink();

    if (isMobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          entitlementStrip,
          playButton,
          const SizedBox(height: 10),
          secondaryActions,
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        entitlementStrip,
        Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            playButton,
            secondaryActions,
          ],
        ),
      ],
    );
  }

  Widget _buildSynopsisAndGenres(Movie media, {bool compact = false}) {
    final text = media.synopsis.trim().isNotEmpty
        ? media.synopsis.trim()
        : 'Available now to stream in 4K Ultra HD with Dolby Atmos audio on Aura Stream.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!compact) ...[
          Text(
            'Synopsis',
            style: AppTypography.titleLarge
                .copyWith(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
        ],
        Text(
          text,
          maxLines: compact ? 3 : 6,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.bodyMedium.copyWith(
            color: Colors.white.withValues(alpha: 0.82),
            height: 1.5,
            fontSize: 13.5,
          ),
        ),
        if (media.genres.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: media.genres.map((genre) {
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: AppColors.surfaceDark,
                  border: Border.all(color: AppColors.glassBorderBright),
                ),
                child: Text(
                  genre,
                  style: const TextStyle(
                    color: AppColors.noirSilver,
                    fontWeight: FontWeight.w600,
                    fontSize: 11.5,
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }

  Widget _buildCastList(List<CastMember> cast) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Cast & Crew',
          style: AppTypography.titleLarge
              .copyWith(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 116,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            itemCount: cast.length,
            itemBuilder: (context, index) {
              final member = cast[index];
              return Container(
                width: 86,
                margin: const EdgeInsets.only(right: 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.glassBorderBright,
                          width: 1.2,
                        ),
                      ),
                      padding: const EdgeInsets.all(2),
                      child: ClipOval(
                        child: CinemaImage(
                          imageUrl: member.avatarUrl,
                          fit: BoxFit.cover,
                          alignment: Alignment.topCenter,
                          errorBuilder: (_, __, ___) => Container(
                            color: AppColors.cardSurface,
                            child: const Icon(Icons.person,
                                color: Colors.white70),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      member.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 11.5,
                      ),
                    ),
                    Text(
                      member.character,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildSeasonAndEpisodes(List<Season> seasons, Season currentSeason) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Episodes',
              style: AppTypography.titleLarge
                  .copyWith(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.surfaceDark,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: AppColors.glassBorderBright),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<int>(
                  value: _selectedSeasonIndex.clamp(0, seasons.length - 1),
                  dropdownColor: AppColors.cardSurface,
                  borderRadius: BorderRadius.circular(14),
                  icon: const Icon(Icons.keyboard_arrow_down_rounded,
                      color: AppColors.noirWhite),
                  style: const TextStyle(
                    color: AppColors.noirWhite,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                  items: List.generate(seasons.length, (index) {
                    return DropdownMenuItem<int>(
                      value: index,
                      child: Text(seasons[index].seasonTitle),
                    );
                  }),
                  onChanged: (newIndex) {
                    if (newIndex != null) {
                      setState(() => _selectedSeasonIndex = newIndex);
                    }
                  },
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: currentSeason.episodes.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (_, index) => _buildEpisodeCard(
            currentSeason,
            currentSeason.episodes[index],
            index,
          ),
        ),
      ],
    );
  }

  Widget _buildEpisodeCard(Season season, Episode episode, int index) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () async {
        final parent = _resolvedMovie;
        if (parent != null &&
            episode.videoUrl != null &&
            episode.videoUrl!.trim().isNotEmpty) {
          final auth = context.read<AuthProvider>();
          if (!SubscriptionAccess.canWatch(parent, isVip: auth.isVip)) {
            final unlocked = await VipUpgradeDialog.show(
              context,
              titleContext: parent.title,
              reasonLabel: SubscriptionAccess.lockReason(parent),
            );
            if (!unlocked || !mounted) return;
          }

          final entries = <PlayerPlaylistEntry>[];
          var matchedEntryIndex = 0;
          for (final e in season.episodes) {
            final url = (e.videoUrl ?? '').trim();
            if (url.isEmpty) continue;
            if (e.episodeNumber == episode.episodeNumber &&
                e.title == episode.title) {
              matchedEntryIndex = entries.length;
            }
            entries.add(PlayerPlaylistEntry(
              title: '${parent.title} • ${e.title}',
              subtitle:
                  'S${season.seasonNumber} : E${e.episodeNumber} • ${e.duration}',
              videoUrl: url,
              thumbnailUrl: e.thumbnailUrl.isNotEmpty
                  ? e.thumbnailUrl
                  : parent.backdropUrl,
              seasonNumber: season.seasonNumber,
              episodeNumber: e.episodeNumber,
            ));
          }

          if (entries.isNotEmpty) {
            context.push(
              RouteNames.player,
              extra: PlayerLaunchArgs(
                movieId: parent.id,
                playlist: entries,
                initialIndex: matchedEntryIndex,
              ),
            );
            return;
          }
        }
        _playMovie();
      },
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: AppColors.surfaceDark,
          border: Border.all(color: AppColors.glassBorder),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 124,
                height: 74,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CinemaImage(
                      imageUrl: episode.thumbnailUrl.isNotEmpty
                          ? episode.thumbnailUrl
                          : (_resolvedMovie?.backdropUrl ?? ''),
                      fit: BoxFit.cover,
                    ),
                    Container(color: Colors.black.withValues(alpha: 0.35)),
                    Center(
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: const BoxDecoration(
                          color: AppColors.noirWhite,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: AppColors.background,
                          size: 18,
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: 4,
                      right: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.8),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          episode.duration,
                          style: const TextStyle(
                            fontSize: 9,
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'E${episode.episodeNumber} • ${episode.title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    episode.synopsis.isNotEmpty
                        ? episode.synopsis
                        : 'Stream this episode in 4K HDR on Aura Stream.',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FloatingCircleButton extends StatelessWidget {
  final IconData icon;
  final double size;
  final VoidCallback onPressed;

  const _FloatingCircleButton({
    required this.icon,
    required this.size,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return ClipOval(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          color: Colors.black.withValues(alpha: 0.48),
          child: IconButton(
            icon: Icon(icon, size: size, color: Colors.white),
            onPressed: onPressed,
          ),
        ),
      ),
    );
  }
}
