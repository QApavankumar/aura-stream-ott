import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui_web' as ui_web;
import 'package:flutter/widgets.dart';
import 'web_hls_player.dart';

/// Dedicated Web HLS engine powered by `hls.js 1.5.20` (falling back to the
/// bundled `media_kit` `hls1.4.10.js` if CDN is unreachable, and native HLS on
/// Safari/iOS when MSE is unavailable).
///
/// Replaces `media_kit`'s web HLS wrapper which bundles `hls.js 1.4.10`, lacks
/// `Hls.Events.ERROR` recovery, leaks `Hls` instances across openings, triggers
/// `"Failed to load because no supported source was found."` during `stop()`,
/// and ignores quality capping/selection.
class WebHlsPlayerController {
  static int _nextId = 1;
  static Future<bool>? _hlsLoadFuture;

  static const String _cdnHlsUrl =
      'https://cdn.jsdelivr.net/npm/hls.js@1.5.20/dist/hls.min.js';
  static const String _bundledHlsUrl =
      'assets/packages/media_kit/assets/web/hls1.4.10.js';

  final WebHlsCallbacks callbacks;
  final String _viewType;

  JSObject? _video;
  JSObject? _hls;
  bool _disposed = false;
  bool _isPaused = true;
  bool _usingNativeHls = false;
  int _maxAllowedHeight = 2160;
  int _networkRetryCount = 0;
  int _mediaRecoveryCount = 0;
  int _openGeneration = 0;
  List<WebHlsQualityLevel> _levels = const [];

