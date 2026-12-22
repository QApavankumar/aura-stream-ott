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

  const WebHlsCallbacks({
    this.onPlayingChanged,
    this.onBufferingChanged,
    this.onPositionChanged,
    this.onDurationChanged,
    this.onBufferedChanged,
    this.onCompleted,
    this.onError,
    this.onLevelsLoaded,
  });
}
