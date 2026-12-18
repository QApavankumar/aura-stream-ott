import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';
import '../../core/responsive/responsive_layout.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/content_filter.dart';
import '../../models/live_tv_channel.dart';
import '../../models/media_item.dart';
import '../../models/user_profile.dart';
import '../../providers/profile_provider.dart';
import '../../services/supabase_media_service.dart';
import '../../widgets/common/cinema_image.dart';
import '../../widgets/common/noir_states.dart';
import '../../widgets/feed/soundwave_visualizer.dart';

/// Minimal Cinema Noir Live TV & EPG Experience.
/// - Dynamic channel & category loading from Supabase `live_channels` & `live_programs`.
/// - Live inline `media_kit` preview with real audio mute/unmute toggle.
/// - Dynamic EPG time axis and responsive layouts (`320px - 1920px`).
class LiveTvScreen extends StatefulWidget {
  const LiveTvScreen({super.key});

  @override
  State<LiveTvScreen> createState() => _LiveTvScreenState();
}

class _LiveTvScreenState extends State<LiveTvScreen> {
  List<LiveChannel> _allChannels = [];
  String _selectedCategory = 'All Channels';
  String _searchQuery = '';
  LiveChannel? _activeChannel;
  bool _isMuted = true;
  bool _isLoading = true;
  bool _previewReady = false;

  Player? _previewPlayer;
  VideoController? _previewController;

  @override
  void initState() {
    super.initState();
    _initPreviewPlayer();
    _loadCloudChannels();
  }

  void _initPreviewPlayer() {
    try {
      _previewPlayer = Player();
      _previewController = VideoController(_previewPlayer!);
      _previewPlayer!.setVolume(0.0);
    } catch (_) {}
  }

  @override
  void dispose() {
    _previewPlayer?.dispose();
    super.dispose();
  }

  Future<void> _loadCloudChannels() async {
    setState(() => _isLoading = true);
    final cloudChannels =
        await SupabaseMediaService().fetchLiveChannelsWithPrograms();
    if (!mounted) return;
    setState(() {
      _allChannels = cloudChannels;
      _activeChannel = cloudChannels.isNotEmpty ? cloudChannels.first : null;
      _isLoading = false;
    });
    if (_activeChannel != null) {
      _openPreviewStream(_activeChannel!.streamUrl);
    }
  }

  void _openPreviewStream(String url) {
    if (_previewPlayer == null || url.trim().isEmpty) {
      setState(() => _previewReady = false);
      return;
    }
    try {
      setState(() => _previewReady = true);
      _previewPlayer!.open(Media(url.trim()));
      _previewPlayer!.setVolume(_isMuted ? 0.0 : 100.0);
    } catch (_) {
      if (mounted) setState(() => _previewReady = false);
    }
  }

  List<String> get _dynamicCategories {
    final cats = <String>{'All Channels'};
    for (final ch in _allChannels) {
      if (ch.category.trim().isNotEmpty) {
        cats.add(ch.category.trim());
      }
    }
    return cats.toList();
  }

  List<LiveChannel> get _filteredChannels {
    UserProfile? activeProfile;
    try {
      activeProfile = context.watch<ProfileProvider>().activeProfile;
    } catch (_) {}

    return _allChannels.where((ch) {
      if (!ContentFilter.isLiveChannelAllowed(ch, activeProfile)) {
        return false;
      }
      final matchesCategory = _selectedCategory == 'All Channels' ||
          ch.category.toLowerCase() == _selectedCategory.toLowerCase();
      final matchesSearch = _searchQuery.isEmpty ||
          ch.name.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          ch.number.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          (ch.currentProgram?.title
                  .toLowerCase()
                  .contains(_searchQuery.toLowerCase()) ??
              false);
      return matchesCategory && matchesSearch;
    }).toList();
  }

  void _tuneChannel(LiveChannel channel) {
    setState(() {
      _activeChannel = channel;
    });
    _openPreviewStream(channel.streamUrl);
  }

  void _togglePreviewMute() {
    setState(() => _isMuted = !_isMuted);
    _previewPlayer?.setVolume(_isMuted ? 0.0 : 100.0);
  }

