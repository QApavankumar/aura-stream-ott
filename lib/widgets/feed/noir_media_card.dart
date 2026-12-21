import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/subscription_access.dart';
import '../../models/media_item.dart';
import '../../providers/auth_provider.dart';
import '../common/cinema_image.dart';

/// Reusable Minimal Cinema Noir Content Card.
/// - Supports portrait (2:3 poster) and landscape (16:9 continue watching / live) modes.
/// - Smooth desktop hover zoom + metadata overlay with zero layout shifts.
/// - Touch-friendly card interactions on mobile.
class NoirMediaCard extends StatefulWidget {
  final Movie movie;
  final double width;
  final double height;
  final bool isLandscape;
  final bool isInWatchlist;
  final VoidCallback onTap;
  final VoidCallback? onPlayTap;
  final VoidCallback? onWatchlistToggle;
  final VoidCallback? onRemoveContinueWatching;

  const NoirMediaCard({
    super.key,
    required this.movie,
    required this.width,
    required this.height,
    this.isLandscape = false,
    this.isInWatchlist = false,
    required this.onTap,
    this.onPlayTap,
    this.onWatchlistToggle,
    this.onRemoveContinueWatching,
  });

  @override
  State<NoirMediaCard> createState() => _NoirMediaCardState();
}

class _NoirMediaCardState extends State<NoirMediaCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.movie;
    bool isVip = false;
    try {
      isVip = context.watch<AuthProvider>().isVip;
    } catch (_) {}
    final isLocked = !SubscriptionAccess.canWatch(m, isVip: isVip);
    final imgUrl = widget.isLandscape
        ? (m.backdropUrl.isNotEmpty ? m.backdropUrl : m.cardPosterUrl)
        : m.cardPosterUrl;
    final progress = m.progress?.clamp(0.0, 1.0);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: SizedBox(
          width: widget.width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Artwork box with smooth scale (clipped so zero layout shift)
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: widget.width,
                  height: widget.height,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AnimatedScale(
                        scale: _hovered ? 1.05 : 1.0,
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: CinemaImage(
                          imageUrl: imgUrl,
                          fit: BoxFit.cover,
                        ),
                      ),

                      // Subtle bottom gradient
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [0.45, 1.0],
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: _hovered ? 0.88 : 0.65),
                            ],
                          ),
                        ),
                      ),

                      // Border highlight on hover
                      IgnorePointer(
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _hovered
                                  ? AppColors.glassBorderBright
                                  : AppColors.glassBorder,
                              width: _hovered ? 1.2 : 0.8,
                            ),
                          ),
                        ),
                      ),

                      // Top-left Badges (VIP / Live / Badge / Rank)
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (m.rank != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 3),
                                margin: const EdgeInsets.only(right: 5),
                                decoration: BoxDecoration(
                                  color: AppColors.noirWhite,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  '#${m.rank}',
                                  style: AppTypography.badge.copyWith(
                                    color: AppColors.background,
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                            if (m.isLiveMatch)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 3),
                                margin: const EdgeInsets.only(right: 5),
                                decoration: BoxDecoration(
                                  color: AppColors.liveRed,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  'LIVE',
                                  style: AppTypography.badge.copyWith(
                                    color: AppColors.noirWhite,
                                    fontSize: 9,
                                  ),
                                ),
                              ),
                            if (isLocked)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xD90E0E13),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: const Color(0xFFF59E0B)
                                        .withValues(alpha: 0.78),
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
                                      style: AppTypography.badge.copyWith(
                                        color: const Color(0xFFFDE68A),
                                        fontSize: 8.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            else if (!m.isLiveMatch &&
                                !SubscriptionAccess.requiresSubscription(m))
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.76),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: const Color(0xFF34D399)
                                        .withValues(alpha: 0.65),
                                  ),
                                ),
                                child: Text(
                                  'FREE',
                                  style: AppTypography.badge.copyWith(
                                    color: const Color(0xFF34D399),
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              )
                            else if ((m.badge ?? '').trim().isNotEmpty &&
                                !m.isLiveMatch)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.75),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(color: AppColors.glassBorder),
                                ),
                                child: Text(
                                  m.badge!,
                                  style: AppTypography.badge.copyWith(
                                    color: AppColors.noirWhite,
                                    fontSize: 9,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),

                      // Top-right quick remove (Continue Watching) or Watchlist toggle
                      if (widget.onRemoveContinueWatching != null)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: InkWell(
                            onTap: widget.onRemoveContinueWatching,
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              padding: const EdgeInsets.all(5),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.72),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.close_rounded,
                                size: 14,
                                color: AppColors.noirWhite,
                              ),
                            ),
                          ),
                        )
                      else if (widget.onWatchlistToggle != null &&
                          (_hovered || widget.isInWatchlist))
                        Positioned(
                          top: 6,
                          right: 6,
                          child: InkWell(
                            onTap: widget.onWatchlistToggle,
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              padding: const EdgeInsets.all(5),
                              decoration: BoxDecoration(
                                color: widget.isInWatchlist
                                    ? AppColors.noirWhite
                                    : Colors.black.withValues(alpha: 0.72),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                widget.isInWatchlist
                                    ? Icons.bookmark_rounded
                                    : Icons.bookmark_border_rounded,
                                size: 14,
                                color: widget.isInWatchlist
                                    ? AppColors.background
                                    : AppColors.noirWhite,
                              ),
                            ),
                          ),
                        ),

                      // Hover play pill overlay on desktop
                      if (_hovered && widget.onPlayTap != null)
                        Center(
                          child: InkWell(
                            onTap: widget.onPlayTap,
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: const BoxDecoration(
                                color: AppColors.noirWhite,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                color: AppColors.background,
                                size: 26,
                              ),
                            ),
                          ),
                        ),

                      // Continue watching progress bar
                      if (progress != null && progress > 0)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 3.5,
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.2),
                            color: AppColors.noirWhite,
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 8),

              // Title & compact metadata below poster
              Text(
                m.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.titleMedium.copyWith(fontSize: 13.5),
              ),
              const SizedBox(height: 2),
              Text(
                widget.isLandscape && (m.remainingTime ?? '').isNotEmpty
                    ? '${m.remainingTime} left'
                    : '${m.year} • ★ ${m.rating}${m.genres.isNotEmpty ? ' • ${m.genres.first}' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.textMuted,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
