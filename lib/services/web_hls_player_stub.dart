import 'package:flutter/widgets.dart';
import 'web_hls_player.dart';

/// Non-web stub — VideoPlayerScreen uses `media_kit` directly on native platforms.
class WebHlsPlayerController {
  WebHlsPlayerController({
    WebHlsCallbacks callbacks = const WebHlsCallbacks(),
  });

  bool get isSupported => false;
  bool get isPaused => true;
  Object? get rawVideoElement => null;

  Future<void> open(
    String url, {
    bool play = true,
    int maxAllowedHeight = 2160,
  }) async {}

  void play() {}
  void pause() {}
  void playOrPause() {}
  void seek(Duration position) {}
  void setVolume(double volume0To100) {}
  void setRate(double rate) {}
  void setObjectFit(BoxFit fit) {}
  void setMaxAllowedHeight(int maxHeight) {}
  void selectQualityHeight(int? targetHeight) {}
  void selectQualityLevel(int? levelIndex) {}
  void selectAudioTrack(int trackIndex) {}
  void selectSubtitleTrack(int trackIndex) {}
  void dispose() {}

  Widget buildView({Key? key}) => const SizedBox.shrink();
}
