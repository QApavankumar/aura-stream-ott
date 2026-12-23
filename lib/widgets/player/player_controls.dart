import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:aura_stream/models/track_models.dart';
import 'package:aura_stream/theme/player_theme.dart';
import 'player_timeline.dart';

/// Complete Futuristic HUD Player Controls Overlay
class PlayerControls extends StatelessWidget {
  final bool isPlaying;
  final bool isBuffering;
  final Duration position;
  final Duration duration;
  final Duration buffered;
  final double volume;
  final bool isMuted;
  final String title;
  final String subtitle;
  final AudioTrackOption selectedAudio;
  final SubtitleTrackOption selectedSubtitle;
  final QualityOption selectedQuality;
  final ScreenMode screenMode;

  final VoidCallback onPlayPause;
  final VoidCallback onRewind10;
  final VoidCallback onForward10;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<bool>? onSeekingChanged;
  final ValueChanged<double> onVolumeChanged;
  final VoidCallback onToggleMute;
  final VoidCallback onOpenAudioSubtitles;
  final VoidCallback onToggleScreenMode;
  final VoidCallback? onToggleSubtitles;
  final VoidCallback? onBack;
  final bool isSettingsOpen;
  final double playbackSpeed;
  final VoidCallback? onCycleSpeed;
  final VoidCallback? onPreviousEpisode;
  final VoidCallback? onNextEpisode;
  final bool isFullscreen;
  final VoidCallback? onToggleFullscreen;