  void _watchFullscreen(LiveChannel channel) {
    _previewPlayer?.pause();
    final prog = channel.currentProgram;
    final movie = Movie(
      id: channel.id,
      title: '${channel.name}: ${prog?.title ?? "Live Broadcast"}',
      synopsis: prog?.description ?? 'Broadcasting live in 4K UHD.',
      backdropUrl: channel.logoUrl,
      posterUrl: channel.logoUrl,
      genres: [channel.category, 'Live TV'],
      rating: 'LIVE',
      year: '${DateTime.now().year}',
      duration: 'Live',
      maturityRating: prog?.maturityRating ?? 'All',
      badge: 'LIVE',
      videoUrl: channel.streamUrl,
    );
    context.push(RouteNames.player, extra: movie);
  }

  List<String> _epgAxisLabels() {
    final now = TimeOfDay.now();
    return List.generate(4, (offset) {
      final h = (now.hour + offset) % 24;
      final period = h >= 12 ? 'PM' : 'AM';
      final h12 = h % 12 == 0 ? 12 : h % 12;
      return '$h12:00 $period';
    });
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final hPad = ResponsiveLayout.horizontalPadding(width);
    final isWide = width >= ResponsiveLayout.tabletBreakpoint;
    final isMobile = ResponsiveLayout.isMobile(width);

    if (_isLoading) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: CircularProgressIndicator(color: AppColors.noirWhite),
        ),
      );
    }

    if (_activeChannel == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: NoirEmptyState(
          icon: Icons.live_tv_rounded,
          title: 'No live channels available',
          subtitle:
              'Add active Live TV channels inside the Admin Portal (/admin) to start broadcasting.',
          actionLabel: 'Reload Guide',
          onAction: _loadCloudChannels,
        ),
      );
    }

    final activeChannel = _activeChannel!;
    final activeProgram = activeChannel.currentProgram;
    final categories = _dynamicCategories;
    final axisLabels = _epgAxisLabels();

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.noirWhite,
          backgroundColor: AppColors.surfaceDark,
          onRefresh: _loadCloudChannels,
          child: CustomScrollView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              // Header + Search
              SliverToBoxAdapter(
                child: MaxContentWidth(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      hPad,
                      isWide ? 84 : 16,
                      hPad,
                      12,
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
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        'LIVE CHANNELS & EPG',
                                        style: AppTypography.badge.copyWith(
                                          color: AppColors.textMuted,
                                          letterSpacing: 1.5,
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 2.5),
                                        decoration: BoxDecoration(
                                          color: AppColors.surfaceDark,
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          border: Border.all(
                                              color: AppColors.glassBorder),
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.circle,
                                                size: 6,
                                                color: AppColors.liveRed),
                                            SizedBox(width: 5),
                                            Text(
                                              'LIVE',
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${_allChannels.length} live broadcast streams with real-time EPG schedules',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.bodySmall.copyWith(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Refresh EPG Guide',
                              icon: const Icon(Icons.refresh_rounded,
                                  color: AppColors.noirWhite),
                              onPressed: _loadCloudChannels,
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          onChanged: (val) =>
                              setState(() => _searchQuery = val),
                          style: const TextStyle(
                              color: Colors.white, fontSize: 13.5),
                          cursorColor: AppColors.noirWhite,
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search_rounded,
                                color: AppColors.textSecondary, size: 20),
                            hintText:
                                'Search channel name, number, or program...',
                            filled: true,
                            fillColor: AppColors.surfaceDark,
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 12),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                  color: AppColors.glassBorder),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                  color: AppColors.glassBorder),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                  color: AppColors.noirWhite),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Dynamic Category Pills
              SliverToBoxAdapter(
                child: MaxContentWidth(
                  child: SizedBox(
                    height: 42,
                    child: ListView.separated(
                      padding: EdgeInsets.symmetric(horizontal: hPad),
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      itemCount: categories.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, index) {
                        final cat = categories[index];
                        final selected = cat == _selectedCategory;
                        return ChoiceChip(
                          label: Text(cat),
                          selected: selected,
                          selectedColor: AppColors.noirWhite,
                          backgroundColor: AppColors.surfaceDark,
                          labelStyle: AppTypography.bodySmall.copyWith(
                            color: selected
                                ? AppColors.background
                                : AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                          onSelected: (_) =>
                              setState(() => _selectedCategory = cat),
                        );
                      },
                    ),
                  ),
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: 18)),

              // Spotlight Live Preview Card (with live media_kit preview)
              SliverToBoxAdapter(
                child: MaxContentWidth(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: hPad),
                    child: _buildSpotlightPlayer(
                      context,
                      activeChannel,
                      activeProgram,
                      height: isWide ? 310 : 240,
                    ),
                  ),
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: 26)),

              // Quick Channels Carousel
              SliverToBoxAdapter(
                child: MaxContentWidth(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: hPad),
                    child: Text(
                      'Tuned Channels (${_filteredChannels.length})',
                      style: AppTypography.titleLarge,
                    ),
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 12)),
              SliverToBoxAdapter(
                child: MaxContentWidth(
                  child: SizedBox(
                    height: 108,
                    child: ListView.separated(
                      padding: EdgeInsets.symmetric(horizontal: hPad),
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      itemCount: _filteredChannels.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 12),
                      itemBuilder: (_, index) {
                        final ch = _filteredChannels[index];
                        final isCurrent = ch.id == _activeChannel?.id;
                        return InkWell(
                          onTap: () => _tuneChannel(ch),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            width: 176,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              color: isCurrent
                                  ? AppColors.cardSurface
                                  : AppColors.surfaceDark,
                              border: Border.all(
                                color: isCurrent
                                    ? AppColors.noirWhite
                                    : AppColors.glassBorder,
                                width: isCurrent ? 1.5 : 1.0,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'CH ${ch.number}',
                                      style: AppTypography.badge.copyWith(
                                        color: isCurrent
                                            ? AppColors.noirWhite
                                            : AppColors.textMuted,
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.liveRed,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        'LIVE',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  ch.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.titleMedium,
                                ),
                                Text(
                                  '${ch.currentViewers} watching',
                                  style: AppTypography.bodySmall.copyWith(
                                    color: AppColors.textMuted,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: 28)),

              // EPG Schedule Header + Dynamic Time Axis
              SliverToBoxAdapter(
                child: MaxContentWidth(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: hPad),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text('Electronic Program Guide (EPG)',
                                  style: AppTypography.titleLarge),
                            ),
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppColors.liveRed,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Live Timeline',
                              style: AppTypography.bodySmall.copyWith(
                                color: AppColors.noirWhite,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 9),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceDark,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.glassBorder),
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: isMobile ? 104 : 150,
                                child: Text(
                                  'CHANNEL',
                                  style: AppTypography.badge.copyWith(
                                    color: AppColors.textMuted,
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: axisLabels
                                      .map((t) => Text(
                                            t,
                                            style: AppTypography.bodySmall
                                                .copyWith(
                                              color: t == axisLabels.first
                                                  ? AppColors.noirWhite
                                                  : AppColors.textMuted,
                                              fontSize: 10.5,
                                              fontWeight: t == axisLabels.first
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                            ),
                                          ))
                                      .toList(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: 10)),

              // EPG Schedule Rows
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (_, index) {
                    final ch = _filteredChannels[index];
                    return MaxContentWidth(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                            horizontal: hPad, vertical: 6),
                        child: _buildEpgChannelRow(ch, isMobile: isMobile),
                      ),
                    );
                  },
                  childCount: _filteredChannels.length,
                ),
              ),

              SliverToBoxAdapter(
                child: SizedBox(height: isMobile ? 110 : 48),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSpotlightPlayer(
    BuildContext context,
    LiveChannel channel,
    LiveProgram? program, {
    required double height,
  }) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.glassBorderBright),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CinemaImage(
              imageUrl: channel.logoUrl,
              fit: BoxFit.cover,
            ),
            if (_previewReady && _previewController != null)
              IgnorePointer(
                child: Opacity(
                  opacity: 0.92,
                  child: Video(
                    controller: _previewController!,
                    controls: NoVideoControls,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.black.withValues(alpha: 0.45),
                    Colors.black.withValues(alpha: 0.25),
                    Colors.black.withValues(alpha: 0.92),
                  ],
                  stops: const [0.0, 0.4, 1.0],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),

            // Top Spotlight Bar
            Positioned(
              top: 12,
              left: 14,
              right: 14,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3.5),
                        decoration: BoxDecoration(
                          color: AppColors.liveRed,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.circle, size: 6, color: Colors.white),
                            SizedBox(width: 4),
                            Text(
                              'LIVE FEED',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 3.5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: AppColors.glassBorder),
                        ),
                        child: Text(
                          'CH ${channel.number} • ${channel.name}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: _isMuted ? 'Unmute Preview' : 'Mute Preview',
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black.withValues(alpha: 0.45),
                        ),
                        icon: Icon(
                          _isMuted
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                        onPressed: _togglePreviewMute,
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: 'Fullscreen Player',
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black.withValues(alpha: 0.45),
                        ),
                        icon: const Icon(
                          Icons.fullscreen_rounded,
                          color: AppColors.noirWhite,
                          size: 22,
                        ),
                        onPressed: () => _watchFullscreen(channel),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Bottom Program Info & CTA
            Positioned(
              left: 16,
              right: 16,
              bottom: 14,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    program?.title ?? '${channel.name} Live',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.titleLarge,
                  ),
                  if ((program?.description ?? '').isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      program!.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodySmall
                          .copyWith(color: AppColors.textSecondary),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: program?.progress ?? 0.5,
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.16),
                            color: AppColors.noirWhite,
                            minHeight: 3.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      if (program != null)
                        Text(
                          '${program.startTime} - ${program.endTime}',
                          style: AppTypography.bodySmall.copyWith(
                            color: AppColors.noirSilver,
                            fontSize: 11,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.noirWhite,
                      foregroundColor: AppColors.background,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    onPressed: () => _watchFullscreen(channel),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: const Text(
                      'Watch Fullscreen',
                      style: TextStyle(fontWeight: FontWeight.w700),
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

  Widget _buildEpgChannelRow(LiveChannel channel, {required bool isMobile}) {
    final isSelected = channel.id == _activeChannel?.id;
    final currentProg = channel.currentProgram;
    final upcomingProg = channel.schedule.length > 1 ? channel.schedule[1] : null;

    return Container(
      decoration: BoxDecoration(
        color: isSelected ? AppColors.cardSurface : AppColors.surfaceDark,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isSelected ? AppColors.noirWhite : AppColors.glassBorder,
          width: isSelected ? 1.2 : 1.0,
        ),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: () => _tuneChannel(channel),
            borderRadius:
                const BorderRadius.horizontal(left: Radius.circular(11)),
            child: Container(
              width: isMobile ? 110 : 150,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: const BoxDecoration(
                border: Border(right: BorderSide(color: AppColors.glassBorder)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'CH ${channel.number}',
                        style: AppTypography.badge.copyWith(
                          color: isSelected
                              ? AppColors.noirWhite
                              : AppColors.textMuted,
                          fontSize: 10,
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (isSelected)
                        const SoundwaveVisualizer(
                          barCount: 3,
                          height: 11,
                          primaryColor: AppColors.noirWhite,
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    channel.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.titleMedium.copyWith(fontSize: 12.5),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Row(
              children: [
                if (currentProg != null)
                  Expanded(
                    flex: 6,
                    child: InkWell(
                      onTap: () {
                        _tuneChannel(channel);
                        _watchFullscreen(channel);
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 5, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: AppColors.liveRed,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text(
                                    'NOW',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 8,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    currentProg.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.titleMedium
                                        .copyWith(fontSize: 12),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${currentProg.startTime} - ${currentProg.endTime} • ${currentProg.resolution}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodySmall.copyWith(
                                color: AppColors.textMuted,
                                fontSize: 10.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (upcomingProg != null && !isMobile)
                  Expanded(
                    flex: 4,
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: const BoxDecoration(
                        border:
                            Border(left: BorderSide(color: AppColors.glassBorder)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            upcomingProg.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodySmall
                                .copyWith(color: AppColors.textSecondary),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            upcomingProg.startTime,
                            style: AppTypography.bodySmall.copyWith(
                              color: AppColors.textMuted,
                              fontSize: 10.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
