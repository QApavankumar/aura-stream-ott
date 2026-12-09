import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../services/supabase_admin_service.dart';
import '../../../widgets/common/cinema_image.dart';

/// Overview & Analytics tab for Aura Stream Admin Portal.
class AdminOverviewTab extends StatefulWidget {
  const AdminOverviewTab({super.key});

  @override
  State<AdminOverviewTab> createState() => _AdminOverviewTabState();
}

class _AdminOverviewTabState extends State<AdminOverviewTab> {
  final SupabaseAdminService _admin = SupabaseAdminService();
  bool _isLoading = true;
  String? _error;
  Map<String, dynamic> _stats = {};
  List<Map<String, dynamic>> _activity = [];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _admin.fetchOverviewStats(),
        _admin.fetchRecentWatchActivity(),
      ]);
      if (mounted) {
        setState(() {
          _stats = results[0] as Map<String, dynamic>;
          _activity = results[1] as List<Map<String, dynamic>>;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.noirWhite),
      );
    }

    if (_error != null) {
      return Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 520),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppColors.cardSurface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.error.withValues(alpha: 0.4)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: AppColors.error, size: 36),
              const SizedBox(height: 12),
              Text(
                'Failed to load overview metrics',
                style: AppTypography.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _loadData,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final topWatched = (_stats['top_watched'] as List?) ?? [];

    return RefreshIndicator(
      color: AppColors.noirWhite,
      backgroundColor: AppColors.cardSurface,
      onRefresh: _loadData,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Platform Overview', style: AppTypography.h2),
                      const SizedBox(height: 4),
                      Text(
                        'Live metrics across catalog, Supabase users, VIP subscriptions & streaming activity',
                        style: AppTypography.bodyMedium.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _loadData,
                  tooltip: 'Refresh Overview',
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // KPI Grid
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final crossAxisCount = width > 1100
                    ? 5
                    : width > 780
                        ? 3
                        : 2;
                return GridView.count(
                  crossAxisCount: crossAxisCount,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 14,
                  crossAxisSpacing: 14,
                  childAspectRatio: 1.55,
                  children: [
                    _KpiCard(
                      label: 'Total Movies & Series',
                      value: '${_stats['total_movies'] ?? 0}',
                      icon: Icons.movie_creation_rounded,
                    ),
                    _KpiCard(
                      label: 'Hero Carousel Items',
                      value: '${_stats['hero_movies'] ?? 0}',
                      icon: Icons.view_carousel_rounded,
                    ),
                    _KpiCard(
                      label: 'Featured 4K Titles',
                      value: '${_stats['popular_4k_movies'] ?? 0}',
                      icon: Icons.hd_rounded,
                    ),
                    _KpiCard(
                      label: 'VIP Exclusive Titles',
                      value: '${_stats['vip_movies'] ?? 0}',
                      icon: Icons.workspace_premium_rounded,
                    ),
                    _KpiCard(
                      label: 'Seasons / Episodes',
                      value:
                          '${_stats['total_seasons'] ?? 0} / ${_stats['total_episodes'] ?? 0}',
                      icon: Icons.playlist_play_rounded,
                    ),
                    _KpiCard(
                      label: 'Live TV Channels',
                      value: '${_stats['total_live_channels'] ?? 0}',
                      icon: Icons.live_tv_rounded,
                      accentColor: AppColors.liveRed,
                    ),
                    _KpiCard(
                      label: 'Registered Users',
                      value: '${_stats['total_users'] ?? 0}',
                      icon: Icons.people_alt_rounded,
                    ),
                    _KpiCard(
                      label: 'Viewer Profiles',
                      value: '${_stats['total_profiles'] ?? 0}',
                      icon: Icons.face_rounded,
                    ),
                    _KpiCard(
                      label: 'Active VIP Members',
                      value: '${_stats['active_vip_subscriptions'] ?? 0}',
                      icon: Icons.verified_rounded,
                      accentColor: AppColors.success,
                    ),
                    _KpiCard(
                      label: 'Watch Plays / Watchlist',
                      value:
                          '${_stats['total_watch_history'] ?? 0} / ${_stats['total_watchlist_saves'] ?? 0}',
                      icon: Icons.play_circle_filled_rounded,
                    ),
                  ],
                );
              },
            ),

            const SizedBox(height: 28),

            // Top Engaged Titles + Recent Activity side-by-side on wide screens
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth > 900;
                final topCard = _buildTopWatchedCard(topWatched);
                final activityCard = _buildRecentActivityCard();

                if (isWide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: topCard),
                      const SizedBox(width: 20),
                      Expanded(flex: 2, child: activityCard),
                    ],
                  );
                }
                return Column(
                  children: [
                    topCard,
                    const SizedBox(height: 20),
                    activityCard,
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopWatchedCard(List<dynamic> topWatched) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surfaceDark,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.trending_up_rounded,
                  color: AppColors.noirWhite, size: 20),
              const SizedBox(width: 8),
              Text('Top Engaged Titles', style: AppTypography.titleLarge),
            ],
          ),
          const SizedBox(height: 16),
          if (topWatched.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'No watch history recorded yet.',
                  style: AppTypography.bodyMedium.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            )
          else
            ...topWatched.asMap().entries.map((entry) {
              final idx = entry.key + 1;
              final item = entry.value as Map;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.cardSurface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.glassBorder),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.noirWhite,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '#$idx',
                        style: AppTypography.badge.copyWith(
                          color: AppColors.background,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: SizedBox(
                        width: 36,
                        height: 48,
                        child: CinemaImage(
                          imageUrl: (item['poster_url'] ?? '').toString(),
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        (item['title'] ?? 'Untitled').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.titleMedium,
                      ),
                    ),
                    Text(
                      '${item['plays'] ?? 0} plays',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.success,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildRecentActivityCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surfaceDark,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.history_rounded,
                  color: AppColors.noirWhite, size: 20),
              const SizedBox(width: 8),
              Text('Recent Watch Activity', style: AppTypography.titleLarge),
            ],
          ),
          const SizedBox(height: 16),
          if (_activity.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'No recent user playback events.',
                  style: AppTypography.bodyMedium.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            )
          else
            ..._activity.take(12).map((row) {
              final progress =
                  ((row['progress_fraction'] ?? 0.0) as num).toDouble();
              final pct = (progress * 100).clamp(0, 100).toStringAsFixed(0);
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.cardSurface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.glassBorder),
                ),
                child: Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (row['movie_title'] ?? row['movie_id'] ?? '')
                                .toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.titleMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${row['user_email'] ?? 'Guest'} • Profile: ${row['profile_name'] ?? 'Default'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodySmall.copyWith(
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 90,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '$pct% watched',
                            style: AppTypography.bodySmall.copyWith(
                              color: AppColors.noirSilver,
                            ),
                          ),
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: progress.clamp(0.0, 1.0),
                              minHeight: 4,
                              backgroundColor: AppColors.background,
                              color: AppColors.noirWhite,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color? accentColor;

  const _KpiCard({
    required this.label,
    required this.value,
    required this.icon,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final color = accentColor ?? AppColors.noirWhite;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceDark,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 20),
              const Spacer(),
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.h2.copyWith(
              color: AppColors.textPrimary,
              fontSize: 22,
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
