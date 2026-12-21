import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/responsive/responsive_layout.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/content_filter.dart';
import '../../core/utils/subscription_access.dart';
import '../../models/media_item.dart';
import '../../models/user_profile.dart';
import '../../providers/auth_provider.dart';
import '../../providers/profile_provider.dart';
import '../../services/supabase_media_service.dart';
import '../../widgets/common/cinema_image.dart';
import '../../widgets/common/noir_states.dart';

/// Fullscreen Catalog Search Screen modeled after the reference layout:
/// - Full-width rounded search bar ("Movies, shows and more")
/// - Removable Recent Search chips
/// - "Popular Searches" / filtered dense portrait poster grid
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const String _recentStorageKey = 'aura_recent_searches_v1';
  static const int _maxRecentItems = 6;

  final SupabaseMediaService _mediaService = SupabaseMediaService();
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  Timer? _debounce;
  bool _isLoading = true;
  String? _errorMessage;
  String _query = '';
  List<Movie> _catalog = [];
  List<String> _recentSearches = [];

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final results = await Future.wait([
        _mediaService.fetchMovies(),
        _loadRecentSearches(),
      ]);
      if (!mounted) return;
      setState(() {
        _catalog = results[0] as List<Movie>;
        _recentSearches = results[1] as List<String>;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Unable to load catalog: $e';
        _isLoading = false;
      });
    }
  }

  Future<List<String>> _loadRecentSearches() async {
    try {
      final raw = await _storage.read(key: _recentStorageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          return decoded
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .take(_maxRecentItems)
              .toList();
        }
      }
    } catch (_) {}
    return [];
  }

  Future<void> _persistRecentSearches() async {
    try {
      await _storage.write(
        key: _recentStorageKey,
        value: jsonEncode(_recentSearches),
      );
    } catch (_) {}
  }

  void _recordSearchTerm(String term) {
    final cleaned = term.trim();
    if (cleaned.isEmpty) return;
    setState(() {
      _recentSearches.removeWhere(
        (item) => item.toLowerCase() == cleaned.toLowerCase(),
      );
      _recentSearches.insert(0, cleaned);
      if (_recentSearches.length > _maxRecentItems) {
        _recentSearches = _recentSearches.sublist(0, _maxRecentItems);
      }
    });
    _persistRecentSearches();
  }

  void _removeRecentTerm(String term) {
    setState(() {
      _recentSearches.remove(term);
    });
    _persistRecentSearches();
  }

  void _applyRecentTerm(String term) {
    _debounce?.cancel();
    _searchCtrl.value = TextEditingValue(
      text: term,
      selection: TextSelection.collapsed(offset: term.length),
    );
    setState(() => _query = term);
  }

  void _onSearchChanged(String val) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () {
      if (mounted) {
        setState(() => _query = val.trim());
      }
    });
  }

  void _clearSearch() {
    _debounce?.cancel();
    _searchCtrl.clear();
    setState(() => _query = '');
  }

  List<Movie> _visibleCatalog(UserProfile? profile) {
    final list = ContentFilter.filterMovies(_catalog, profile);

    if (_query.isEmpty) {
      // Prioritize popular/featured titles first for Popular Searches
      final popular = list.where((m) => m.isHero || m.isPopular4k || m.isFeatured);
      final others = list.where((m) => !m.isHero && !m.isPopular4k && !m.isFeatured);
      return [...popular, ...others];
    }

    final q = _query.toLowerCase();
    return list.where((m) {
      if (m.title.toLowerCase().contains(q)) return true;
      if (m.synopsis.toLowerCase().contains(q)) return true;
      if (m.year.toLowerCase().contains(q)) return true;
      if (m.genres.any((g) => g.toLowerCase().contains(q))) return true;
      if (m.cast.any((c) => c.name.toLowerCase().contains(q))) return true;
      return false;
    }).toList();
  }

  int _searchGridColumns(double width) {
    if (width >= 1360) return 7;
    if (width >= 1024) return 5;
    if (width >= 768) return 4;
    return 3;
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final topInset = MediaQuery.paddingOf(context).top;
    final isDesktop = width >= 768;
    final hPad = ResponsiveLayout.horizontalPadding(width);
    final profile = context.watch<ProfileProvider>().activeProfile;
    final items = _visibleCatalog(profile);
    final cols = _searchGridColumns(width);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: MaxContentWidth(
        child: RefreshIndicator(
          color: AppColors.noirWhite,
          backgroundColor: AppColors.surfaceDark,
          onRefresh: _loadInitialData,
          child: CustomScrollView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              // Top Search Input Bar + Recent Search Pills
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  hPad,
                  topInset + (isDesktop ? 88 : 18),
                  hPad,
                  18,
                ),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SearchBarInput(
                        controller: _searchCtrl,
                        focusNode: _searchFocus,
                        hasQuery: _searchCtrl.text.isNotEmpty || _query.isNotEmpty,
                        onChanged: _onSearchChanged,
                        onSubmitted: (val) {
                          final trimmed = val.trim();
                          setState(() => _query = trimmed);
                          _recordSearchTerm(trimmed);
                        },
                        onClear: _clearSearch,
                      ),
                      if (_recentSearches.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: _recentSearches
                              .map(
                                (term) => _RecentSearchChip(
                                  label: term,
                                  onTap: () => _applyRecentTerm(term),
                                  onDelete: () => _removeRecentTerm(term),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                      const SizedBox(height: 26),
                      Row(
                        children: [
                          Text(
                            _query.isEmpty
                                ? 'Popular Searches'
                                : 'Results for "$_query"',
                            style: AppTypography.h2.copyWith(
                              fontSize: isDesktop ? 20 : 18,
                              fontWeight: FontWeight.w700,
                              color: AppColors.noirWhite,
                            ),
                          ),
                          if (_query.isNotEmpty && !_isLoading) ...[
                            const SizedBox(width: 10),
                            Text(
                              '(${items.length})',
                              style: AppTypography.bodySmall.copyWith(
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              if (_isLoading)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    hPad,
                    0,
                    hPad,
                    isDesktop ? 48 : 112,
                  ),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 14,
                      childAspectRatio: 0.66,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (_, __) => const NoirSkeletonBox(
                        width: double.infinity,
                        height: double.infinity,
                        borderRadius: BorderRadius.all(Radius.circular(8)),
                      ),
                      childCount: cols * 2,
                    ),
                  ),
                )
              else if (_errorMessage != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: NoirErrorView(
                    message: _errorMessage!,
                    onRetry: _loadInitialData,
                  ),
                )
              else if (items.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: NoirEmptyState(
                    icon: Icons.search_off_rounded,
                    title: _query.isEmpty
                        ? 'Catalog is empty'
                        : 'No results for "$_query"',
                    subtitle: _query.isEmpty
                        ? 'Add titles in the Admin Portal to populate Search.'
                        : 'Try searching for another movie, show, actor, or genre.',
                    actionLabel: _query.isNotEmpty ? 'Clear Search' : null,
                    onAction: _query.isNotEmpty ? _clearSearch : null,
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    hPad,
                    0,
                    hPad,
                    isDesktop ? 56 : 112,
                  ),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      crossAxisSpacing: isDesktop ? 14 : 10,
                      mainAxisSpacing: isDesktop ? 16 : 12,
                      childAspectRatio: 0.66,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final movie = items[index];
                        return _SearchPosterTile(
                          movie: movie,
                          onTap: () {
                            if (_query.isNotEmpty) {
                              _recordSearchTerm(_query);
                            } else {
                              _recordSearchTerm(movie.title);
                            }
                            context.push('/movie/${movie.id}', extra: movie);
                          },
                        );
                      },
                      childCount: items.length,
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

class _SearchBarInput extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool hasQuery;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  const _SearchBarInput({
    required this.controller,
    required this.focusNode,
    required this.hasQuery,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 54,
      decoration: BoxDecoration(
        color: const Color(0xFF1F232B),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.1),
          width: 1,
        ),
      ),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textInputAction: TextInputAction.search,
        cursorColor: AppColors.noirWhite,
        style: AppTypography.bodyLarge.copyWith(
          color: Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.w500,
        ),
        decoration: InputDecoration(
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          filled: false,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 15,
          ),
          hintText: 'Movies, shows and more',
          hintStyle: AppTypography.bodyLarge.copyWith(
            color: const Color(0xFF8F96A3),
            fontSize: 16,
            fontWeight: FontWeight.w400,
          ),
          prefixIcon: const Padding(
            padding: EdgeInsets.only(left: 16, right: 12),
            child: Icon(
              Icons.search_rounded,
              color: Colors.white,
              size: 24,
            ),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 50),
          suffixIcon: hasQuery
              ? IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(
                    Icons.close_rounded,
                    color: AppColors.textSecondary,
                    size: 20,
                  ),
                  onPressed: onClear,
                )
              : null,
        ),
      ),
    );
  }
}