  const PlayerControls({
    super.key,
    required this.isPlaying,
    required this.isBuffering,
    required this.position,
    required this.duration,
    required this.buffered,
    required this.volume,
    required this.isMuted,
    required this.title,
    required this.subtitle,
    required this.selectedAudio,
    required this.selectedSubtitle,
    required this.selectedQuality,
    this.screenMode = ScreenMode.fitContain,
    required this.onPlayPause,
    required this.onRewind10,
    required this.onForward10,
    required this.onSeek,
    this.onSeekingChanged,
    required this.onVolumeChanged,
    required this.onToggleMute,
    required this.onOpenAudioSubtitles,
    required this.onToggleScreenMode,
    this.onToggleSubtitles,
    this.onBack,
    this.isSettingsOpen = false,
    this.playbackSpeed = 1.0,
    this.onCycleSpeed,
    this.onPreviousEpisode,
    this.onNextEpisode,
    this.isFullscreen = false,
    this.onToggleFullscreen,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Top and Bottom Scrim Gradients for contrast
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 120,
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xE606070A),
                  Colors.transparent,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
        ),
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          height: 140,
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.transparent,
                  Color(0xF006070A),
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
        ),

        // Controls Content
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildTopBar(context),
                _buildCenterControls(),
                _buildBottomBar(),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTopBar(BuildContext context) {
    return Row(
      children: [
        // Back Button
        if (onBack != null)
          InkWell(
            onTap: onBack,
            borderRadius: BorderRadius.circular(12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.white.withOpacity(0.15),
                      width: 1,
                    ),
                  ),
                  child: const Icon(
                    Icons.arrow_back_ios_new_rounded,
                    color: PlayerTheme.textMain,
                    size: 18,
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(width: 16),

        // Title and Metadata (top-right CC/Audio/Quality pills moved into Settings gear)
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: PlayerTheme.textMain,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                ),
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: const TextStyle(
                  color: PlayerTheme.textMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCenterControls() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (onPreviousEpisode != null) ...[
          IconButton(
            tooltip: 'Previous Episode',
            onPressed: onPreviousEpisode,
            icon: const Icon(
              Icons.skip_previous_rounded,
              color: PlayerTheme.textMain,
              size: 32,
            ),
          ),
          const SizedBox(width: 14),
        ],
        // Quick Rewind -10s
        InkWell(
          onTap: onRewind10,
          borderRadius: BorderRadius.circular(30),
          child: ClipOval(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.4),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withOpacity(0.18),
                    width: 1,
                  ),
                ),
                child: const Icon(
                  Icons.replay_10_rounded,
                  color: PlayerTheme.textMain,
                  size: 26,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 32),

        // Clean White Noir Center Play/Pause Button (Panel 4)
        InkWell(
          onTap: onPlayPause,
          borderRadius: BorderRadius.circular(40),
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 24,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Center(
              child: Icon(
                isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: Colors.black,
                size: 40,
              ),
            ),
          ),
        ),
        const SizedBox(width: 32),

        // Quick Forward +10s
        InkWell(
          onTap: onForward10,
          borderRadius: BorderRadius.circular(30),
          child: ClipOval(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.4),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withOpacity(0.18),
                    width: 1,
                  ),
                ),
                child: const Icon(
                  Icons.forward_10_rounded,
                  color: PlayerTheme.textMain,
                  size: 26,
                ),
              ),
            ),
          ),
        ),
        if (onNextEpisode != null) ...[
          const SizedBox(width: 14),
          IconButton(
            tooltip: 'Next Episode',
            onPressed: onNextEpisode,
            icon: const Icon(
              Icons.skip_next_rounded,
              color: PlayerTheme.textMain,
              size: 32,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildBottomBar() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Scrubber Timeline
        PlayerTimeline(
          position: position,
          duration: duration,
          buffered: buffered,
          onSeek: onSeek,
          onSeekingChanged: onSeekingChanged,
        ),
        const SizedBox(height: 10),

        // Bottom Controls Toolbar
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Left: Mini Play/Pause + Volume Control
            Row(
              children: [
                IconButton(
                  onPressed: onPlayPause,
                  icon: Icon(
                    isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    color: PlayerTheme.textMain,
                    size: 22,
                  ),
                  splashRadius: 20,
                ),
                IconButton(
                  onPressed: onToggleMute,
                  icon: Icon(
                    isMuted || volume == 0
                        ? Icons.volume_off_rounded
                        : volume < 0.5
                            ? Icons.volume_down_rounded
                            : Icons.volume_up_rounded,
                    color: PlayerTheme.cyanAccent,
                    size: 20,
                  ),
                  splashRadius: 20,
                ),
                SizedBox(
                  width: 90,
                  child: SliderTheme(
                    data: SliderThemeData(
                      trackHeight: 3,
                      thumbShape:
                          const RoundSliderThumbShape(enabledThumbRadius: 6),
                      overlayShape:
                          const RoundSliderOverlayShape(overlayRadius: 12),
                      activeTrackColor: PlayerTheme.cyanAccent,
                      inactiveTrackColor: Colors.white.withOpacity(0.2),
                      thumbColor: Colors.white,
                      overlayColor: PlayerTheme.cyanAccent.withOpacity(0.2),
                    ),
                    child: Slider(
                      value: isMuted ? 0.0 : volume,
                      min: 0.0,
                      max: 1.0,
                      onChanged: onVolumeChanged,
                    ),
                  ),
                ),
              ],
            ),

            // Right: Speed + YouTube-style Settings Gear + Fullscreen + Screen Fit
            Row(
              children: [
                // Playback Speed Pill
                if (onCycleSpeed != null) ...[
                  Tooltip(
                    message: 'Playback Speed',
                    child: InkWell(
                      onTap: onCycleSpeed,
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.2),
                          ),
                        ),
                        child: Text(
                          '${playbackSpeed == playbackSpeed.roundToDouble() ? playbackSpeed.toStringAsFixed(0) : playbackSpeed}x',
                          style: const TextStyle(
                            color: PlayerTheme.textMain,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],

                // YouTube-style Settings Gear (Quality / Audio / Captions)
                IconButton(
                  tooltip: 'Settings (Quality, Audio, Captions)',
                  onPressed: onOpenAudioSubtitles,
                  icon: AnimatedRotation(
                    turns: isSettingsOpen ? 0.125 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      Icons.settings_rounded,
                      color: isSettingsOpen
                          ? Colors.white
                          : PlayerTheme.textMain,
                      size: 21,
                    ),
                  ),
                  splashRadius: 20,
                ),
                const SizedBox(width: 2),

                // Fullscreen Toggle
                if (onToggleFullscreen != null) ...[
                  IconButton(
                    tooltip: isFullscreen ? 'Exit Fullscreen' : 'Fullscreen',
                    onPressed: onToggleFullscreen,
                    icon: Icon(
                      isFullscreen
                          ? Icons.fullscreen_exit_rounded
                          : Icons.fullscreen_rounded,
                      color: PlayerTheme.textMain,
                      size: 23,
                    ),
                    splashRadius: 20,
                  ),
                  const SizedBox(width: 4),
                ],

                // Screen mode toggle with visual indicator
                Tooltip(
                  message: 'Screen: ${screenMode.label}',
                  child: InkWell(
                    onTap: onToggleScreenMode,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: PlayerTheme.cyanAccent.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: PlayerTheme.cyanAccent.withOpacity(0.35),
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            screenMode.icon,
                            color: PlayerTheme.cyanAccent,
                            size: 18,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            screenMode.label,
                            style: const TextStyle(
                              color: PlayerTheme.cyanAccent,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
