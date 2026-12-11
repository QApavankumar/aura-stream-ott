import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../models/media_item.dart';
import 'cinema_image.dart';

/// Displays responsive Hero artwork automatically selected by viewport width:
/// - Desktop (>= 1024 px): 16:9 `backdropUrl` -> `posterUrl`
/// - Tablet (768..1023 px): `tabletHeroUrl` -> `backdropUrl` -> `posterUrl`
/// - Mobile (< 768 px): `mobileHeroUrl` -> `backdropUrl` -> `posterUrl`
class ResponsiveHeroArtwork extends StatelessWidget {
  final Movie movie;
  final BoxFit fit;
  final Alignment alignment;

  const ResponsiveHeroArtwork({
    super.key,
    required this.movie,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.topCenter,
  });

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final url = movie.heroArtworkForWidth(width);

    return Stack(
      fit: StackFit.expand,
      children: [
        CinemaImage(
          imageUrl: url,
          fit: fit,
          alignment: alignment,
          errorBuilder: (_, __, ___) => Container(
            color: AppColors.surfaceDark,
            alignment: Alignment.center,
            child: const Icon(
              Icons.movie_creation_outlined,
              color: AppColors.textMuted,
              size: 48,
            ),
          ),
        ),
        // Bottom & left cinema vignette for crisp headline contrast
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.35, 0.72, 1.0],
              colors: [
                Colors.black.withValues(alpha: 0.45),
                Colors.transparent,
                Colors.black.withValues(alpha: 0.65),
                AppColors.background,
              ],
            ),
          ),
        ),
        if (width >= 768)
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                stops: const [0.0, 0.45, 1.0],
                colors: [
                  Colors.black.withValues(alpha: 0.82),
                  Colors.black.withValues(alpha: 0.25),
                  Colors.transparent,
                ],
              ),
            ),
          ),
      ],
    );
  }
}
