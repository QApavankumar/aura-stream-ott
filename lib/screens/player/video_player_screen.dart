import 'dart:async';
import 'dart:ui';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';

import 'package:aura_stream/models/track_models.dart';
import 'package:aura_stream/theme/player_theme.dart';
import 'package:aura_stream/widgets/player/player_controls.dart';
import 'package:aura_stream/widgets/player/player_settings_menu.dart';
import 'package:aura_stream/widgets/player/skip_indicator.dart';
import '../../providers/auth_provider.dart';
import '../../providers/profile_provider.dart';
import '../../services/supabase_media_service.dart';
import '../../services/web_fullscreen.dart';
import '../../services/web_hls_player.dart';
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
  // Playback Engines: dedicated Web HLS engine (hls.js 1.5.20) for Web `.m3u8`,
  // and MediaKit Player for native platforms and non-HLS web media (MP4/WebM).
  Player? _player;
  VideoController? _controller;
  WebHlsPlayerController? _webHls;
  bool _usingWebHls = false;

  // Stream Subscriptions
  final List<StreamSubscription> _subscriptions = [];

  static const _autoQuality = QualityOption(
    id: 'auto',
    label: 'Auto',
    resolution: 'Adaptive bitrate',
    badge: 'Auto',
  );
  static const _defaultAudio = AudioTrackOption(
    id: 'default',
    label: 'Default',
    languageCode: '',
    formatInfo: '',
  );
  static const _offSubtitle = SubtitleTrackOption(
    id: 'off',
    label: 'Off',
    languageCode: '',
  );

  // Playback State
  bool _isPlaying = false;
  bool _isBuffering = true;
  bool _isAutoplayRestricted = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _buffered = Duration.zero;
  double _volume = 1.0;
  bool _isMuted = false;
  double _playbackSpeed = 1.0;
  bool _isFullscreen = !kIsWeb;
  VoidCallback? _cancelFullscreenListener;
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
  DateTime? _lastHoverShownAt;
  bool _isSeeking = false;
  bool _isDrawerOpen = false;

  // Double-tap Skip Indicator State
  bool _showSkipIndicator = false;
  bool _skipIsForward = true;
  int _skipCounter = 0;

  // Real Stream Track Lists & Selections (never fake languages or fake 4K)
  List<AudioTrackOption> _availableAudioTracks = const [_defaultAudio];
  List<SubtitleTrackOption> _availableSubtitleTracks = const [_offSubtitle];
  List<QualityOption> _availableQualities = const [_autoQuality];
  AudioTrackOption _selectedAudio = _defaultAudio;
  SubtitleTrackOption _selectedSubtitle = _offSubtitle;
  QualityOption _selectedQuality = _autoQuality;

  // Brief OSD Toast Notification State (volume, quality, audio, captions)
  bool _showSubtitleToast = false;
  String? _subtitleToastMessage;
  IconData _osdToastIcon = Icons.info_outline_rounded;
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

    // 1. Lock screen to landscape & immersive mode on native; sync browser fullscreen on Web
    if (kIsWeb) {
      _isFullscreen = isWebFullscreen();
      _cancelFullscreenListener = listenWebFullscreenChange((fs) {
        if (mounted) {
          setState(() => _isFullscreen = fs);
        }
      });
    } else {
      _lockLandscapeAndImmersive();
    }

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
        _maybeResumeFromHistory(_duration);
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
    _loadStream();
  }

  void _ensureNativePlayer() {
    if (_player != null) return;
    final player = Player();
    _player = player;
    _controller = VideoController(player);

    _subscriptions.add(
      player.stream.playing.listen((playing) {
        if (!mounted || _usingWebHls) return;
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
      player.stream.buffering.listen((buffering) {
        if (!mounted || _usingWebHls) return;
        setState(() {
          _isBuffering = buffering;
        });
      }),
    );

    _subscriptions.add(
      player.stream.position.listen((pos) {
        if (!mounted || _isSeeking || _usingWebHls) return;
        setState(() {
          _position = pos;
        });
      }),
    );

    _subscriptions.add(
      player.stream.duration.listen((dur) {
        if (!mounted || _usingWebHls) return;
        setState(() {
          _duration = dur;
        });
        _maybeResumeFromHistory(dur);
      }),
    );

    _subscriptions.add(
      player.stream.tracks.listen((tracks) {
        if (!mounted || _usingWebHls) return;
        _nativeAudioTracks = tracks.audio
            .where((t) => t.id != 'auto' && t.id != 'no')
            .toList();
        _nativeSubtitleTracks = tracks.subtitle
            .where((t) => t.id != 'auto' && t.id != 'no')
            .toList();
        _nativeVideoTracks = tracks.video
            .where((t) => t.id != 'auto' && t.id != 'no')
            .toList();
        _syncNativeTrackOptions();
      }),
    );

    _subscriptions.add(
      player.stream.completed.listen((completed) {
        if (!mounted || !completed || _usingWebHls) return;
        _handleCompleted();
      }),
    );

    _subscriptions.add(
      player.stream.buffer.listen((buf) {
        if (!mounted || _usingWebHls) return;
        setState(() {
          _buffered = buf;
        });
      }),
    );

    _subscriptions.add(
      player.stream.error.listen((err) {
        if (!mounted || _usingWebHls) return;
        _handleStreamError(err);
      }),
    );
  }

  void _ensureWebHlsPlayer() {
    if (_webHls != null) return;
    _webHls = WebHlsPlayerController(
      callbacks: WebHlsCallbacks(
        onPlayingChanged: (playing) {
          if (!mounted || !_usingWebHls) return;
          setState(() => _isPlaying = playing);
          if (playing) {
            _startAutoHideTimer();
          } else {
            _cancelAutoHideTimer();
          }
        },
        onBufferingChanged: (buffering) {
          if (!mounted || !_usingWebHls) return;
          setState(() => _isBuffering = buffering);
        },
        onPositionChanged: (pos) {
          if (!mounted || _isSeeking || !_usingWebHls) return;
          setState(() => _position = pos);
        },
        onDurationChanged: (dur) {
          if (!mounted || !_usingWebHls) return;
          setState(() => _duration = dur);
          _maybeResumeFromHistory(dur);
        },
        onBufferedChanged: (buf) {
          if (!mounted || !_usingWebHls) return;
          setState(() => _buffered = buf);
        },
        onCompleted: () {
          if (!mounted || !_usingWebHls) return;
          _handleCompleted();
        },
        onError: (err) {
          if (!mounted || !_usingWebHls) return;
          _handleStreamError(err);
        },
        onLevelsLoaded: (levels) {
          if (!mounted || !_usingWebHls) return;
          _syncWebQualityLevels(levels);
        },
        onAudioTracksLoaded: (tracks) {
          if (!mounted || !_usingWebHls) return;
          _syncWebAudioTracks(tracks);
        },
        onAudioTrackChanged: (idx) {
          if (!mounted || !_usingWebHls) return;
          final targetId = 'hls_a_$idx';
          final matched = _availableAudioTracks.where((t) => t.id == targetId);
          if (matched.isNotEmpty) {
            setState(() => _selectedAudio = matched.first);
          }
        },
        onSubtitleTracksLoaded: (tracks) {
          if (!mounted || !_usingWebHls) return;
          _syncWebSubtitleTracks(tracks);
        },
        onSubtitleTrackChanged: (idx) {
          if (!mounted || !_usingWebHls) return;
          if (idx < 0) {
            setState(() => _selectedSubtitle = _offSubtitle);
            return;
          }
          final targetId = 'hls_s_$idx';
          final matched =
              _availableSubtitleTracks.where((t) => t.id == targetId);
          if (matched.isNotEmpty) {
            setState(() => _selectedSubtitle = matched.first);
          }
        },
        onFullscreenChanged: (fs) {
          if (mounted) {
            setState(() => _isFullscreen = fs);
          }
        },
      ),
    );
  }

  void _syncWebQualityLevels(List<WebHlsQualityLevel> levels) {
    final byTier = <int, WebHlsQualityLevel>{};
    for (final lvl in levels) {
      final tier = lvl.tierHeight;
      if (tier <= 0) continue;
      final existing = byTier[tier];
      if (existing == null || lvl.bitrate > existing.bitrate) {
        byTier[tier] = lvl;
      }
    }
    final sortedTiers = byTier.keys.toList()..sort((a, b) => b.compareTo(a));
    final list = <QualityOption>[
      _autoQuality,
      for (final tier in sortedTiers)
        QualityOption(
          id: 'lvl_${byTier[tier]!.index}',
          label: byTier[tier]!.tierLabel,
          resolution: '${byTier[tier]!.width} × ${byTier[tier]!.height}',
          badge: byTier[tier]!.tierLabel,
        ),
    ];
    setState(() {
      _availableQualities = list;
      if (!list.any((q) => q.id == _selectedQuality.id)) {
        _selectedQuality = _autoQuality;
      }
    });
  }

  void _syncWebAudioTracks(List<WebHlsAudioTrack> tracks) {
    final list = tracks.isEmpty
        ? const [_defaultAudio]
        : [
            for (final t in tracks)
              AudioTrackOption(
                id: 'hls_a_${t.index}',
                label: t.name,
                languageCode: t.language,
                formatInfo: '',
              ),
          ];
    setState(() {
      _availableAudioTracks = list;
      if (!list.any((a) => a.id == _selectedAudio.id)) {
        _selectedAudio = list.first;
      }
    });
  }

  void _syncWebSubtitleTracks(List<WebHlsSubtitleTrack> tracks) {
    final list = <SubtitleTrackOption>[
      _offSubtitle,
      for (final t in tracks)
        SubtitleTrackOption(
          id: 'hls_s_${t.index}',
          label: t.name,
          languageCode: t.language,
        ),
    ];
    setState(() {
      _availableSubtitleTracks = list;
      if (!list.any((s) => s.id == _selectedSubtitle.id)) {
        _selectedSubtitle = _offSubtitle;
      }
    });
  }

  void _syncNativeTrackOptions() {
    final audioList = _nativeAudioTracks.isEmpty
        ? const [_defaultAudio]
        : [
            for (var i = 0; i < _nativeAudioTracks.length; i++)
              AudioTrackOption(
                id: 'nat_a_${_nativeAudioTracks[i].id}',
                label: (_nativeAudioTracks[i].title ?? '').trim().isNotEmpty
                    ? _nativeAudioTracks[i].title!.trim()
                    : (_nativeAudioTracks[i].language ?? '').trim().isNotEmpty
                        ? _nativeAudioTracks[i].language!.trim().toUpperCase()
                        : (_nativeAudioTracks.length > 1
                            ? 'Track ${i + 1}'
                            : 'Default'),
                languageCode: _nativeAudioTracks[i].language ?? '',
                formatInfo: '',
              ),
          ];

    final subList = <SubtitleTrackOption>[
      _offSubtitle,
      for (var i = 0; i < _nativeSubtitleTracks.length; i++)
        SubtitleTrackOption(
          id: 'nat_s_${_nativeSubtitleTracks[i].id}',
          label: (_nativeSubtitleTracks[i].title ?? '').trim().isNotEmpty
              ? _nativeSubtitleTracks[i].title!.trim()
              : (_nativeSubtitleTracks[i].language ?? '').trim().isNotEmpty
                  ? _nativeSubtitleTracks[i].language!.trim().toUpperCase()
                  : 'Caption ${i + 1}',
          languageCode: _nativeSubtitleTracks[i].language ?? '',
        ),
    ];

    final byTier = <int, VideoTrack>{};
    for (final t in _nativeVideoTracks) {
      final tier = canonicalVideoTierHeight(t.w ?? 0, t.h ?? 0);
      if (tier <= 0) continue;
      byTier.putIfAbsent(tier, () => t);
    }
    final sortedTiers = byTier.keys.toList()..sort((a, b) => b.compareTo(a));
    final qList = <QualityOption>[
      _autoQuality,
      for (final tier in sortedTiers)
        QualityOption(
          id: 'nat_v_${byTier[tier]!.id}',
          label: canonicalVideoTierLabel(
              byTier[tier]!.w ?? 0, byTier[tier]!.h ?? 0),
          resolution: '${byTier[tier]!.w ?? 0} × ${byTier[tier]!.h ?? 0}',
          badge: canonicalVideoTierLabel(
              byTier[tier]!.w ?? 0, byTier[tier]!.h ?? 0),
        ),
    ];

    setState(() {
      _availableAudioTracks = audioList;
      if (!audioList.any((a) => a.id == _selectedAudio.id)) {
        _selectedAudio = audioList.first;
      }
      _availableSubtitleTracks = subList;
      if (!subList.any((s) => s.id == _selectedSubtitle.id)) {
        _selectedSubtitle = _offSubtitle;
      }
      _availableQualities = qList;
      if (!qList.any((q) => q.id == _selectedQuality.id)) {
        _selectedQuality = _autoQuality;
      }
    });
  }

  void _maybeResumeFromHistory(Duration dur) {
    if (!_didResumeFromHistory &&
        _savedResumeFraction != null &&
        dur.inSeconds > 10 &&
        mounted) {
      _didResumeFromHistory = true;
      final targetMs = (dur.inMilliseconds * _savedResumeFraction!).round();
      _engineSeek(Duration(milliseconds: targetMs));
    }
  }

  void _handleCompleted() {
    _syncWatchProgress();
    if (widget.playlist.isNotEmpty &&
        _currentPlaylistIndex + 1 < widget.playlist.length) {
      _playPlaylistIndex(_currentPlaylistIndex + 1);
    }
  }

  void _handleStreamError(String err) {
    final errLower = err.toLowerCase();
    final isAutoplay = errLower.contains("didn't interact") ||
        errLower.contains("notallowederror") ||
        errLower.contains("autoplay") ||
        errLower.contains("play() failed") ||
        errLower.contains("user didn't interact") ||
        errLower.contains("play failed");

    setState(() {
      _isAutoplayRestricted = isAutoplay;
      _errorMessage =
          isAutoplay ? null : (err.isNotEmpty ? err : 'Stream playback error');
      _isBuffering = false;
      if (isAutoplay) {
        _showControls = true;
      }
    });
  }

  void _enginePlay() {
    if (_usingWebHls) {
      _webHls?.play();
    } else {
      _player?.play();
    }
  }

  void _enginePlayOrPause() {
    if (_usingWebHls) {
      _webHls?.playOrPause();
    } else {
      _player?.playOrPause();
    }
  }

  void _engineSeek(Duration target) {
    if (_usingWebHls) {
      _webHls?.seek(target);
    } else {
      _player?.seek(target);
    }
  }

  void _engineSetVolume(double vol0To100) {
    if (_usingWebHls) {
      _webHls?.setVolume(vol0To100);
    } else {
      _player?.setVolume(vol0To100);
    }
  }

  void _engineSetRate(double rate) {
    if (_usingWebHls) {
      _webHls?.setRate(rate);
    } else {
      _player?.setRate(rate);
    }
  }

  bool _isHlsUrl(String url) => url.toLowerCase().contains('.m3u8');

  void _loadStream() {
    final url = _activeVideoUrl.trim();
    final useWebHls = kIsWeb && _isHlsUrl(url);

    setState(() {
      _usingWebHls = useWebHls;
      _errorMessage = null;
      _isAutoplayRestricted = false;
      _isBuffering = true;
      _availableAudioTracks = const [_defaultAudio];
      _availableSubtitleTracks = const [_offSubtitle];
      _availableQualities = const [_autoQuality];
      _selectedAudio = _defaultAudio;
      _selectedSubtitle = _offSubtitle;
      _selectedQuality = _autoQuality;
    });

    if (useWebHls) {
      _player?.pause();
      _ensureWebHlsPlayer();
      _webHls!.setObjectFit(_screenMode.boxFit);
      _webHls!.setVolume((_isMuted ? 0.0 : _volume) * 100.0);
      _webHls!.setRate(_playbackSpeed);
      _webHls!.open(
        url,
        play: true,
        maxAllowedHeight: _maxAllowedQualityHeight(context),
      );
      return;
    }

    _webHls?.pause();
    _ensureNativePlayer();
    try {
      _player!.open(Media(url), play: true);
    } catch (e) {
      setState(() {
        _errorMessage = 'Failed to load stream: $e';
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
    _engineSetRate(next);
    _startAutoHideTimer();
  }

  Future<void> _handleToggleFullscreen() async {
    if (kIsWeb) {
      final rawVideo = _usingWebHls ? _webHls?.rawVideoElement : null;
      final nowFullscreen = await toggleWebFullscreen(videoElement: rawVideo);
      if (mounted) {
        setState(() => _isFullscreen = nowFullscreen);
      }
      if (!nowFullscreen && !isWebFullscreen(videoElement: rawVideo)) {
        // On iPhone Safari, webkitEnterFullscreen requires metadata loaded.
        if (_duration == Duration.zero) {
          _showOsdToast(
            'Tap Play first, then tap Fullscreen',
            icon: Icons.fullscreen_rounded,
          );
        }
      }
    } else {
      setState(() => _isFullscreen = !_isFullscreen);
      if (_isFullscreen) {
        _lockLandscapeAndImmersive();
      } else {
        _restoreOrientationsAndUI();
      }
    }
    _startAutoHideTimer();
  }

  // Auto-Hide Controls: fast after desktop mouse hover (1.6s), comfortable after tap (3.5s)
  void _startAutoHideTimer({
    Duration delay = const Duration(milliseconds: 3500),
  }) {
    _cancelAutoHideTimer();
    if (!_isPlaying || _isSeeking || _isDrawerOpen) return;

    _autoHideTimer = Timer(delay, () {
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
    // Ignore touch/stylus events so mobile taps don't trigger hover before onTap.
    if (event.kind != PointerDeviceKind.mouse) return;
    if (_errorMessage != null || _isDrawerOpen) return;
    if (_lastHoverPosition != null &&
        (event.position - _lastHoverPosition!).distanceSquared < 1.0) {
      return;
    }
    _lastHoverPosition = event.position;
    if (!_showControls) {
      _lastHoverShownAt = DateTime.now();
      setState(() {
        _showControls = true;
      });
      _controlsFadeController.forward();
    }
    _startAutoHideTimer(delay: const Duration(milliseconds: 1600));
  }

  void _toggleControls() {
    if (_isDrawerOpen) {
      setState(() {
        _isDrawerOpen = false;
      });
      return;
    }

    // Some mobile browsers synthesize a mouse-enter right before tap;
    // keep controls open instead of immediately toggling them back off.
    if (_showControls &&
        _lastHoverShownAt != null &&
        DateTime.now().difference(_lastHoverShownAt!) <
            const Duration(milliseconds: 450)) {
      _lastHoverShownAt = null;
      _startAutoHideTimer(delay: const Duration(milliseconds: 3500));
      return;
    }

    setState(() {
      _showControls = !_showControls;
    });

    if (_showControls) {
      _controlsFadeController.forward();
      _startAutoHideTimer(delay: const Duration(milliseconds: 3500));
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
      _enginePlay();
      _startAutoHideTimer();
      return;
    }
    _enginePlayOrPause();
    _startAutoHideTimer();
  }

  void _handleSeek(Duration newPosition) {
    final clampedMs =
        newPosition.inMilliseconds.clamp(0, _duration.inMilliseconds);
    final target = Duration(milliseconds: clampedMs);
    setState(() {
      _position = target;
    });
    _engineSeek(target);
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

  void _showOsdToast(String message, {required IconData icon}) {
    setState(() {
      _subtitleToastMessage = message;
      _osdToastIcon = icon;
      _showSubtitleToast = true;
    });
    _subtitleToastTimer?.cancel();
    _subtitleToastTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) {
        setState(() => _showSubtitleToast = false);
      }
    });
  }

  void _adjustVolume(double delta) {
    final base = _isMuted ? 0.0 : _volume;
    final next = (base + delta).clamp(0.0, 1.0);
    setState(() {
      _volume = next == 0.0 ? _volume : next;
      if (next == 0.0) {
        _isMuted = true;
      } else {
        _volume = next;
        _isMuted = false;
      }
    });
    _engineSetVolume(next * 100.0);
    final pct = (next * 100).round();
    _showOsdToast(
      pct == 0 ? 'Muted' : 'Volume: $pct%',
      icon: pct == 0
          ? Icons.volume_off_rounded
          : pct < 50
              ? Icons.volume_down_rounded
              : Icons.volume_up_rounded,
    );
    _startAutoHideTimer();
  }

  void _handleVolumeChanged(double val) {
    setState(() {
      _volume = val;
      _isMuted = val == 0.0;
    });
    _engineSetVolume(val * 100.0);
    _startAutoHideTimer();
  }

  void _handleToggleMute() {
    setState(() {
      _isMuted = !_isMuted;
    });
    final targetVol = _isMuted ? 0.0 : (_volume > 0 ? _volume : 0.5);
    if (!_isMuted && _volume == 0.0) {
      _volume = 0.5;
    }
    _engineSetVolume(targetVol * 100.0);
    _showOsdToast(
      _isMuted ? 'Muted' : 'Volume: ${(targetVol * 100).round()}%',
      icon: _isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
    );
    _startAutoHideTimer();
  }

  void _handleToggleScreenMode() {
    const modes = ScreenMode.values;
    final nextIndex = (modes.indexOf(_screenMode) + 1) % modes.length;
    setState(() {
      _screenMode = modes[nextIndex];
      _isHalfScreen = _screenMode == ScreenMode.halfScreen;
    });
    _webHls?.setObjectFit(_screenMode.boxFit);
    _startAutoHideTimer();
  }

  void _handleToggleSubtitles() {
    if (_availableSubtitleTracks.length <= 1) {
      _showOsdToast(
        'No captions available',
        icon: Icons.closed_caption_disabled_rounded,
      );
      return;
    }
    final currentIndex =
        _availableSubtitleTracks.indexWhere((s) => s.id == _selectedSubtitle.id);
    final nextIndex = (currentIndex + 1) % _availableSubtitleTracks.length;
    _applySubtitleSelection(_availableSubtitleTracks[nextIndex]);
    _startAutoHideTimer();
  }

  void _applyAudioSelection(AudioTrackOption audio) {
    if (_usingWebHls && _webHls != null) {
      if (audio.id.startsWith('hls_a_')) {
        final idx = int.tryParse(audio.id.substring(6));
        if (idx != null) {
          _webHls!.selectAudioTrack(idx);
        }
      }
    } else if (!kIsWeb && _player != null && audio.id.startsWith('nat_a_')) {
      final rawId = audio.id.substring(6);
      final matched = _nativeAudioTracks.where((t) => t.id == rawId);
      if (matched.isNotEmpty) {
        _player!.setAudioTrack(matched.first);
      }
    }
    setState(() => _selectedAudio = audio);
    _showOsdToast('Audio: ${audio.label}', icon: Icons.graphic_eq_rounded);
  }

  void _applySubtitleSelection(SubtitleTrackOption sub) {
    if (_usingWebHls && _webHls != null) {
      if (sub.id == 'off') {
        _webHls!.selectSubtitleTrack(-1);
      } else if (sub.id.startsWith('hls_s_')) {
        final idx = int.tryParse(sub.id.substring(6));
        if (idx != null) {
          _webHls!.selectSubtitleTrack(idx);
        }
      }
    } else if (!_usingWebHls && _player != null) {
      if (sub.id == 'off') {
        _player!.setSubtitleTrack(SubtitleTrack.no());
      } else if (sub.id.startsWith('nat_s_')) {
        final rawId = sub.id.substring(6);
        final matched = _nativeSubtitleTracks.where((t) => t.id == rawId);
        if (matched.isNotEmpty) {
          _player!.setSubtitleTrack(matched.first);
        }
      }
    }

    setState(() => _selectedSubtitle = sub);
    _showOsdToast(
      sub.id == 'off' ? 'Captions: Off' : 'Captions: ${sub.label}',
      icon: sub.id == 'off'
          ? Icons.closed_caption_disabled_rounded
          : Icons.closed_caption_rounded,
    );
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
    if (_usingWebHls && _webHls != null) {
      _webHls!.setMaxAllowedHeight(_maxAllowedQualityHeight(context));
      if (quality.id == 'auto') {
        _webHls!.selectQualityLevel(null);
      } else if (quality.id.startsWith('lvl_')) {
        final lvlIdx = int.tryParse(quality.id.substring(4));
        _webHls!.selectQualityLevel(lvlIdx);
      }
    } else if (!kIsWeb && _player != null) {
      if (quality.id == 'auto') {
        _player!.setVideoTrack(VideoTrack.auto());
      } else if (quality.id.startsWith('nat_v_')) {
        final rawId = quality.id.substring(6);
        final matched = _nativeVideoTracks.where((t) => t.id == rawId);
        if (matched.isNotEmpty) {
          _player!.setVideoTrack(matched.first);
        }
      }
    }

    setState(() => _selectedQuality = quality);
    _showOsdToast('Quality: ${quality.label}', icon: Icons.tune_rounded);
  }

  void _handleSkipIntro() {
    _handleSeek(const Duration(seconds: 85));
  }

  @override
  void dispose() {
    _progressSyncTimer?.cancel();
    _syncWatchProgress();
    _cancelAutoHideTimer();
    _subtitleToastTimer?.cancel();
    _controlsFadeController.dispose();
    for (final s in _subscriptions) {
      s.cancel();
    }
    _cancelFullscreenListener?.call();
    _webHls?.dispose();
    _player?.dispose();
    if (kIsWeb && isWebFullscreen()) {
      exitWebFullscreen();
    } else if (!kIsWeb) {
      _restoreOrientationsAndUI();
    }
    super.dispose();
  }

  Widget _buildVideoSurface() {
    if (_usingWebHls && _webHls != null) {
      return _webHls!.buildView();
    }
    final ctrl = _controller;
    if (ctrl == null) {
      return const ColoredBox(color: Colors.black);
    }
    return Video(
      controller: ctrl,
      controls: NoVideoControls,
      fit: _screenMode.boxFit,
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): _handlePlayPause,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): _handleRewind10,
        const SingleActivator(LogicalKeyboardKey.arrowRight): _handleForward10,
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _adjustVolume(0.05),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _adjustVolume(-0.05),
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
                    width: double.infinity,
                    height: MediaQuery.of(context).size.height * 0.5,
                    child: _buildVideoSurface(),
                  ),
                )
              : Positioned.fill(
                  child: _buildVideoSurface(),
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

          // 3b. OSD Toast Notification (Volume, Mute, Quality, Audio, Captions)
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
                    _isDrawerOpen = !_isDrawerOpen;
                    _showControls = true;
                  });
                  if (_isDrawerOpen) {
                    _cancelAutoHideTimer();
                    _controlsFadeController.forward();
                  } else {
                    _startAutoHideTimer();
                  }
                },
                isSettingsOpen: _isDrawerOpen,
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

          // 7. YouTube-style Settings Menu (Quality / Audio / Captions)
          if (_isDrawerOpen)
            PlayerSettingsMenu(
              qualities: _availableQualities,
              selectedQuality: _selectedQuality,
              maxAllowedHeight: _maxAllowedQualityHeight(context),
              onQualitySelected: _applyVideoQuality,
              onLockedQualityTapped: (quality) {
                setState(() => _isDrawerOpen = false);
                VipUpgradeDialog.show(
                  context,
                  titleContext: '${quality.label} Streaming',
                  reasonLabel: quality.label.contains('4K')
                      ? 'Requires Premium 4K'
                      : 'Requires Super or Premium 4K',
                );
              },
              audioTracks: _availableAudioTracks,
              selectedAudio: _selectedAudio,
              onAudioSelected: _applyAudioSelection,
              subtitleTracks: _availableSubtitleTracks,
              selectedSubtitle: _selectedSubtitle,
              onSubtitleSelected: _applySubtitleSelection,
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
                    _osdToastIcon,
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
