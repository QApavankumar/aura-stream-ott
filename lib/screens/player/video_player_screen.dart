import 'dart:async';
import 'dart:ui';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';

import 'package:aura_stream/models/subtitle_data.dart';
import 'package:aura_stream/models/track_models.dart';
import 'package:aura_stream/theme/player_theme.dart';
import 'package:aura_stream/widgets/player/audio_subtitle_drawer.dart';
import 'package:aura_stream/widgets/player/player_controls.dart';
import 'package:aura_stream/widgets/player/skip_indicator.dart';
import 'package:aura_stream/widgets/player/subtitle_overlay.dart';
import '../../providers/auth_provider.dart';
import '../../providers/profile_provider.dart';
import '../../services/supabase_media_service.dart';
import '../../widgets/dialogs/vip_upgrade_dialog.dart';

/// Represents one playable item in a series/episode queue.
class PlayerPlaylistEntry {
  final String title;
  final String subtitle;
  final String videoUrl;
  final String? thumbnailUrl;
  final int? seasonNumber;
  final int? episodeNumber;

  const PlayerPlaylistEntry({
    required this.title,
    required this.subtitle,
    required this.videoUrl,
    this.thumbnailUrl,
    this.seasonNumber,
    this.episodeNumber,
  });
}

/// Router payload for launching the player with episode playlist navigation.
class PlayerLaunchArgs {
  final String movieId;
  final List<PlayerPlaylistEntry> playlist;
  final int initialIndex;

  const PlayerLaunchArgs({
    required this.movieId,
    required this.playlist,
    this.initialIndex = 0,
  });
}

/// Fullscreen Landscape Futuristic Video Player Screen
/// Member 1 Video Player Module for OTT Streaming App
class VideoPlayerScreen extends StatefulWidget {
  final String? movieId;
  final String videoUrl;
  final String title;
  final String subtitle;
  final String? thumbnailUrl;
  final List<PlayerPlaylistEntry> playlist;
  final int initialPlaylistIndex;

