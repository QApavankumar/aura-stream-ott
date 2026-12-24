import 'package:flutter/foundation.dart';

bool isWebFullscreen({Object? videoElement}) => false;

Future<void> enterWebFullscreen({Object? videoElement}) async {}

Future<void> exitWebFullscreen({Object? videoElement}) async {}

Future<bool> toggleWebFullscreen({Object? videoElement}) async => false;

VoidCallback listenWebFullscreenChange(ValueChanged<bool> onChanged) {
  return () {};
}