class _RecentSearchChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _RecentSearchChip({
    required this.label,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1A1D24),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.08),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onTap,
            borderRadius: const BorderRadius.horizontal(
              left: Radius.circular(8),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.access_time_rounded,
                    size: 16,
                    color: Color(0xFF9EA5B2),
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 180),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodySmall.copyWith(
                        color: const Color(0xFFD1D5DB),
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          InkWell(
            onTap: onDelete,
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(8),
            ),
            child: const Padding(
              padding: EdgeInsets.fromLTRB(4, 8, 10, 8),
              child: Icon(
                Icons.close_rounded,
                size: 15,
                color: Color(0xFF9EA5B2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchPosterTile extends StatefulWidget {
  final Movie movie;
  final VoidCallback onTap;

  const _SearchPosterTile({
    required this.movie,
    required this.onTap,
  });

  @override
  State<_SearchPosterTile> createState() => _SearchPosterTileState();
}

class _SearchPosterTileState extends State<_SearchPosterTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.movie;
    bool isVip = false;
    try {
      isVip = context.watch<AuthProvider>().isVip;
    } catch (_) {}
    final isLocked = !SubscriptionAccess.canWatch(m, isVip: isVip);
    final badgeText = (m.badge ?? '').trim();

    return Tooltip(
      message: '${m.title} (${m.year})',
      waitDuration: const Duration(milliseconds: 450),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _hovered
                    ? Colors.white.withValues(alpha: 0.45)
                    : Colors.white.withValues(alpha: 0.08),
                width: _hovered ? 1.4 : 0.8,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AnimatedScale(
                    scale: _hovered ? 1.05 : 1.0,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    child: CinemaImage(
                      imageUrl: m.cardPosterUrl,
                      fit: BoxFit.cover,
                    ),
                  ),

                  // Subscription / FREE badge (top-left)
                  if (!m.isLiveMatch && isLocked)
                    Positioned(
                      top: 7,
                      left: 7,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: const Color(0xD90E0E13),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color:
                                const Color(0xFFF59E0B).withValues(alpha: 0.78),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.lock_rounded,
                              size: 9,
                              color: Color(0xFFF59E0B),
                            ),
                            const SizedBox(width: 3),
                            Text(
                              SubscriptionAccess.lockBadgeLabel(m),
                              style: const TextStyle(
                                color: Color(0xFFFDE68A),
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (!m.isLiveMatch &&
                      !SubscriptionAccess.requiresSubscription(m))
                    Positioned(
                      top: 7,
                      left: 7,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.76),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color:
                                const Color(0xFF34D399).withValues(alpha: 0.65),
                          ),
                        ),
                        child: const Text(
                          'FREE',
                          style: TextStyle(
                            color: Color(0xFF34D399),
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),

                  // Bottom release/feature badge if present on catalog record
                  if (badgeText.isNotEmpty)
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 10,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.28),
                              width: 0.7,
                            ),
                          ),
                          child: Text(
                            badgeText.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Subtle hover title overlay on desktop
                  if (_hovered)
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [0.45, 1.0],
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.88),
                            ],
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                m.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  height: 1.2,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${m.year} • ${m.genres.isNotEmpty ? m.genres.first : 'HD'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFFB4B9C6),
                                  fontSize: 10.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
