import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'mux_direct_uploader.dart';

/// 16 MiB chunk size (exact multiple of 256 KiB required by Mux/GCS resumable uploads).
const int _kChunkSizeBytes = 16 * 1024 * 1024;
const int _kMaxChunkRetries = 5;

/// Opens a native browser `<input type="file">` picker and returns the raw
/// `File` handle without reading bytes into RAM (fixes Chrome's 2 GB
/// `TypeError: Failed to fetch` / `ArrayBuffer` limit).
Future<PickedMuxVideo?> pickVideoFileForMux() {
  final completer = Completer<PickedMuxVideo?>();
  final doc = globalContext.getProperty('document'.toJS) as JSObject;
  final body = doc.getProperty('body'.toJS) as JSObject;
  final input = doc.callMethod('createElement'.toJS, 'input'.toJS) as JSObject;

  input.setProperty('type'.toJS, 'file'.toJS);
  input.setProperty(
    'accept'.toJS,
    '.mp4,.mov,.mkv,.webm,.m4v,video/*'.toJS,
  );
  final style = input.getProperty('style'.toJS) as JSObject;
  style.setProperty('display'.toJS, 'none'.toJS);

  bool settled = false;
  void cleanup() {
    try {
      input.callMethod('remove'.toJS);
    } catch (_) {}
  }

  void finish(PickedMuxVideo? value) {
    if (settled) return;
    settled = true;
    cleanup();
    if (!completer.isCompleted) completer.complete(value);
  }

  input.callMethod(
    'addEventListener'.toJS,
    'change'.toJS,
    ((JSAny? _) {
      final files = input.getProperty('files'.toJS);
      if (files == null || !files.typeofEquals('object')) {
        finish(null);
        return;
      }
      final filesObj = files as JSObject;
      final len =
          (filesObj.getProperty('length'.toJS)?.dartify() as num?)?.toInt() ?? 0;
      if (len <= 0) {
        finish(null);
        return;
      }
      final file = filesObj.getProperty(0.toJS) as JSObject;
      final name = file.getProperty('name'.toJS)?.dartify()?.toString() ?? 'video.mp4';
      final size =
          (file.getProperty('size'.toJS)?.dartify() as num?)?.toInt() ?? 0;
      final rawType = file.getProperty('type'.toJS)?.dartify()?.toString() ?? '';
      final mime = rawType.trim().isNotEmpty ? rawType.trim() : inferMuxVideoMime(name);

      finish(
        PickedMuxVideo(
          name: name,
          sizeBytes: size,
          mimeType: mime,
          handle: file,
        ),
      );
    }).toJS,
  );

  input.callMethod(
    'addEventListener'.toJS,
    'cancel'.toJS,
    ((JSAny? _) => finish(null)).toJS,
  );

  body.callMethod('appendChild'.toJS, input);
  input.callMethod('click'.toJS);
  return completer.future;
}

/// Uploads a browser `File` directly to Mux's signed resumable upload URL in
/// sequential 16 MiB chunks (`Content-Range: bytes start-end/total`, handling
/// `308 Resume Incomplete` and `200`/`201`). Keeps RAM usage under ~16 MB even
/// for 5–50 GB feature films and retries dropped chunks automatically.
Future<void> uploadPickedVideoToMuxUrl({
  required String uploadUrl,
  required PickedMuxVideo file,
  required MuxUploadProgressCallback onProgress,
  MuxUploadCancelToken? cancelToken,
}) async {
  final jsFile = file.handle as JSObject;
  final total = file.sizeBytes;
  if (total <= 0) {
    throw Exception('Selected video file is empty.');
  }

  int offset = 0;
  int retries = 0;

  while (offset < total) {
    if (cancelToken?.isCancelled == true) {
      throw const MuxUploadCancelledException();
    }

    final remaining = total - offset;
    final chunkLen =
        remaining > _kChunkSizeBytes ? _kChunkSizeBytes : remaining;
    final end = offset + chunkLen;
    final chunkBlob = jsFile.callMethod('slice'.toJS, offset.toJS, end.toJS);

    final res = await _putChunk(
      uploadUrl: uploadUrl,
      body: chunkBlob,
      contentType: file.mimeType,
      contentRange: 'bytes $offset-${end - 1}/$total',
      onChunkLoaded: (loaded) {
        final uploaded = (offset + loaded).clamp(0, total);
        onProgress(uploaded / total, uploaded, total);
      },
      cancelToken: cancelToken,
    );

    if (cancelToken?.isCancelled == true) {
      throw const MuxUploadCancelledException();
    }

    if (res.status == 200 || res.status == 201) {
      onProgress(1.0, total, total);
      return;
    }

    if (res.status == 308) {
      retries = 0;
      final confirmedEnd = _parseRangeHeaderEnd(res.rangeHeader);
      offset = confirmedEnd != null ? (confirmedEnd + 1) : end;
      onProgress((offset / total).clamp(0.0, 1.0), offset.clamp(0, total), total);
      continue;
    }

    final isRetryable =
        res.networkError || res.status == 429 || res.status >= 500;
    if (isRetryable && retries < _kMaxChunkRetries) {
      retries++;
      final backoffSeconds = (1 << (retries - 1)).clamp(1, 10);
      await Future<void>.delayed(Duration(seconds: backoffSeconds));
      if (cancelToken?.isCancelled == true) {
        throw const MuxUploadCancelledException();
      }
      final probe = await _probeUploadedOffset(uploadUrl, total, cancelToken);
      if (probe != null) {
        if (probe.complete) {
          onProgress(1.0, total, total);
          return;
        }
        offset = probe.nextOffset;
      }
      continue;
    }

    if (res.status == 0) {
      throw Exception(
        'Network or CORS error while uploading chunk at ${formatMuxBytes(offset)} / ${formatMuxBytes(total)}.',
      );
    }
    throw Exception(
      'Mux chunked upload failed (HTTP ${res.status}) at ${formatMuxBytes(offset)} / ${formatMuxBytes(total)}.',
    );
  }

  onProgress(1.0, total, total);
}

