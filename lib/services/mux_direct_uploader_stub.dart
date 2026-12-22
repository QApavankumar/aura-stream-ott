import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'mux_direct_uploader.dart';

const int _kChunkSizeBytes = 16 * 1024 * 1024;

/// Non-web / test picker using `file_picker`.
Future<PickedMuxVideo?> pickVideoFileForMux() async {
  final PlatformFile? file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: ['mp4', 'mov', 'mkv', 'webm', 'm4v'],
  );
  if (file == null) return null;
  final size = file.lengthSync() ?? await file.length() ?? 0;
  return PickedMuxVideo(
    name: file.name,
    sizeBytes: size,
    mimeType: inferMuxVideoMime(file.name),
    handle: file,
  );
}

/// Non-web / test chunked PUT uploader streaming from `readAsByteStream()`
/// in 16 MiB slices so large movies never load completely into RAM.
Future<void> uploadPickedVideoToMuxUrl({
  required String uploadUrl,
  required PickedMuxVideo file,
  required MuxUploadProgressCallback onProgress,
  MuxUploadCancelToken? cancelToken,
}) async {
  final platformFile = file.handle as PlatformFile;
  final total = file.sizeBytes;
  if (total <= 0) {
    throw Exception('Selected video file is empty.');
  }

  final uri = Uri.parse(uploadUrl);
  final builder = BytesBuilder(copy: false);
  int offset = 0;

  Future<void> flushChunk(Uint8List slice, {required bool isFinal}) async {
    if (cancelToken?.isCancelled == true) {
      throw const MuxUploadCancelledException();
    }
    final end = offset + slice.length;
    final res = await http.put(
      uri,
      headers: {
        'Content-Type': file.mimeType,
        'Content-Range': 'bytes $offset-${end - 1}/$total',
      },
      body: slice,
    );

    if (res.statusCode == 200 || res.statusCode == 201) {
      offset = end;
      onProgress(1.0, total, total);
      return;
    }
    if (res.statusCode == 308 && !isFinal) {
      offset = end;
      onProgress((offset / total).clamp(0.0, 1.0), offset, total);
      return;
    }
    throw Exception('Mux upload failed (HTTP ${res.statusCode}).');
  }

  await for (final part in platformFile.readAsByteStream()) {
    if (cancelToken?.isCancelled == true) {
      throw const MuxUploadCancelledException();
    }
    builder.add(part);
    while (builder.length >= _kChunkSizeBytes) {
      final all = builder.takeBytes();
      final chunk = Uint8List.sublistView(all, 0, _kChunkSizeBytes);
      await flushChunk(chunk, isFinal: offset + _kChunkSizeBytes >= total);
      if (all.length > _kChunkSizeBytes) {
        builder.add(Uint8List.sublistView(all, _kChunkSizeBytes));
      }
    }
  }

  if (builder.length > 0) {
    await flushChunk(builder.takeBytes(), isFinal: true);
  }
  onProgress(1.0, total, total);
}
