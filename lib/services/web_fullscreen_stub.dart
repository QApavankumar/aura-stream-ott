import 'package:flutter/foundation.dart';

bool isWebFullscreen() => false;

Future<void> enterWebFullscreen() async {}

Future<void> exitWebFullscreen() async {}

Future<bool> toggleWebFullscreen() async => false;

VoidCallback listenWebFullscreenChange(ValueChanged<bool> onChanged) {
  return () {};
}
