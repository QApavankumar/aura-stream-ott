import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/responsive/responsive_layout.dart';
import '../../core/router/route_names.dart';
import '../../core/utils/content_filter.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/media_item.dart';
import '../../providers/profile_provider.dart';
import '../../services/supabase_media_service.dart';
import '../../widgets/common/noir_states.dart';
import '../../widgets/feed/media_carousel_section.dart';
import '../../widgets/feed/noir_media_card.dart';

/// Minimal Cinema Noir Library Screen (Watchlist, Continue Watching & Offline Status).
/// Uses real Supabase `watchlist` & `watch_history` data with honest offline messaging.
class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  final SupabaseMediaService _mediaService = SupabaseMediaService();

  bool _isLoading = true;
  String? _error;
  List<Movie> _watchlist = [];
  List<Movie> _continueWatching = [];
  int _selectedFilter = 0;
  String? _loadedProfileId;

  static const List<String> _filters = ['All Saved', 'Watchlist', 'Continue Watching'];

  @override
  void initState() {
    super.initState();
    _loadedProfileId = context.read<ProfileProvider>().activeProfile?.id;
    _loadLibrary();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final currentId = context.watch<ProfileProvider>().activeProfile?.id;
    if (currentId != _loadedProfileId) {
      _loadedProfileId = currentId;
      _loadLibrary();
    }
  }

  Future<void> _loadLibrary() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final profile = context.read<ProfileProvider>().activeProfile;
      if (profile == null) {
        if (mounted) {
          setState(() {
            _watchlist = [];
            _continueWatching = [];
            _isLoading = false;
          });
        }
        return;
      }

      final results = await Future.wait([
        _mediaService.fetchWatchlist(profileId: profile.id),
        _mediaService.fetchContinueWatching(profileId: profile.id),
      ]);

      if (!mounted) return;
      setState(() {
        _watchlist = ContentFilter.filterMovies(results[0], profile);
        _continueWatching = ContentFilter.filterMovies(results[1], profile);
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Failed to load your Library from Supabase.';
        _isLoading = false;
      });
    }
  }

  Future<void> _removeFromWatchlist(Movie movie) async {
    final profile = context.read<ProfileProvider>().activeProfile;
    if (profile == null) return;

    setState(() {
      _watchlist.removeWhere((m) => m.id == movie.id);
    });
    await _mediaService.toggleWatchlist(
      profileId: profile.id,
      movieId: movie.id,
    );
  }

  Future<void> _removeFromContinueWatching(Movie movie) async {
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

  void _openDetails(Movie movie) {
    context.push('/movie/${movie.id}', extra: movie);
  }

  void _playMovie(Movie movie) {
    context.push(RouteNames.player, extra: movie);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final hPad = ResponsiveLayout.horizontalPadding(width);
    final isMobile = ResponsiveLayout.isMobile(width);
    final isDesktop = ResponsiveLayout.isDesktop(width);
    final cols = ResponsiveLayout.gridColumns(width);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.noirWhite,
          backgroundColor: AppColors.surfaceDark,
          onRefresh: _loadLibrary,
          child: CustomScrollView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverToBoxAdapter(
                child: MaxContentWidth(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      hPad,
                      isDesktop || ResponsiveLayout.isTablet(width) ? 84 : 18,
                      hPad,
                      16,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('My Library', style: AppTypography.h1),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Synced Watchlist & Continue Watching history across your devices',
                                    style: AppTypography.bodySmall.copyWith(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Refresh Library',
                              onPressed: _loadLibrary,
                              icon: const Icon(Icons.refresh_rounded),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Honest Offline Downloads Status Banner
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceDark,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.glassBorder),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.cloud_done_outlined,
                                color: AppColors.noirWhite,
                                size: 22,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Offline file caching is not active on this platform. Titles saved to your Watchlist stream directly in 4K HDR from Cloud Storage.',
                                  style: AppTypography.bodySmall.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Filter Chips
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: List.generate(_filters.length, (i) {
                            final active = _selectedFilter == i;
                            return ChoiceChip(
                              label: Text(_filters[i]),
                              selected: active,
                              selectedColor: AppColors.noirWhite,
                              backgroundColor: AppColors.surfaceDark,
                              labelStyle: AppTypography.bodySmall.copyWith(
                                color: active
                                    ? AppColors.background
                                    : AppColors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                              onSelected: (_) =>
                                  setState(() => _selectedFilter = i),
                            );
                          }),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              if (_isLoading)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: NoirCarouselSkeleton(
                      cardWidth: ResponsiveLayout.posterCardWidth(width),
                      cardHeight: ResponsiveLayout.posterCardWidth(width) * 1.48,
                      padding: EdgeInsets.symmetric(horizontal: hPad),
                    ),
                  ),
                )
              else if (_error != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: NoirErrorView(
                    message: _error!,
                    onRetry: _loadLibrary,
                  ),
                )
              else if (_watchlist.isEmpty && _continueWatching.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: NoirEmptyState(
                    icon: Icons.bookmark_border_rounded,
                    title: 'Your Library is empty',
                    subtitle:
                        'Add movies or series to your Watchlist or start watching a title to see it synced here.',
                    actionLabel: 'Browse Home',
                    onAction: () => context.go(RouteNames.home),
                  ),
                )
              else
                SliverToBoxAdapter(
                  child: MaxContentWidth(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if ((_selectedFilter == 0 || _selectedFilter == 2) &&
                            _continueWatching.isNotEmpty)
                          MediaCarouselSection(
                            title: 'Continue Watching',
                            subtitle: 'Resume where you left off',
                            items: _continueWatching,
                            isLandscape: true,
                            onMovieTap: _openDetails,
                            onPlayTap: _playMovie,
                            onRemoveContinueWatching: _removeFromContinueWatching,
                          ),

                        if ((_selectedFilter == 0 || _selectedFilter == 1) &&
                            _watchlist.isNotEmpty) ...[
                          Padding(
                            padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 12),
                            child: Text(
                              'Watchlist (${_watchlist.length})',
                              style: AppTypography.h2,
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: hPad),
                            child: GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: _watchlist.length,
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: cols,
                                mainAxisSpacing: 16,
                                crossAxisSpacing: 14,
                                childAspectRatio: 0.56,
                              ),
                              itemBuilder: (_, idx) {
                                final m = _watchlist[idx];
                                return LayoutBuilder(
                                  builder: (_, box) {
                                    final cw = box.maxWidth;
                                    return NoirMediaCard(
                                      movie: m,
                                      width: cw,
                                      height: cw * 1.44,
                                      isInWatchlist: true,
                                      onTap: () => _openDetails(m),
                                      onPlayTap: () => _playMovie(m),
                                      onWatchlistToggle: () =>
                                          _removeFromWatchlist(m),
                                    );
                                  },
                                );
                              },
                            ),
                          ),
                        ],
                        SizedBox(height: isMobile ? 110 : 48),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
