import 'dart:typed_data';
import 'package:http/http.dart' as http;

/// Non-web / test direct PUT uploader fallback for Mux Direct Upload URLs.
Future<void> uploadBytesToMuxUrl({
  required String uploadUrl,
  required Uint8List bytes,
  required String contentType,
  required void Function(double progress) onProgress,
}) async {
  onProgress(0.15);
  final res = await http.put(
    Uri.parse(uploadUrl),
    headers: {'Content-Type': contentType},
    body: bytes,
  );
  if (res.statusCode < 200 || res.statusCode >= 300) {
    throw Exception('Mux upload failed (HTTP ${res.statusCode}).');
  }
  onProgress(1.0);
}
