import 'package:flutter/widgets.dart';

export 'web_hls_player_stub.dart'
    if (dart.library.js_interop) 'web_hls_player_web.dart';

/// Represents a video quality level reported by an HLS manifest.
class WebHlsQualityLevel {
  final int index;
  final int width;
  final int height;
  final int bitrate;

  const WebHlsQualityLevel({
    required this.index,
    required this.width,
    required this.height,
    required this.bitrate,
  });

  /// Canonical tier height (handles ultrawide movies like `1920x1016` -> `1080`).
  int get tierHeight => canonicalVideoTierHeight(width, height);

  String get tierLabel => canonicalVideoTierLabel(width, height);
}

/// Represents a real audio track reported by an HLS manifest.
class WebHlsAudioTrack {
  final int index;
  final String name;
  final String language;
  final bool isDefault;

  const WebHlsAudioTrack({
    required this.index,
    required this.name,
    required this.language,
    this.isDefault = false,
  });
}

/// Represents a real subtitle / caption track reported by an HLS manifest.
class WebHlsSubtitleTrack {
  final int index;
  final String name;
  final String language;
  final bool isDefault;

  const WebHlsSubtitleTrack({
    required this.index,
    required this.name,
    required this.language,
    this.isDefault = false,
  });
}

/// Maps actual pixel dimensions (including ultrawide aspect ratios like
/// `1920x1016` or `1280x678`) to standard streaming quality tiers.
int canonicalVideoTierHeight(int width, int height) {
  if (width >= 3200 || height >= 1800) return 2160;
  if (width >= 2200 || height >= 1200) return 1440;
  if (width >= 1600 || height >= 900) return 1080;
  if (width >= 1100 || height >= 600) return 720;
  if (width >= 700 || height >= 400) return 480;
  if (width >= 500 || height >= 320) return 360;
  if (height > 0) return height;
  return 0;
}

String canonicalVideoTierLabel(int width, int height) {
  final tier = canonicalVideoTierHeight(width, height);
  if (tier >= 2160) return '4K';
  if (tier >= 1440) return '1440p';
  if (tier >= 1080) return '1080p';
  if (tier >= 720) return '720p';
  if (tier >= 480) return '480p';
  if (tier >= 360) return '360p';
  if (tier > 0) return '${tier}p';
  return 'Auto';
}

/// Callback bundle emitted by [WebHlsPlayerController] to keep
/// [VideoPlayerScreen] synchronized without depending on `media_kit`'s web
/// `hls.js 1.4.10` wrapper.
class WebHlsCallbacks {
  final ValueChanged<bool>? onPlayingChanged;
  final ValueChanged<bool>? onBufferingChanged;
  final ValueChanged<Duration>? onPositionChanged;
  final ValueChanged<Duration>? onDurationChanged;
  final ValueChanged<Duration>? onBufferedChanged;
  final VoidCallback? onCompleted;
  final ValueChanged<String>? onError;
  final ValueChanged<List<WebHlsQualityLevel>>? onLevelsLoaded;
  final ValueChanged<List<WebHlsAudioTrack>>? onAudioTracksLoaded;
  final ValueChanged<int>? onAudioTrackChanged;
  final ValueChanged<List<WebHlsSubtitleTrack>>? onSubtitleTracksLoaded;
  final ValueChanged<int>? onSubtitleTrackChanged;
  final ValueChanged<bool>? onFullscreenChanged;

  const WebHlsCallbacks({
    this.onPlayingChanged,
    this.onBufferingChanged,
    this.onPositionChanged,
    this.onDurationChanged,
    this.onBufferedChanged,
    this.onCompleted,
    this.onError,
    this.onLevelsLoaded,
    this.onAudioTracksLoaded,
    this.onAudioTrackChanged,
    this.onSubtitleTracksLoaded,
    this.onSubtitleTrackChanged,
    this.onFullscreenChanged,
  });
}