  WebHlsPlayerController({
    this.callbacks = const WebHlsCallbacks(),
  }) : _viewType = 'aura-web-hls-${_nextId++}' {
    final video = _createVideoElement();
    _video = video;
    _attachVideoListeners(video);

    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int _) => video as Object,
    );
  }

  bool get isSupported => true;
  bool get isPaused => _isPaused;
  Object? get rawVideoElement => _video;

  JSObject _createVideoElement() {
    final doc = globalContext.getProperty('document'.toJS) as JSObject;
    final el = doc.callMethod('createElement'.toJS, 'video'.toJS) as JSObject;
    el.setProperty('controls'.toJS, false.toJS);
    el.callMethod('setAttribute'.toJS, 'playsinline'.toJS, 'true'.toJS);
    el.callMethod(
      'setAttribute'.toJS,
      'webkit-playsinline'.toJS,
      'true'.toJS,
    );
    el.callMethod('setAttribute'.toJS, 'preload'.toJS, 'auto'.toJS);

    final style = el.getProperty('style'.toJS) as JSObject;
    style.setProperty('width'.toJS, '100%'.toJS);
    style.setProperty('height'.toJS, '100%'.toJS);
    style.setProperty('display'.toJS, 'block'.toJS);
    style.setProperty('backgroundColor'.toJS, '#000000'.toJS);
    style.setProperty('border'.toJS, 'none'.toJS);
    style.setProperty('outline'.toJS, 'none'.toJS);
    style.setProperty('objectFit'.toJS, 'contain'.toJS);
    // Let Flutter handle click/double-tap/hover HUD controls cleanly on top.
    style.setProperty('pointerEvents'.toJS, 'none'.toJS);
    return el;
  }

  void _attachVideoListeners(JSObject v) {
    void on(String event, void Function(JSAny?) handler) {
      v.callMethod('addEventListener'.toJS, event.toJS, handler.toJS);
    }

    on('play', (_) {
      if (_disposed) return;
      _isPaused = false;
      callbacks.onPlayingChanged?.call(true);
    });

    on('pause', (_) {
      if (_disposed) return;
      _isPaused = true;
      callbacks.onPlayingChanged?.call(false);
    });

    on('playing', (_) {
      if (_disposed) return;
      _isPaused = false;
      callbacks.onPlayingChanged?.call(true);
      callbacks.onBufferingChanged?.call(false);
    });

    on('waiting', (_) {
      if (_disposed) return;
      callbacks.onBufferingChanged?.call(true);
    });

    on('canplay', (_) {
      if (_disposed) return;
      callbacks.onBufferingChanged?.call(false);
    });

    on('canplaythrough', (_) {
      if (_disposed) return;
      callbacks.onBufferingChanged?.call(false);
    });

    on('ended', (_) {
      if (_disposed) return;
      _isPaused = true;
      callbacks.onPlayingChanged?.call(false);
      callbacks.onCompleted?.call();
    });

    on('timeupdate', (_) {
      if (_disposed) return;
      final t = _readFiniteSeconds(v, 'currentTime');
      if (t != null) {
        callbacks.onPositionChanged?.call(
          Duration(milliseconds: (t * 1000).round()),
        );
      }
      final buf = _readBufferedEnd(v);
      if (buf != null) {
        callbacks.onBufferedChanged?.call(buf);
      }
    });

    on('durationchange', (_) {
      if (_disposed) return;
      final d = _readFiniteSeconds(v, 'duration');
      if (d != null && d > 0) {
        callbacks.onDurationChanged?.call(
          Duration(milliseconds: (d * 1000).round()),
        );
      }
    });

    // iOS Safari native fullscreen events (webkitEnterFullscreen / Done button)
    on('webkitbeginfullscreen', (_) {
      if (_disposed) return;
      callbacks.onFullscreenChanged?.call(true);
    });

    on('webkitendfullscreen', (_) {
      if (_disposed) return;
      callbacks.onFullscreenChanged?.call(false);
    });

    on('error', (_) {
      if (_disposed) return;
      // When hls.js is active, Hls.Events.ERROR handles recovery & messaging.
      if (_hls != null && !_usingNativeHls) return;
      final errObj = v.getProperty('error'.toJS);
      String msg = 'Video playback error';
      if (errObj != null && errObj.typeofEquals('object')) {
        final obj = errObj as JSObject;
        final code = (obj.getProperty('code'.toJS)?.dartify() as num?)?.toInt();
        final rawMsg = obj.getProperty('message'.toJS)?.dartify()?.toString();
        if (rawMsg != null && rawMsg.trim().isNotEmpty) {
          msg = rawMsg.trim();
        } else if (code != null) {
          msg = _describeMediaErrorCode(code);
        }
      }
      callbacks.onBufferingChanged?.call(false);
      callbacks.onError?.call(msg);
    });
  }

  String _describeMediaErrorCode(int code) {
    return switch (code) {
      1 => 'Playback was aborted.',
      2 => 'Network error while downloading video stream.',
      3 => 'Browser failed to decode this video stream.',
      4 => 'Video format or stream source is not supported.',
      _ => 'Video playback error (code $code).',
    };
  }

  double? _readFiniteSeconds(JSObject obj, String prop) {
    final val = obj.getProperty(prop.toJS)?.dartify();
    if (val is num) {
      final d = val.toDouble();
      if (d.isFinite && d >= 0) return d;
    }
    return null;
  }

  Duration? _readBufferedEnd(JSObject v) {
    final buffered = v.getProperty('buffered'.toJS);
    if (buffered == null || !buffered.typeofEquals('object')) return null;
    final bufObj = buffered as JSObject;
    final len = (bufObj.getProperty('length'.toJS)?.dartify() as num?)?.toInt() ?? 0;
    if (len <= 0) return null;
    final endVal = bufObj.callMethod('end'.toJS, (len - 1).toJS)?.dartify();
    if (endVal is num) {
      final d = endVal.toDouble();
      if (d.isFinite && d >= 0) {
        return Duration(milliseconds: (d * 1000).round());
      }
    }
    return null;
  }

  static Future<bool> _ensureHlsScript() {
    if (_hasUsableHls()) return Future.value(true);
    _hlsLoadFuture ??= _loadHlsScriptChain();
    return _hlsLoadFuture!;
  }

  static bool _hasUsableHls() {
    if (!globalContext.has('Hls')) return false;
    final ctor = globalContext.getProperty('Hls'.toJS);
    return ctor != null && ctor.typeofEquals('function');
  }

  static Future<bool> _loadHlsScriptChain() async {
    final cdnOk = await _injectScript(_cdnHlsUrl, const Duration(seconds: 5));
    if (cdnOk && _hasUsableHls()) return true;
    final localOk =
        await _injectScript(_bundledHlsUrl, const Duration(seconds: 5));
    return localOk && _hasUsableHls();
  }

  static Future<bool> _injectScript(String src, Duration timeout) {
    final completer = Completer<bool>();
    try {
      final doc = globalContext.getProperty('document'.toJS) as JSObject;
      final head = (doc.getProperty('head'.toJS) ??
          doc.getProperty('documentElement'.toJS)) as JSObject;
      final script =
          doc.callMethod('createElement'.toJS, 'script'.toJS) as JSObject;
      script.setProperty('type'.toJS, 'text/javascript'.toJS);
      script.setProperty('async'.toJS, true.toJS);
      script.setProperty('src'.toJS, src.toJS);

      final timer = Timer(timeout, () {
        if (!completer.isCompleted) completer.complete(false);
      });

      script.setProperty(
        'onload'.toJS,
        ((JSAny? _) {
          timer.cancel();
          if (!completer.isCompleted) completer.complete(true);
        }).toJS,
      );
      script.setProperty(
        'onerror'.toJS,
        ((JSAny? _) {
          timer.cancel();
          if (!completer.isCompleted) completer.complete(false);
        }).toJS,
      );

      head.callMethod('appendChild'.toJS, script);
    } catch (_) {
      if (!completer.isCompleted) completer.complete(false);
    }
    return completer.future;
  }

  void _destroyHls() {
    final hls = _hls;
    _hls = null;
    if (hls != null) {
      try {
        hls.callMethod('destroy'.toJS);
      } catch (_) {}
    }
    _levels = const [];
  }

  bool _isHlsJsSupported() {
    if (!_hasUsableHls()) return false;
    try {
      final ctor = globalContext.getProperty('Hls'.toJS) as JSObject;
      final supported = ctor.callMethod('isSupported'.toJS)?.dartify();
      return supported == true;
    } catch (_) {
      return false;
    }
  }

  bool _canPlayNativeHls(JSObject v) {
    try {
      final res = v
          .callMethod('canPlayType'.toJS, 'application/vnd.apple.mpegurl'.toJS)
          ?.dartify()
          ?.toString();
      return res != null && res.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> open(
    String url, {
    bool play = true,
    int maxAllowedHeight = 2160,
  }) async {
    if (_disposed) return;
    final video = _video;
    if (video == null) return;

    final gen = ++_openGeneration;
    _maxAllowedHeight = maxAllowedHeight;
    _networkRetryCount = 0;
    _mediaRecoveryCount = 0;
    _usingNativeHls = false;

    _destroyHls();
    callbacks.onBufferingChanged?.call(true);

    try {
      video.callMethod('pause'.toJS);
    } catch (_) {}

    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      callbacks.onBufferingChanged?.call(false);
      callbacks.onError?.call('Missing HLS stream URL.');
      return;
    }

    await _ensureHlsScript();
    if (_disposed || gen != _openGeneration) return;

    if (_isHlsJsSupported()) {
      _openWithHlsJs(video, trimmed, play: play, gen: gen);
      return;
    }

    if (_canPlayNativeHls(video)) {
      _usingNativeHls = true;
      video.setProperty('src'.toJS, trimmed.toJS);
      video.callMethod('load'.toJS);
      if (play) {
        this.play();
      }
      return;
    }

    callbacks.onBufferingChanged?.call(false);
    callbacks.onError?.call(
      'HLS playback is not supported in this browser. Please try a newer version of Chrome, Edge, Firefox, or Safari.',
    );
  }

  void _openWithHlsJs(
    JSObject video,
    String url, {
    required bool play,
    required int gen,
  }) {
    final hlsCtor = globalContext.getProperty('Hls'.toJS) as JSFunction;
    final hlsCtorObj = hlsCtor as JSObject;
    final eventsObj = hlsCtorObj.getProperty('Events'.toJS) as JSObject;
    final errorTypesObj = hlsCtorObj.getProperty('ErrorTypes'.toJS) as JSObject;

    final config = JSObject();
    config.setProperty('enableWorker'.toJS, true.toJS);
    config.setProperty('lowLatencyMode'.toJS, false.toJS);
    config.setProperty('capLevelToPlayerSize'.toJS, false.toJS);
    config.setProperty('startLevel'.toJS, (-1).toJS);
    config.setProperty('maxBufferLength'.toJS, 30.toJS);
    config.setProperty('maxMaxBufferLength'.toJS, 60.toJS);
    config.setProperty('fragLoadingMaxRetry'.toJS, 4.toJS);
    config.setProperty('manifestLoadingMaxRetry'.toJS, 3.toJS);
    config.setProperty('levelLoadingMaxRetry'.toJS, 3.toJS);

    final hls = hlsCtor.callAsConstructor<JSObject>(config);
    _hls = hls;

    final manifestParsedEvent =
        eventsObj.getProperty('MANIFEST_PARSED'.toJS) as JSString;
    final audioTracksUpdatedEvent =
        eventsObj.getProperty('AUDIO_TRACKS_UPDATED'.toJS) as JSString?;
    final audioTrackSwitchedEvent =
        eventsObj.getProperty('AUDIO_TRACK_SWITCHED'.toJS) as JSString?;
    final subtitleTracksUpdatedEvent =
        eventsObj.getProperty('SUBTITLE_TRACKS_UPDATED'.toJS) as JSString?;
    final subtitleTrackSwitchEvent =
        eventsObj.getProperty('SUBTITLE_TRACK_SWITCH'.toJS) as JSString?;
    final errorEvent = eventsObj.getProperty('ERROR'.toJS) as JSString;
    final networkErrorType =
        errorTypesObj.getProperty('NETWORK_ERROR'.toJS)?.dartify()?.toString();
    final mediaErrorType =
        errorTypesObj.getProperty('MEDIA_ERROR'.toJS)?.dartify()?.toString();

    void emitAudioTracks() {
      if (_disposed || gen != _openGeneration || _hls != hls) return;
      final tracks = _parseAudioTracks(hls);
      callbacks.onAudioTracksLoaded?.call(tracks);
      final activeIdx =
          (hls.getProperty('audioTrack'.toJS)?.dartify() as num?)?.toInt() ?? -1;
      if (activeIdx >= 0) {
        callbacks.onAudioTrackChanged?.call(activeIdx);
      }
    }

    void emitSubtitleTracks() {
      if (_disposed || gen != _openGeneration || _hls != hls) return;
      final tracks = _parseSubtitleTracks(hls);
      callbacks.onSubtitleTracksLoaded?.call(tracks);
      final activeIdx =
          (hls.getProperty('subtitleTrack'.toJS)?.dartify() as num?)?.toInt() ??
              -1;
      callbacks.onSubtitleTrackChanged?.call(activeIdx);
    }

    hls.callMethod(
      'on'.toJS,
      manifestParsedEvent,
      ((JSAny? _, JSAny? __) {
        if (_disposed || gen != _openGeneration || _hls != hls) return;
        _levels = _parseLevels(hls);
        _applyAutoLevelCap(hls, _maxAllowedHeight);
        callbacks.onLevelsLoaded?.call(_levels);
        emitAudioTracks();
        emitSubtitleTracks();
        callbacks.onBufferingChanged?.call(false);
        if (play) {
          this.play();
        }
      }).toJS,
    );

    if (audioTracksUpdatedEvent != null) {
      hls.callMethod(
        'on'.toJS,
        audioTracksUpdatedEvent,
        ((JSAny? _, JSAny? __) => emitAudioTracks()).toJS,
      );
    }

    if (audioTrackSwitchedEvent != null) {
      hls.callMethod(
        'on'.toJS,
        audioTrackSwitchedEvent,
        ((JSAny? _, JSAny? rawData) {
          if (_disposed || gen != _openGeneration || _hls != hls) return;
          if (rawData != null && rawData.typeofEquals('object')) {
            final idx = ((rawData as JSObject).getProperty('id'.toJS)?.dartify()
                    as num?)
                ?.toInt();
            if (idx != null && idx >= 0) {
              callbacks.onAudioTrackChanged?.call(idx);
            }
          }
        }).toJS,
      );
    }

    if (subtitleTracksUpdatedEvent != null) {
      hls.callMethod(
        'on'.toJS,
        subtitleTracksUpdatedEvent,
        ((JSAny? _, JSAny? __) => emitSubtitleTracks()).toJS,
      );
    }

    if (subtitleTrackSwitchEvent != null) {
      hls.callMethod(
        'on'.toJS,
        subtitleTrackSwitchEvent,
        ((JSAny? _, JSAny? rawData) {
          if (_disposed || gen != _openGeneration || _hls != hls) return;
          if (rawData != null && rawData.typeofEquals('object')) {
            final idx = ((rawData as JSObject).getProperty('id'.toJS)?.dartify()
                    as num?)
                ?.toInt();
            if (idx != null) {
              callbacks.onSubtitleTrackChanged?.call(idx);
            }
          }
        }).toJS,
      );
    }

    hls.callMethod(
      'on'.toJS,
      errorEvent,
      ((JSAny? _, JSAny? rawData) {
        if (_disposed || gen != _openGeneration || _hls != hls) return;
        if (rawData == null || !rawData.typeofEquals('object')) return;
        final data = rawData as JSObject;
        final isFatal = data.getProperty('fatal'.toJS)?.dartify() == true;
        if (!isFatal) return;

        final type = data.getProperty('type'.toJS)?.dartify()?.toString() ?? '';
        final details =
            data.getProperty('details'.toJS)?.dartify()?.toString() ??
                'unknownError';

        int? httpCode;
        final resp = data.getProperty('response'.toJS);
        if (resp != null && resp.typeofEquals('object')) {
          httpCode = ((resp as JSObject).getProperty('code'.toJS)?.dartify()
                  as num?)
              ?.toInt();
        }

        if (type == networkErrorType && _networkRetryCount < 2) {
          _networkRetryCount++;
          callbacks.onBufferingChanged?.call(true);
          Timer(Duration(milliseconds: 600 * _networkRetryCount), () {
            if (_disposed || gen != _openGeneration || _hls != hls) return;
            try {
              hls.callMethod('startLoad'.toJS);
            } catch (_) {}
          });
          return;
        }

        if (type == mediaErrorType && _mediaRecoveryCount < 2) {
          _mediaRecoveryCount++;
          callbacks.onBufferingChanged?.call(true);
          try {
            if (_mediaRecoveryCount == 2) {
              hls.callMethod('swapAudioCodec'.toJS);
            }
            hls.callMethod('recoverMediaError'.toJS);
            return;
          } catch (_) {}
        }

        callbacks.onBufferingChanged?.call(false);
        final statusSuffix =
            (httpCode != null && httpCode > 0) ? ', HTTP $httpCode' : '';
        callbacks.onError?.call(
          'HLS playback error ($details$statusSuffix). Please retry or check the stream.',
        );
      }).toJS,
    );

    hls.callMethod('attachMedia'.toJS, video);
    hls.callMethod('loadSource'.toJS, url.toJS);
  }

  List<WebHlsQualityLevel> _parseLevels(JSObject hls) {
    final rawLevels = hls.getProperty('levels'.toJS);
    if (rawLevels == null || !rawLevels.typeofEquals('object')) return const [];
    final arr = rawLevels as JSObject;
    final len = (arr.getProperty('length'.toJS)?.dartify() as num?)?.toInt() ?? 0;
    final result = <WebHlsQualityLevel>[];
    for (var i = 0; i < len; i++) {
      final item = arr.getProperty(i.toJS);
      if (item == null || !item.typeofEquals('object')) continue;
      final level = item as JSObject;
      final w =
          (level.getProperty('width'.toJS)?.dartify() as num?)?.toInt() ?? 0;
      final h =
          (level.getProperty('height'.toJS)?.dartify() as num?)?.toInt() ?? 0;
      final br =
          (level.getProperty('bitrate'.toJS)?.dartify() as num?)?.toInt() ?? 0;
      result.add(
        WebHlsQualityLevel(index: i, width: w, height: h, bitrate: br),
      );
    }
    return result;
  }

  List<WebHlsAudioTrack> _parseAudioTracks(JSObject hls) {
    final raw = hls.getProperty('audioTracks'.toJS);
    if (raw == null || !raw.typeofEquals('object')) return const [];
    final arr = raw as JSObject;
    final len = (arr.getProperty('length'.toJS)?.dartify() as num?)?.toInt() ?? 0;
    final result = <WebHlsAudioTrack>[];
    for (var i = 0; i < len; i++) {
      final item = arr.getProperty(i.toJS);
      if (item == null || !item.typeofEquals('object')) continue;
      final t = item as JSObject;
      final name = (t.getProperty('name'.toJS)?.dartify()?.toString() ?? '').trim();
      final lang = (t.getProperty('lang'.toJS)?.dartify()?.toString() ?? '').trim();
      final isDefault = t.getProperty('default'.toJS)?.dartify() == true;
      final label = name.isNotEmpty
          ? name
          : (lang.isNotEmpty && lang.toLowerCase() != 'und'
              ? lang.toUpperCase()
              : (len > 1 ? 'Track ${i + 1}' : 'Default'));
      result.add(
        WebHlsAudioTrack(
          index: i,
          name: label,
          language: lang,
          isDefault: isDefault,
        ),
      );
    }
    return result;
  }

  List<WebHlsSubtitleTrack> _parseSubtitleTracks(JSObject hls) {
    final raw = hls.getProperty('subtitleTracks'.toJS);
    if (raw == null || !raw.typeofEquals('object')) return const [];
    final arr = raw as JSObject;
    final len = (arr.getProperty('length'.toJS)?.dartify() as num?)?.toInt() ?? 0;
    final result = <WebHlsSubtitleTrack>[];
    for (var i = 0; i < len; i++) {
      final item = arr.getProperty(i.toJS);
      if (item == null || !item.typeofEquals('object')) continue;
      final t = item as JSObject;
      final name = (t.getProperty('name'.toJS)?.dartify()?.toString() ?? '').trim();
      final lang = (t.getProperty('lang'.toJS)?.dartify()?.toString() ?? '').trim();
      final isDefault = t.getProperty('default'.toJS)?.dartify() == true;
      final label = name.isNotEmpty
          ? name
          : (lang.isNotEmpty && lang.toLowerCase() != 'und'
              ? lang.toUpperCase()
              : 'Caption ${i + 1}');
      result.add(
        WebHlsSubtitleTrack(
          index: i,
          name: label,
          language: lang,
          isDefault: isDefault,
        ),
      );
    }
    return result;
  }

  void _applyAutoLevelCap(JSObject hls, int maxHeight) {
    if (_levels.isEmpty) return;
    int maxIdx = -1;
    int maxFoundTier = -1;
    for (final lvl in _levels) {
      final tier = lvl.tierHeight;
      if (tier > 0 && tier <= maxHeight && tier >= maxFoundTier) {
        maxFoundTier = tier;
        maxIdx = lvl.index;
      }
    }
    // If every level exceeds the cap (e.g. single 1080p-only source), allow lowest level.
    if (maxIdx == -1) {
      WebHlsQualityLevel? smallest;
      for (final lvl in _levels) {
        if (smallest == null ||
            (lvl.tierHeight > 0 && lvl.tierHeight < smallest.tierHeight)) {
          smallest = lvl;
        }
      }
      maxIdx = smallest?.index ?? -1;
    }
    try {
      hls.setProperty('autoLevelCapping'.toJS, maxIdx.toJS);
    } catch (_) {}
  }

  void play() {
    final video = _video;
    if (_disposed || video == null) return;
    try {
      final maybePromise = video.callMethod('play'.toJS);
      if (maybePromise != null && maybePromise.typeofEquals('object')) {
        final promise = maybePromise as JSObject;
        final catchFn = promise.getProperty('catch'.toJS);
        if (catchFn != null && catchFn.typeofEquals('function')) {
          promise.callMethod(
            'catch'.toJS,
            ((JSAny? err) {
              if (_disposed) return;
              String msg = 'play() failed';
              if (err != null && err.typeofEquals('object')) {
                final errObj = err as JSObject;
                final name =
                    errObj.getProperty('name'.toJS)?.dartify()?.toString() ?? '';
                if (name == 'AbortError') return;
                final detail =
                    errObj.getProperty('message'.toJS)?.dartify()?.toString() ??
                        '';
                msg = detail.isNotEmpty ? '$name: $detail' : name;
              }
              callbacks.onError?.call(msg);
            }).toJS,
          );
        }
      }
    } catch (e) {
      callbacks.onError?.call('Playback start failed: $e');
    }
  }

  void pause() {
    final video = _video;
    if (_disposed || video == null) return;
    try {
      video.callMethod('pause'.toJS);
    } catch (_) {}
  }

  void playOrPause() {
    if (_isPaused) {
      play();
    } else {
      pause();
    }
  }

  void seek(Duration position) {
    final video = _video;
    if (_disposed || video == null) return;
    final secs = (position.inMilliseconds / 1000.0).clamp(0.0, 1e9);
    try {
      video.setProperty('currentTime'.toJS, secs.toJS);
    } catch (_) {}
  }

  void setVolume(double volume0To100) {
    final video = _video;
    if (_disposed || video == null) return;
    final v = (volume0To100 / 100.0).clamp(0.0, 1.0);
    try {
      video.setProperty('volume'.toJS, v.toJS);
      video.setProperty('muted'.toJS, (v == 0.0).toJS);
    } catch (_) {}
  }

  void setRate(double rate) {
    final video = _video;
    if (_disposed || video == null) return;
    try {
      video.setProperty('playbackRate'.toJS, rate.clamp(0.25, 4.0).toJS);
    } catch (_) {}
  }

  void setObjectFit(BoxFit fit) {
    final video = _video;
    if (_disposed || video == null) return;
    final cssFit = switch (fit) {
      BoxFit.cover => 'cover',
      BoxFit.fill => 'fill',
      BoxFit.fitWidth => 'cover',
      BoxFit.fitHeight => 'contain',
      BoxFit.none => 'none',
      BoxFit.scaleDown => 'scale-down',
      BoxFit.contain => 'contain',
    };
    try {
      final style = video.getProperty('style'.toJS) as JSObject;
      style.setProperty('objectFit'.toJS, cssFit.toJS);
    } catch (_) {}
  }

  void setMaxAllowedHeight(int maxHeight) {
    _maxAllowedHeight = maxHeight;
    final hls = _hls;
    if (hls != null) {
      _applyAutoLevelCap(hls, maxHeight);
    }
  }

  void selectQualityHeight(int? targetHeight) {
    final hls = _hls;
    if (hls == null) return;
    try {
      if (targetHeight == null) {
        _applyAutoLevelCap(hls, _maxAllowedHeight);
        hls.setProperty('currentLevel'.toJS, (-1).toJS);
        return;
      }
      final cappedTarget = targetHeight <= _maxAllowedHeight
          ? targetHeight
          : _maxAllowedHeight;
      WebHlsQualityLevel? best;
      var smallestDiff = 1 << 30;
      for (final lvl in _levels) {
        if (lvl.tierHeight <= 0 || lvl.tierHeight > _maxAllowedHeight) continue;
        final diff = (lvl.tierHeight - cappedTarget).abs();
        if (diff < smallestDiff) {
          smallestDiff = diff;
          best = lvl;
        }
      }
      if (best != null) {
        hls.setProperty('currentLevel'.toJS, best.index.toJS);
      }
    } catch (_) {}
  }

  void selectQualityLevel(int? levelIndex) {
    final hls = _hls;
    if (hls == null) return;
    try {
      if (levelIndex == null || levelIndex < 0) {
        _applyAutoLevelCap(hls, _maxAllowedHeight);
        hls.setProperty('currentLevel'.toJS, (-1).toJS);
        return;
      }
      hls.setProperty('currentLevel'.toJS, levelIndex.toJS);
    } catch (_) {}
  }

  void selectAudioTrack(int trackIndex) {
    final hls = _hls;
    if (hls == null || trackIndex < 0) return;
    try {
      hls.setProperty('audioTrack'.toJS, trackIndex.toJS);
    } catch (_) {}
  }

  void selectSubtitleTrack(int trackIndex) {
    final hls = _hls;
    if (hls == null) return;
    try {
      hls.setProperty('subtitleDisplay'.toJS, (trackIndex >= 0).toJS);
      hls.setProperty('subtitleTrack'.toJS, trackIndex.toJS);
    } catch (_) {}
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _openGeneration++;
    _destroyHls();
    final video = _video;
    _video = null;
    if (video != null) {
      try {
        video.callMethod('pause'.toJS);
        video.callMethod('removeAttribute'.toJS, 'src'.toJS);
        video.callMethod('load'.toJS);
        video.callMethod('remove'.toJS);
      } catch (_) {}
    }
  }

  Widget buildView({Key? key}) {
    return HtmlElementView(key: key, viewType: _viewType);
  }
}
