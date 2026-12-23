import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:flutter/foundation.dart';

JSObject get _document =>
    globalContext.getProperty('document'.toJS) as JSObject;

JSObject? _currentFullscreenElement() {
  final doc = _document;
  final std = doc.getProperty('fullscreenElement'.toJS);
  if (std != null && !std.isUndefinedOrNull) return std as JSObject;
  if (doc.has('webkitFullscreenElement')) {
    final wk = doc.getProperty('webkitFullscreenElement'.toJS);
    if (wk != null && !wk.isUndefinedOrNull) return wk as JSObject;
  }
  return null;
}

bool isWebFullscreen() {
  try {
    return _currentFullscreenElement() != null;
  } catch (_) {
    return false;
  }
}

Future<void> enterWebFullscreen() async {
  try {
    final docEl = _document.getProperty('documentElement'.toJS);
    if (docEl == null || !docEl.typeofEquals('object')) return;
    final el = docEl as JSObject;
    if (el.has('requestFullscreen') &&
        el.getProperty('requestFullscreen'.toJS)!.typeofEquals('function')) {
      final result = el.callMethod('requestFullscreen'.toJS);
      if (result != null && result.typeofEquals('object')) {
        await (result as JSPromise).toDart.catchError((_) => null);
      }
    } else if (el.has('webkitRequestFullscreen') &&
        el
            .getProperty('webkitRequestFullscreen'.toJS)!
            .typeofEquals('function')) {
      el.callMethod('webkitRequestFullscreen'.toJS);
    }
  } catch (_) {}
}

Future<void> exitWebFullscreen() async {
  try {
    final doc = _document;
    if (doc.has('exitFullscreen') &&
        doc.getProperty('exitFullscreen'.toJS)!.typeofEquals('function')) {
      final result = doc.callMethod('exitFullscreen'.toJS);
      if (result != null && result.typeofEquals('object')) {
        await (result as JSPromise).toDart.catchError((_) => null);
      }
    } else if (doc.has('webkitExitFullscreen') &&
        doc.getProperty('webkitExitFullscreen'.toJS)!.typeofEquals('function')) {
      doc.callMethod('webkitExitFullscreen'.toJS);
    }
  } catch (_) {}
}

Future<bool> toggleWebFullscreen() async {
  if (isWebFullscreen()) {
    await exitWebFullscreen();
  } else {
    await enterWebFullscreen();
  }
  return isWebFullscreen();
}

VoidCallback listenWebFullscreenChange(ValueChanged<bool> onChanged) {
  final doc = _document;
  final handler = ((JSAny? _) {
    onChanged(isWebFullscreen());
  }).toJS;
  try {
    doc.callMethod('addEventListener'.toJS, 'fullscreenchange'.toJS, handler);
    doc.callMethod(
      'addEventListener'.toJS,
      'webkitfullscreenchange'.toJS,
      handler,
    );
  } catch (_) {}

  return () {
    try {
      doc.callMethod(
        'removeEventListener'.toJS,
        'fullscreenchange'.toJS,
        handler,
      );
      doc.callMethod(
        'removeEventListener'.toJS,
        'webkitfullscreenchange'.toJS,
        handler,
      );
    } catch (_) {}
  };
}