class _ChunkResponse {
  final int status;
  final String? rangeHeader;
  final bool networkError;

  const _ChunkResponse({
    required this.status,
    this.rangeHeader,
    this.networkError = false,
  });
}

class _OffsetProbe {
  final bool complete;
  final int nextOffset;

  const _OffsetProbe({required this.complete, required this.nextOffset});
}

int? _parseRangeHeaderEnd(String? rangeHeader) {
  if (rangeHeader == null || rangeHeader.isEmpty) return null;
  final match = RegExp(r'bytes=\d+-(\d+)').firstMatch(rangeHeader);
  if (match == null) return null;
  return int.tryParse(match.group(1)!);
}

Future<_OffsetProbe?> _probeUploadedOffset(
  String uploadUrl,
  int total,
  MuxUploadCancelToken? cancelToken,
) async {
  final res = await _putChunk(
    uploadUrl: uploadUrl,
    body: null,
    contentType: null,
    contentRange: 'bytes */$total',
    onChunkLoaded: (_) {},
    cancelToken: cancelToken,
  );
  if (res.status == 200 || res.status == 201) {
    return _OffsetProbe(complete: true, nextOffset: total);
  }
  if (res.status == 308) {
    final end = _parseRangeHeaderEnd(res.rangeHeader);
    if (end != null) {
      return _OffsetProbe(complete: false, nextOffset: end + 1);
    }
    // If CORS hides the Range header, keep retrying from the caller's current offset.
    return null;
  }
  return null;
}

Future<_ChunkResponse> _putChunk({
  required String uploadUrl,
  required JSAny? body,
  required String? contentType,
  required String contentRange,
  required void Function(int loaded) onChunkLoaded,
  MuxUploadCancelToken? cancelToken,
}) {
  final ctor = globalContext.getProperty('XMLHttpRequest'.toJS);
  if (ctor == null || !ctor.typeofEquals('function')) {
    return Future.value(const _ChunkResponse(status: 0, networkError: true));
  }

  final completer = Completer<_ChunkResponse>();
  final xhr = (ctor as JSFunction).callAsConstructor<JSObject>();

  void finish(_ChunkResponse response) {
    cancelToken?.bindAbort(null);
    if (!completer.isCompleted) completer.complete(response);
  }

  cancelToken?.bindAbort(() {
    try {
      xhr.callMethod('abort'.toJS);
    } catch (_) {}
    if (!completer.isCompleted) {
      completer.completeError(const MuxUploadCancelledException());
    }
  });

  xhr.callMethod('open'.toJS, 'PUT'.toJS, uploadUrl.toJS);
  if (contentType != null && contentType.isNotEmpty) {
    xhr.callMethod('setRequestHeader'.toJS, 'Content-Type'.toJS, contentType.toJS);
  }
  xhr.callMethod('setRequestHeader'.toJS, 'Content-Range'.toJS, contentRange.toJS);

  final uploadObj = xhr.getProperty('upload'.toJS);
  if (uploadObj != null && uploadObj.typeofEquals('object')) {
    (uploadObj as JSObject).setProperty(
      'onprogress'.toJS,
      ((JSObject event) {
        final lengthComp =
            event.getProperty('lengthComputable'.toJS)?.dartify() == true;
        if (!lengthComp) return;
        final loaded =
            (event.getProperty('loaded'.toJS)?.dartify() as num?)?.toInt() ?? 0;
        onChunkLoaded(loaded);
      }).toJS,
    );
  }

  xhr.setProperty(
    'onload'.toJS,
    ((JSAny? _) {
      final status =
          (xhr.getProperty('status'.toJS)?.dartify() as num?)?.toInt() ?? 0;
      String? range;
      try {
        range = xhr
            .callMethod('getResponseHeader'.toJS, 'Range'.toJS)
            ?.dartify()
            ?.toString();
      } catch (_) {}
      finish(_ChunkResponse(status: status, rangeHeader: range));
    }).toJS,
  );

  xhr.setProperty(
    'onerror'.toJS,
    ((JSAny? _) {
      finish(const _ChunkResponse(status: 0, networkError: true));
    }).toJS,
  );

  xhr.setProperty(
    'onabort'.toJS,
    ((JSAny? _) {
      cancelToken?.bindAbort(null);
      if (!completer.isCompleted) {
        completer.completeError(const MuxUploadCancelledException());
      }
    }).toJS,
  );

  if (body != null) {
    xhr.callMethod('send'.toJS, body);
  } else {
    xhr.callMethod('send'.toJS);
  }

  return completer.future;
}
