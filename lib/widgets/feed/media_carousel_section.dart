import 'package:flutter/material.dart';
import '../../core/responsive/responsive_layout.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/media_item.dart';
import 'noir_media_card.dart';

/// Reusable horizontal Supabase-driven Movie / Series carousel with:
/// - Section title & optional View All grid modal
/// - Desktop left/right chevron scroll buttons
/// - Responsive poster (2:3) or landscape (16:9) card sizing
class MediaCarouselSection extends StatefulWidget {
  final String title;
  final String? subtitle;
  final List<Movie> items;
  final bool isLandscape;
  final Set<String> watchlistIds;
  final void Function(Movie movie) onMovieTap;
  final void Function(Movie movie)? onPlayTap;
  final void Function(Movie movie)? onWatchlistToggle;
  final void Function(Movie movie)? onRemoveContinueWatching;

  const MediaCarouselSection({
    super.key,
    required this.title,
    this.subtitle,
    required this.items,
    this.isLandscape = false,
    this.watchlistIds = const {},
    required this.onMovieTap,
    this.onPlayTap,
    this.onWatchlistToggle,
    this.onRemoveContinueWatching,
  });

  @override
  State<MediaCarouselSection> createState() => _MediaCarouselSectionState();
}

class _MediaCarouselSectionState extends State<MediaCarouselSection> {
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollBy(double delta) {
    if (!_scrollCtrl.hasClients) return;
    final target = (_scrollCtrl.offset + delta).clamp(
      0.0,
      _scrollCtrl.position.maxScrollExtent,
    );
    _scrollCtrl.animateTo(
      target,
      duration: const Duration(milliseconds: 340),
      curve: Curves.easeOutCubic,
    );
  }

  void _openViewAll(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) {
        final width = MediaQuery.sizeOf(ctx).width;
        final cols = ResponsiveLayout.gridColumns(width);
        return Dialog(
          backgroundColor: AppColors.surfaceDark,
          insetPadding: const EdgeInsets.all(20),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppColors.glassBorder),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120, maxHeight: 760),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(widget.title, style: AppTypography.h2),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: GridView.builder(
                      itemCount: widget.items.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        mainAxisSpacing: 16,
                        crossAxisSpacing: 14,
                        childAspectRatio: widget.isLandscape ? 1.28 : 0.58,
                      ),
                      itemBuilder: (_, idx) {
                        final movie = widget.items[idx];
                        return LayoutBuilder(
                          builder: (_, box) {
                            final cardW = box.maxWidth;
                            final cardH =
                                widget.isLandscape ? cardW * 0.56 : cardW * 1.42;
                            return NoirMediaCard(
                              movie: movie,
                              width: cardW,
                              height: cardH,
                              isLandscape: widget.isLandscape,
                              isInWatchlist:
                                  widget.watchlistIds.contains(movie.id),
                              onTap: () {
                                Navigator.pop(ctx);
                                widget.onMovieTap(movie);
                              },
                              onPlayTap: widget.onPlayTap != null
                                  ? () {
                                      Navigator.pop(ctx);
                                      widget.onPlayTap!(movie);
                                    }
                                  : null,
                            );
                          },
                        );
                      },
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

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();

    final width = MediaQuery.sizeOf(context).width;
    final hPad = ResponsiveLayout.horizontalPadding(width);
    final isDesktop = ResponsiveLayout.isDesktop(width);
    final cardWidth = widget.isLandscape
        ? ResponsiveLayout.landscapeCardWidth(width)
        : ResponsiveLayout.posterCardWidth(width);
    final cardHeight = widget.isLandscape ? cardWidth * 0.56 : cardWidth * 1.48;

    return Padding(
      padding: const EdgeInsets.only(bottom: 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: hPad),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.title, style: AppTypography.h2),
                      if (widget.subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          widget.subtitle!,
                          style: AppTypography.bodySmall
                              .copyWith(color: AppColors.textMuted),
                        ),
                      ],
                    ],
                  ),
                ),
                if (isDesktop && widget.items.length > 4) ...[
                  IconButton(
                    tooltip: 'Scroll left',
                    icon: const Icon(Icons.chevron_left_rounded),
                    onPressed: () => _scrollBy(-(cardWidth * 2.5)),
                  ),
                  IconButton(
                    tooltip: 'Scroll right',
                    icon: const Icon(Icons.chevron_right_rounded),
                    onPressed: () => _scrollBy(cardWidth * 2.5),
                  ),
                ],
                if (widget.items.length > 3)
                  TextButton(
                    onPressed: () => _openViewAll(context),
                    child: Text(
                      'View All',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.noirWhite,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: cardHeight + 48,
            child: ListView.separated(
              controller: _scrollCtrl,
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.symmetric(horizontal: hPad),
              itemCount: widget.items.length,
              separatorBuilder: (_, __) => const SizedBox(width: 14),
              itemBuilder: (context, index) {
                final movie = widget.items[index];
                return NoirMediaCard(
                  movie: movie,
                  width: cardWidth,
                  height: cardHeight,
                  isLandscape: widget.isLandscape,
                  isInWatchlist: widget.watchlistIds.contains(movie.id),
                  onTap: () => widget.onMovieTap(movie),
                  onPlayTap: widget.onPlayTap != null
                      ? () => widget.onPlayTap!(movie)
                      : null,
                  onWatchlistToggle: widget.onWatchlistToggle != null
                      ? () => widget.onWatchlistToggle!(movie)
                      : null,
                  onRemoveContinueWatching:
                      widget.onRemoveContinueWatching != null
                          ? () => widget.onRemoveContinueWatching!(movie)
                          : null,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
