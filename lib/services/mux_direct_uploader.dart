export 'mux_direct_uploader_stub.dart'
    if (dart.library.js_interop) 'mux_direct_uploader_web.dart';

/// Represents a video file selected for direct upload to Mux without buffering
/// the entire movie in memory (supports files larger than 2 GB).
class PickedMuxVideo {
  final String name;
  final int sizeBytes;
  final String mimeType;
  final Object handle;

  const PickedMuxVideo({
    required this.name,
    required this.sizeBytes,
    required this.mimeType,
    required this.handle,
  });
}

/// Callback receiving normalized progress (0..1) and exact byte counts.
typedef MuxUploadProgressCallback = void Function(
  double progress,
  int uploadedBytes,
  int totalBytes,
);

/// Cooperative cancellation handle for an active chunked Mux upload.
class MuxUploadCancelToken {
  bool _isCancelled = false;
  void Function()? _abortActive;

  bool get isCancelled => _isCancelled;

  void bindAbort(void Function()? abortFn) {
    _abortActive = abortFn;
    if (_isCancelled && abortFn != null) {
      abortFn();
    }
  }

  void cancel() {
    if (_isCancelled) return;
    _isCancelled = true;
    _abortActive?.call();
  }
}

/// Thrown when an admin cancels an active Mux upload.
class MuxUploadCancelledException implements Exception {
  const MuxUploadCancelledException();

  @override
  String toString() => 'Upload cancelled.';
}

/// Infers a standard video MIME type from a filename extension.
String inferMuxVideoMime(String filename) {
  final ext = filename.contains('.') ? filename.split('.').last.toLowerCase() : '';
  switch (ext) {
    case 'mov':
      return 'video/quicktime';
    case 'webm':
      return 'video/webm';
    case 'mkv':
      return 'video/x-matroska';
    case 'm4v':
      return 'video/x-m4v';
    default:
      return 'video/mp4';
  }
}

/// Formats byte counts concisely for upload progress UI (e.g., `1.42 GB`).
String formatMuxBytes(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) {
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
  return '$bytes B';
}
