import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:flutter/foundation.dart';

JSObject get _document =>
    globalContext.getProperty('document'.toJS) as JSObject;

bool _hasFunction(JSObject obj, String prop) {
  if (!obj.has(prop)) return false;
  final val = obj.getProperty(prop.toJS);
  return val != null && val.typeofEquals('function');
}

bool _isIPhoneLike() {
  try {
    final nav = globalContext.getProperty('navigator'.toJS) as JSObject;
    final ua = (nav.getProperty('userAgent'.toJS)?.dartify()?.toString() ?? '')
        .toLowerCase();
    return ua.contains('iphone') || ua.contains('ipod');
  } catch (_) {
    return false;
  }
}

bool _canUseDocumentFullscreen() {
  if (_isIPhoneLike()) return false;
  try {
    final doc = _document;
    final docEl = doc.getProperty('documentElement'.toJS);
    if (docEl == null || !docEl.typeofEquals('object')) return false;
    final el = docEl as JSObject;
    final enabled = doc.getProperty('fullscreenEnabled'.toJS)?.dartify() == true ||
        doc.getProperty('webkitFullscreenEnabled'.toJS)?.dartify() == true;
    return enabled &&
        (_hasFunction(el, 'requestFullscreen') ||
            _hasFunction(el, 'webkitRequestFullscreen'));
  } catch (_) {
    return false;
  }
}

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

JSObject? _findFallbackVideoElement() {
  try {
    final found = _document.callMethod('querySelector'.toJS, 'video'.toJS);
    if (found != null && found.typeofEquals('object')) {
      return found as JSObject;
    }
  } catch (_) {}
  return null;
}

bool _isVideoFullscreen(JSObject? video) {
  if (video == null) return false;
  try {
    return video.getProperty('webkitDisplayingFullscreen'.toJS)?.dartify() ==
        true;
  } catch (_) {
    return false;
  }
}

JSObject? _resolveVideoElement(Object? videoElement) {
  if (videoElement != null) return videoElement as JSObject;
  return _findFallbackVideoElement();
}

bool isWebFullscreen({Object? videoElement}) {
  try {
    if (_currentFullscreenElement() != null) return true;
    return _isVideoFullscreen(_resolveVideoElement(videoElement));
  } catch (_) {
    return false;
  }
}

/// Enters fullscreen: uses standard Fullscreen API on desktop/Android/iPad,
/// and synchronous `<video>.webkitEnterFullscreen()` on iPhone Safari.
Future<void> enterWebFullscreen({Object? videoElement}) async {
  try {
    if (_canUseDocumentFullscreen()) {
      final el = _document.getProperty('documentElement'.toJS) as JSObject;
      if (_hasFunction(el, 'requestFullscreen')) {
        final result = el.callMethod('requestFullscreen'.toJS);
        if (result != null && result.typeofEquals('object')) {
          await (result as JSPromise).toDart.catchError((_) => null);
        }
        if (_currentFullscreenElement() != null) return;
      } else if (_hasFunction(el, 'webkitRequestFullscreen')) {
        el.callMethod('webkitRequestFullscreen'.toJS);
        if (_currentFullscreenElement() != null) return;
      }
    }

    // iPhone Safari fallback: must invoke webkitEnterFullscreen synchronously.
    final v = _resolveVideoElement(videoElement);
    if (v != null && _hasFunction(v, 'webkitEnterFullscreen')) {
      v.callMethod('webkitEnterFullscreen'.toJS);
    }
  } catch (_) {}
}

Future<void> exitWebFullscreen({Object? videoElement}) async {
  try {
    final v = _resolveVideoElement(videoElement);
    if (_isVideoFullscreen(v) && v != null && _hasFunction(v, 'webkitExitFullscreen')) {
      v.callMethod('webkitExitFullscreen'.toJS);
      return;
    }
    final doc = _document;
    if (_hasFunction(doc, 'exitFullscreen')) {
      final result = doc.callMethod('exitFullscreen'.toJS);
      if (result != null && result.typeofEquals('object')) {
        await (result as JSPromise).toDart.catchError((_) => null);
      }
    } else if (_hasFunction(doc, 'webkitExitFullscreen')) {
      doc.callMethod('webkitExitFullscreen'.toJS);
    }
  } catch (_) {}
}

Future<bool> toggleWebFullscreen({Object? videoElement}) async {
  if (isWebFullscreen(videoElement: videoElement)) {
    await exitWebFullscreen(videoElement: videoElement);
  } else {
    // On iPhone Safari, invoke synchronously without awaiting anything first
    // so the browser preserves the user gesture requirement.
    if (!_canUseDocumentFullscreen()) {
      final v = _resolveVideoElement(videoElement);
      if (v != null && _hasFunction(v, 'webkitEnterFullscreen')) {
        try {
          v.callMethod('webkitEnterFullscreen'.toJS);
        } catch (_) {}
        return _isVideoFullscreen(v);
      }
    }
    await enterWebFullscreen(videoElement: videoElement);
  }
  return isWebFullscreen(videoElement: videoElement);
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