  const VideoPlayerScreen({
    super.key,
    this.movieId,
    String? videoUrl,
    String? streamUrl,
    this.title = 'CHRONO HORIZON: VOID ODYSSEY',
    this.subtitle = 'S1 : E1 • Neural Frontier',
    this.thumbnailUrl,
    this.playlist = const [],
    this.initialPlaylistIndex = 0,
  }) : videoUrl = streamUrl ??
            videoUrl ??
            'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8';

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen>
    with SingleTickerProviderStateMixin {
  // MediaKit Player & VideoController
  late final Player _player;
  late final VideoController _controller;

  // Stream Subscriptions
  final List<StreamSubscription> _subscriptions = [];

  // Playback State
  bool _isPlaying = false;
  bool _isBuffering = true;
  bool _isAutoplayRestricted = false;
  bool _pendingWebHlsPlay = false;
  Timer? _webHlsErrorTimer;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _buffered = Duration.zero;
  double _volume = 1.0;
  bool _isMuted = false;
  double _playbackSpeed = 1.0;
  bool _isFullscreen = true;
  String? _errorMessage;

  // Playlist & Resume State
  late int _currentPlaylistIndex;
  bool _didResumeFromHistory = false;
  double? _savedResumeFraction;
  Timer? _progressSyncTimer;
  List<AudioTrack> _nativeAudioTracks = [];
  List<SubtitleTrack> _nativeSubtitleTracks = [];
  List<VideoTrack> _nativeVideoTracks = [];

  // UI Control State
  bool _showControls = true;
  Timer? _autoHideTimer;
  Offset? _lastHoverPosition;
  bool _isSeeking = false;
  bool _isDrawerOpen = false;

  // Double-tap Skip Indicator State
  bool _showSkipIndicator = false;
  bool _skipIsForward = true;
  int _skipCounter = 0;

  // Mock Track Selections
  AudioTrackOption _selectedAudio = AudioTrackOption.defaultTracks.first;
  SubtitleTrackOption _selectedSubtitle =
      SubtitleTrackOption.defaultSubtitles.first;
  QualityOption _selectedQuality = QualityOption.defaultQualities.first;

  // Subtitle Toast Notification State
  bool _showSubtitleToast = false;
  String? _subtitleToastMessage;
  Timer? _subtitleToastTimer;

  // Screen Mode (BoxFit / sizing)
  ScreenMode _screenMode = ScreenMode.fitContain;
  bool _isHalfScreen = false;

  // Controls Fade Animation Controller
  late final AnimationController _controlsFadeController;
  late final Animation<double> _controlsFadeAnimation;

  PlayerPlaylistEntry? get _activeEntry => widget.playlist.isNotEmpty
      ? widget.playlist[_currentPlaylistIndex]
      : null;

  bool get _showSkipIntro =>
      _errorMessage == null &&
      !_isAutoplayRestricted &&
      !_isDrawerOpen &&
      _duration >= const Duration(seconds: 120) &&
      _position >= const Duration(seconds: 5) &&
      _position <= const Duration(seconds: 80);

  String get _activeVideoUrl => widget.playlist.isNotEmpty
      ? widget.playlist[_currentPlaylistIndex].videoUrl
      : widget.videoUrl;

  String get _activeTitle => widget.playlist.isNotEmpty
      ? widget.playlist[_currentPlaylistIndex].title
      : widget.title;

  String get _activeSubtitle => widget.playlist.isNotEmpty
      ? widget.playlist[_currentPlaylistIndex].subtitle
      : widget.subtitle;

  @override
  void initState() {
    super.initState();
    _currentPlaylistIndex = widget.playlist.isNotEmpty
        ? widget.initialPlaylistIndex.clamp(0, widget.playlist.length - 1)
        : 0;

    // 1. Lock screen to landscape & immersive mode
    _lockLandscapeAndImmersive();

    // 2. Setup Animation
    _controlsFadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: 1.0,
    );
    _controlsFadeAnimation = CurvedAnimation(
      parent: _controlsFadeController,
      curve: Curves.easeInOut,
    );

    // 3. Load saved watch_history progress, then initialize MediaKit Player
    _loadSavedProgress();
    _initializePlayer();

    // 4. Periodic progress sync every 10s
    _progressSyncTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_isPlaying) _syncWatchProgress();
    });

    // 5. Start Auto-Hide Timer
    _startAutoHideTimer();
  }

  Future<void> _loadSavedProgress() async {
    try {
      final profile = context.read<ProfileProvider>().activeProfile;
      final id = widget.movieId;
      if (profile == null || id == null || id.isEmpty) return;
      final state = await SupabaseMediaService().fetchWatchState(
        profileId: profile.id,
        movieId: id,
      );
      if (state == null) return;

      final activeEntry = _activeEntry;
      final matchesEpisode = activeEntry == null ||
          activeEntry.seasonNumber == null ||
          state.seasonNumber == null ||
          (activeEntry.seasonNumber == state.seasonNumber &&
              activeEntry.episodeNumber == state.episodeNumber);

      if (matchesEpisode &&
          state.progress > 0.02 &&
          state.progress < 0.95) {
        _savedResumeFraction = state.progress;
        if (!_didResumeFromHistory && _duration.inSeconds > 10 && mounted) {
          _didResumeFromHistory = true;
          final targetMs = (_duration.inMilliseconds * state.progress).round();
          _player.seek(Duration(milliseconds: targetMs));
        }
      }
    } catch (_) {}
  }

  void _lockLandscapeAndImmersive() {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  void _restoreOrientationsAndUI() {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  void _initializePlayer() {
    _player = Player();
    _controller = VideoController(_player);

    // Subscribe to state streams
    _subscriptions.add(
      _player.stream.playing.listen((playing) {
        if (!mounted) return;
        setState(() {
          _isPlaying = playing;
        });
        if (playing) {
          _startAutoHideTimer();
        } else {
          _cancelAutoHideTimer();
        }
      }),
    );

    _subscriptions.add(
      _player.stream.buffering.listen((buffering) {
        if (!mounted) return;
        setState(() {
          _isBuffering = buffering;
        });
        // On Flutter Web, media_kit opens HLS (.m3u8) with play:false to avoid
        // rejecting element.play() before hls.js attaches MediaSource.
        if (_pendingWebHlsPlay && !buffering) {
          _startPendingWebHlsPlayback();
        }
      }),
    );

    _subscriptions.add(
      _player.stream.position.listen((pos) {
        if (!mounted || _isSeeking) return;
        setState(() {
          _position = pos;
        });
      }),
    );

    _subscriptions.add(
      _player.stream.duration.listen((dur) {
        if (!mounted) return;
        setState(() {
          _duration = dur;
        });
        if (_pendingWebHlsPlay && dur > Duration.zero) {
          _startPendingWebHlsPlayback();
        }
        if (!_didResumeFromHistory &&
            _savedResumeFraction != null &&
            dur.inSeconds > 10) {
          _didResumeFromHistory = true;
          final targetMs = (dur.inMilliseconds * _savedResumeFraction!).round();
          _player.seek(Duration(milliseconds: targetMs));
        }
      }),
    );

    _subscriptions.add(
      _player.stream.tracks.listen((tracks) {
        if (!mounted) return;
        _nativeAudioTracks = tracks.audio
            .where((t) => t.id != 'auto' && t.id != 'no')
            .toList();
        _nativeSubtitleTracks = tracks.subtitle
            .where((t) => t.id != 'auto' && t.id != 'no')
            .toList();
        _nativeVideoTracks = tracks.video
            .where((t) => t.id != 'auto' && t.id != 'no')
            .toList();
      }),
    );

    _subscriptions.add(
      _player.stream.completed.listen((completed) {
        if (!mounted || !completed) return;
        _syncWatchProgress();
        if (widget.playlist.isNotEmpty &&
            _currentPlaylistIndex + 1 < widget.playlist.length) {
          _playPlaylistIndex(_currentPlaylistIndex + 1);
        }
      }),
    );

    _subscriptions.add(
      _player.stream.buffer.listen((buf) {
        if (!mounted) return;
        setState(() {
          _buffered = buf;
        });
      }),
    );

    _subscriptions.add(
      _player.stream.error.listen((err) {
        if (!mounted) return;
        final errLower = err.toLowerCase();
        final isAutoplay = errLower.contains("didn't interact") ||
            errLower.contains("notallowederror") ||
            errLower.contains("autoplay") ||
            errLower.contains("play() failed") ||
            errLower.contains("user didn't interact") ||
            errLower.contains("play failed");

        final isTransientWebHlsError = kIsWeb &&
            _isHlsUrl(_activeVideoUrl) &&
            _pendingWebHlsPlay &&
            _duration == Duration.zero &&
            errLower.contains('no supported source');
        if (isTransientWebHlsError) {
          return;
        }

        setState(() {
          _isAutoplayRestricted = isAutoplay;
          _errorMessage = isAutoplay ? null : (err.isNotEmpty ? err : 'Stream playback error');
          _isBuffering = false;
          if (isAutoplay) {
            _showControls = true;
          }
        });
      }),
    );

    _loadStream();
  }

  bool _isHlsUrl(String url) => url.toLowerCase().contains('.m3u8');

  void _startPendingWebHlsPlayback() {
    if (!_pendingWebHlsPlay) return;
    _pendingWebHlsPlay = false;
    _webHlsErrorTimer?.cancel();
    _webHlsErrorTimer = null;
    _player.play();
  }

  void _loadStream() {
    _webHlsErrorTimer?.cancel();
    _webHlsErrorTimer = null;
    final url = _activeVideoUrl.trim();
    final deferPlayForWebHls = kIsWeb && _isHlsUrl(url);

    setState(() {
      _errorMessage = null;
      _isAutoplayRestricted = false;
      _isBuffering = true;
      _pendingWebHlsPlay = deferPlayForWebHls;
    });

    if (deferPlayForWebHls) {
      _webHlsErrorTimer = Timer(const Duration(seconds: 12), () {
        if (!mounted || !_pendingWebHlsPlay || _duration > Duration.zero) return;
        setState(() {
          _pendingWebHlsPlay = false;
          _isBuffering = false;
          _errorMessage =
              'Unable to load HLS video stream. Please check the URL or retry.';
        });
      });
    }

    try {
      // Wait for hls.js to attach MediaSource before calling play() on Web HLS streams
      _player.open(Media(url), play: !deferPlayForWebHls);
    } catch (e) {
      _pendingWebHlsPlay = false;
      _webHlsErrorTimer?.cancel();
      setState(() {
        _errorMessage = 'Failed to load HLS stream: $e';
        _isBuffering = false;
      });
    }
  }

  void _playPlaylistIndex(int index) {
    if (index < 0 || index >= widget.playlist.length) return;
    _syncWatchProgress();
    setState(() {
      _currentPlaylistIndex = index;
      _position = Duration.zero;
      _duration = Duration.zero;
      _didResumeFromHistory = true;
    });
    _loadStream();
  }

  void _handleCycleSpeed() {
    const speeds = [0.5, 1.0, 1.25, 1.5, 2.0];
    final idx = speeds.indexOf(_playbackSpeed);
    final next = speeds[(idx + 1) % speeds.length];
    setState(() => _playbackSpeed = next);
    _player.setRate(next);
    _startAutoHideTimer();
  }

  void _handleToggleFullscreen() {
    setState(() => _isFullscreen = !_isFullscreen);
    if (_isFullscreen) {
      _lockLandscapeAndImmersive();
    } else {
      _restoreOrientationsAndUI();
    }
    _startAutoHideTimer();
  }

  // Auto-Hide Controls
  void _startAutoHideTimer() {
    _cancelAutoHideTimer();
    if (!_isPlaying || _isSeeking || _isDrawerOpen) return;

    _autoHideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _isPlaying && !_isSeeking && !_isDrawerOpen) {
        setState(() {
          _showControls = false;
        });
        _controlsFadeController.reverse();
      }
    });
  }

  void _cancelAutoHideTimer() {
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
  }

  void _handleMouseMove(PointerEvent event) {
    if (_errorMessage != null || _isDrawerOpen) return;
    if (_lastHoverPosition != null &&
        (event.position - _lastHoverPosition!).distanceSquared < 1.0) {
      return;
    }
    _lastHoverPosition = event.position;
    if (!_showControls) {
      setState(() {
        _showControls = true;
      });
      _controlsFadeController.forward();
    }
    _startAutoHideTimer();
  }

  void _toggleControls() {
    if (_isDrawerOpen) {
      setState(() {
        _isDrawerOpen = false;
      });
      return;
    }

    setState(() {
      _showControls = !_showControls;
    });

    if (_showControls) {
      _controlsFadeController.forward();
      _startAutoHideTimer();
    } else {
      _controlsFadeController.reverse();
      _cancelAutoHideTimer();
    }
  }

  // Playback Actions
  void _handlePlayPause() {
    if (_isAutoplayRestricted) {
      setState(() {
        _isAutoplayRestricted = false;
      });
      _player.play();
      _startAutoHideTimer();
      return;
    }
    _player.playOrPause();
    _startAutoHideTimer();
  }

  void _handleSeek(Duration newPosition) {
    final clampedMs =
        newPosition.inMilliseconds.clamp(0, _duration.inMilliseconds);
    final target = Duration(milliseconds: clampedMs);
    setState(() {
      _position = target;
    });
    _player.seek(target);
    _startAutoHideTimer();
  }

  void _handleSeekingChanged(bool isSeeking) {
    setState(() {
      _isSeeking = isSeeking;
    });
    if (isSeeking) {
      _cancelAutoHideTimer();
    } else {
      _startAutoHideTimer();
    }
  }

  void _handleRewind10() {
    final newMs = (_position.inMilliseconds - 10000).clamp(0, _duration.inMilliseconds);
    _handleSeek(Duration(milliseconds: newMs));
    _triggerSkipIndicator(isForward: false);
  }

  void _handleForward10() {
    final newMs = (_position.inMilliseconds + 10000).clamp(0, _duration.inMilliseconds);
    _handleSeek(Duration(milliseconds: newMs));
    _triggerSkipIndicator(isForward: true);
  }

  void _triggerSkipIndicator({required bool isForward}) {
    setState(() {
      _skipIsForward = isForward;
      _showSkipIndicator = true;
      _skipCounter++;
    });
    _startAutoHideTimer();
  }

  void _handleVolumeChanged(double val) {
    setState(() {
      _volume = val;
      _isMuted = val == 0.0;
    });
    _player.setVolume(val * 100.0);
    _startAutoHideTimer();
  }

  void _handleToggleMute() {
    setState(() {
      _isMuted = !_isMuted;
    });
    if (_isMuted) {
      _player.setVolume(0.0);
    } else {
      _player.setVolume((_volume > 0 ? _volume : 0.5) * 100.0);
    }
    _startAutoHideTimer();
  }

  void _handleToggleScreenMode() {
    const modes = ScreenMode.values;
    final nextIndex = (modes.indexOf(_screenMode) + 1) % modes.length;
    setState(() {
      _screenMode = modes[nextIndex];
      _isHalfScreen = _screenMode == ScreenMode.halfScreen;
    });
    _startAutoHideTimer();
  }

  void _handleToggleSubtitles() {
    final subOptions = SubtitleTrackOption.defaultSubtitles;
    // Cycle between Off -> Telugu -> English -> Hindi -> Spanish -> Off
    final currentIndex =
        subOptions.indexWhere((s) => s.id == _selectedSubtitle.id);
    final nextIndex = (currentIndex + 1) % subOptions.length;
    final nextSub = subOptions[nextIndex];

    _applySubtitleSelection(nextSub);
    _startAutoHideTimer();
  }

  void _applySubtitleSelection(SubtitleTrackOption sub) {
    if (sub.id == 'off') {
      _player.setSubtitleTrack(SubtitleTrack.no());
    } else if (_nativeSubtitleTracks.isNotEmpty) {
      final matched = _nativeSubtitleTracks.firstWhere(
        (t) =>
            (t.language ?? '').toLowerCase().contains(sub.id.toLowerCase()) ||
            (t.title ?? '').toLowerCase().contains(sub.label.toLowerCase()),
        orElse: () => _nativeSubtitleTracks.first,
      );
      _player.setSubtitleTrack(matched);
    }

    setState(() {
      _selectedSubtitle = sub;
      _subtitleToastMessage =
          sub.id == 'off' ? 'Subtitles: Off' : 'Subtitles: ${sub.label}';
      _showSubtitleToast = true;
    });

    _subtitleToastTimer?.cancel();
    _subtitleToastTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) {
        setState(() {
          _showSubtitleToast = false;
        });
      }
    });
  }

  void _syncWatchProgress() {
    if (_duration.inSeconds <= 0 || _position.inSeconds <= 0) return;
    try {
      final progress = (_position.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0);
      final remainingSecs = (_duration - _position).inSeconds;
      final remainingMins = (remainingSecs / 60).ceil();
      final remainingStr = '${remainingMins}m remaining';

      final profile = context.read<ProfileProvider>().activeProfile;
      if (profile != null) {
        final id = widget.movieId ??
            widget.title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_');
        final activeEntry = _activeEntry;
        SupabaseMediaService().saveWatchProgress(
          profileId: profile.id,
          movieId: id,
          progress: progress,
          remainingTime: remainingStr,
          seasonNumber: activeEntry?.seasonNumber,
          episodeNumber: activeEntry?.episodeNumber,
        );
      }
    } catch (_) {}
  }

  void _applyVideoQuality(QualityOption quality) {
    if (quality.id == 'auto') {
      _player.setVideoTrack(VideoTrack.auto());
    } else if (_nativeVideoTracks.isNotEmpty) {
      final targetHeight = switch (quality.id) {
        '4k' => 2160,
        '1080p' => 1080,
        '720p' => 720,
        '480p' => 480,
        _ => 1080,
      };
      VideoTrack? bestMatch;
      var smallestDiff = 1 << 30;
      for (final track in _nativeVideoTracks) {
        final h = track.h;
        if (h == null || h <= 0) continue;
        final diff = (h - targetHeight).abs();
        if (diff < smallestDiff) {
          smallestDiff = diff;
          bestMatch = track;
        }
      }
      if (bestMatch != null) {
        _player.setVideoTrack(bestMatch);
      } else {
        _player.setVideoTrack(VideoTrack.auto());
      }
    }

    setState(() {
      _selectedQuality = quality;
      _subtitleToastMessage = 'Quality: ${quality.label}';
      _showSubtitleToast = true;
    });

    _subtitleToastTimer?.cancel();
    _subtitleToastTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) {
        setState(() {
          _showSubtitleToast = false;
        });
      }
    });
  }

  void _handleSkipIntro() {
    _handleSeek(const Duration(seconds: 85));
  }

  @override
  void dispose() {
    _progressSyncTimer?.cancel();
    _webHlsErrorTimer?.cancel();
    _syncWatchProgress();
    _cancelAutoHideTimer();
    _subtitleToastTimer?.cancel();
    _controlsFadeController.dispose();
    for (final s in _subscriptions) {
      s.cancel();
    }
    _player.dispose();
    _restoreOrientationsAndUI();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): _handlePlayPause,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): _handleRewind10,
        const SingleActivator(LogicalKeyboardKey.arrowRight): _handleForward10,
        const SingleActivator(LogicalKeyboardKey.keyM): _handleToggleMute,
        const SingleActivator(LogicalKeyboardKey.keyF):
            _handleToggleFullscreen,
        const SingleActivator(LogicalKeyboardKey.keyC): _handleToggleSubtitles,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: MouseRegion(
            cursor: (_showControls ||
                    _isDrawerOpen ||
                    _errorMessage != null ||
                    !_isPlaying)
                ? SystemMouseCursors.basic
                : SystemMouseCursors.none,
            onEnter: _handleMouseMove,
            onHover: _handleMouseMove,
            child: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Raw Video View
          _isHalfScreen
              ? Align(
                  alignment: Alignment.center,
                  child: SizedBox(
                    height: MediaQuery.of(context).size.height * 0.5,
                    child: Video(
                      controller: _controller,
                      controls: NoVideoControls,
                      fit: BoxFit.contain,
                    ),
                  ),
                )
              : Center(
                  child: Video(
                    controller: _controller,
                    controls: NoVideoControls,
                    fit: _screenMode.boxFit,
                  ),
                ),

          // 2. Gesture Detector for Screen Taps & Double Taps
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _toggleControls,
            onDoubleTapDown: (details) {
              final xPos = details.localPosition.dx;
              if (xPos < screenWidth * 0.40) {
                // Double tap on left side -> Rewind 10s
                _handleRewind10();
              } else if (xPos > screenWidth * 0.60) {
                // Double tap on right side -> Forward 10s
                _handleForward10();
              } else {
                // Center double tap toggles play/pause
                _handlePlayPause();
              }
            },
            child: Container(color: Colors.transparent),
          ),

          // 3. Skip Indicator Overlay (-10s / +10s)
          if (_showSkipIndicator)
            Positioned.fill(
              key: ValueKey(_skipCounter),
              child: Align(
                alignment: _skipIsForward
                    ? const Alignment(0.65, 0.0)
                    : const Alignment(-0.65, 0.0),
                child: SkipIndicatorOverlay(
                  isForward: _skipIsForward,
                  onDismissed: () {
                    if (mounted) {
                      setState(() {
                        _showSkipIndicator = false;
                      });
                    }
                  },
                ),
              ),
            ),

          // 3b. Subtitle Text Overlay (timed mock cues)
          if (_selectedSubtitle.id != 'off')
            SubtitleOverlay(
              cues: getSubtitleCuesForTrack(_selectedSubtitle.id),
              position: _position,
              controlsVisible: _showControls,
            ),

          // 3c. Subtitle Status Notification Toast
          if (_showSubtitleToast && _subtitleToastMessage != null)
            _buildSubtitleToast(),

          // 4. Loading / Buffering Spinner
          if (_isBuffering && _errorMessage == null && !_isAutoplayRestricted)
            Center(
              child: _buildFuturisticLoadingIndicator(),
            ),

          // 4b. Autoplay Initial Interaction Prompt
          if (_isAutoplayRestricted)
            Center(
              child: _buildAutoplayPrompt(),
            ),

          // 5. Error View Overlay
          if (_errorMessage != null)
            Center(
              child: _buildErrorOverlay(),
            ),

          // 6. Player Controls HUD Overlay
          if (_showControls && _errorMessage == null)
            FadeTransition(
              opacity: _controlsFadeAnimation,
              child: PlayerControls(
                isPlaying: _isPlaying,
                isBuffering: _isBuffering,
                position: _position,
                duration: _duration,
                buffered: _buffered,
                volume: _volume,
                isMuted: _isMuted,
                title: _activeTitle,
                subtitle: _activeSubtitle,
                selectedAudio: _selectedAudio,
                selectedSubtitle: _selectedSubtitle,
                selectedQuality: _selectedQuality,
                screenMode: _screenMode,
                playbackSpeed: _playbackSpeed,
                onCycleSpeed: _handleCycleSpeed,
                isFullscreen: _isFullscreen,
                onToggleFullscreen: _handleToggleFullscreen,
                onPreviousEpisode: widget.playlist.isNotEmpty &&
                        _currentPlaylistIndex > 0
                    ? () => _playPlaylistIndex(_currentPlaylistIndex - 1)
                    : null,
                onNextEpisode: widget.playlist.isNotEmpty &&
                        _currentPlaylistIndex + 1 < widget.playlist.length
                    ? () => _playPlaylistIndex(_currentPlaylistIndex + 1)
                    : null,
                onPlayPause: _handlePlayPause,
                onRewind10: _handleRewind10,
                onForward10: _handleForward10,
                onSeek: _handleSeek,
                onSeekingChanged: _handleSeekingChanged,
                onVolumeChanged: _handleVolumeChanged,
                onToggleMute: _handleToggleMute,
                onOpenAudioSubtitles: () {
                  setState(() {
                    _isDrawerOpen = true;
                  });
                  _cancelAutoHideTimer();
                },
                onToggleScreenMode: _handleToggleScreenMode,
                onToggleSubtitles: _handleToggleSubtitles,
                onBack: () {
                  Navigator.of(context).maybePop();
                },
              ),
            ),

          // 6b. Timed Skip Intro Pill Button
          if (_showSkipIntro)
            Positioned(
              right: 24,
              bottom: _showControls ? 124 : 36,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.black.withValues(alpha: 0.78),
                  foregroundColor: Colors.white,
                  side: BorderSide(
                    color: Colors.white.withValues(alpha: 0.35),
                    width: 1.0,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                onPressed: _handleSkipIntro,
                icon: const Icon(Icons.skip_next_rounded, size: 20),
                label: const Text(
                  'Skip Intro',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ),

          // 7. Audio & Subtitles Slide-over Frosted Glass Drawer
          if (_isDrawerOpen)
            AudioSubtitleDrawer(
              selectedAudio: _selectedAudio,
              selectedSubtitle: _selectedSubtitle,
              selectedQuality: _selectedQuality,
              maxAllowedHeight: _maxAllowedQualityHeight(context),
              onAudioSelected: (audio) {
                if (_nativeAudioTracks.isNotEmpty) {
                  final matched = _nativeAudioTracks.firstWhere(
                    (t) => (t.language ?? '')
                        .toLowerCase()
                        .contains(audio.id.toLowerCase()),
                    orElse: () => _nativeAudioTracks.first,
                  );
                  _player.setAudioTrack(matched);
                }
                setState(() {
                  _selectedAudio = audio;
                });
              },
              onSubtitleSelected: (sub) {
                _applySubtitleSelection(sub);
              },
              onQualitySelected: (quality) {
                _applyVideoQuality(quality);
              },
              onLockedQualityTapped: (quality) {
                setState(() => _isDrawerOpen = false);
                VipUpgradeDialog.show(
                  context,
                  titleContext: '${quality.label} Streaming',
                  reasonLabel: quality.id == '4k'
                      ? 'Requires Premium 4K'
                      : 'Requires Super or Premium 4K',
                );
              },
              onClose: () {
                setState(() {
                  _isDrawerOpen = false;
                });
                _startAutoHideTimer();
              },
            ),
        ],
      ),
          ),
        ),
      ),
    );
  }

  int _maxAllowedQualityHeight(BuildContext context) {
    try {
      final q = context.read<AuthProvider>().maxQuality.toLowerCase();
      if (q.contains('4k') || q.contains('2160')) return 2160;
      if (q.contains('1080')) return 1080;
      return 720;
    } catch (_) {
      return 720;
    }
  }

  Widget _buildSubtitleToast() {
    return Positioned(
      top: 80,
      left: 0,
      right: 0,
      child: Center(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 9,
              ),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.75),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: PlayerTheme.cyanAccent.withOpacity(0.6),
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: PlayerTheme.cyanAccent.withOpacity(0.3),
                    blurRadius: 18,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _selectedSubtitle.id == 'off'
                        ? Icons.closed_caption_disabled_rounded
                        : Icons.closed_caption_rounded,
                    color: PlayerTheme.cyanAccent,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _subtitleToastMessage ?? '',
                    style: const TextStyle(
                      color: PlayerTheme.textMain,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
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

  Widget _buildAutoplayPrompt() {
    return InkWell(
      onTap: _handlePlayPause,
      borderRadius: BorderRadius.circular(30),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.65),
              borderRadius: BorderRadius.circular(30),
              border: Border.all(
                color: PlayerTheme.cyanAccent.withOpacity(0.7),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: PlayerTheme.cyanAccent.withOpacity(0.35),
                  blurRadius: 28,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [
                        PlayerTheme.cyanAccent,
                        PlayerTheme.purpleAccent,
                      ],
                    ),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: PlayerTheme.cyanAccent.withOpacity(0.5),
                        blurRadius: 12,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 14),
                const Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'START STREAMING',
                      style: TextStyle(
                        color: PlayerTheme.textMain,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Click to play HLS video',
                      style: TextStyle(
                        color: PlayerTheme.cyanAccent,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFuturisticLoadingIndicator() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.6),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: PlayerTheme.cyanAccent.withOpacity(0.3),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: PlayerTheme.cyanAccent.withOpacity(0.2),
                blurRadius: 20,
              ),
            ],
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    PlayerTheme.cyanAccent,
                  ),
                ),
              ),
              SizedBox(width: 14),
              Text(
                'BUFFERING STREAM...',
                style: TextStyle(
                  color: PlayerTheme.cyanAccent,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorOverlay() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          width: 440,
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: PlayerTheme.bgGlassDark,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: PlayerTheme.rubyAccent.withOpacity(0.5),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: PlayerTheme.rubyAccent.withOpacity(0.25),
                blurRadius: 30,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: PlayerTheme.rubyAccent.withOpacity(0.15),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: PlayerTheme.rubyAccent,
                    width: 1.5,
                  ),
                ),
                child: const Icon(
                  Icons.wifi_off_rounded,
                  color: PlayerTheme.rubyAccent,
                  size: 32,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Playback Stream Error',
                style: TextStyle(
                  color: PlayerTheme.textMain,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _errorMessage ?? 'Unable to stream the requested HLS media.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: PlayerTheme.textMuted,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(context).maybePop();
                    },
                    icon: const Icon(Icons.arrow_back_rounded, size: 16),
                    label: const Text('Back'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: PlayerTheme.textMuted,
                      side: BorderSide(
                        color: Colors.white.withOpacity(0.2),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: _loadStream,
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Retry Stream'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: PlayerTheme.cyanAccent,
                      foregroundColor: Colors.black,
                      elevation: 8,
                      shadowColor: PlayerTheme.cyanAccent.withOpacity(0.6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
