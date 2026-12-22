import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

/// Wasm-safe `dart:js_interop` XHR uploader sending video bytes directly from
/// the browser to Mux's signed upload URL (never passing through Render) with
/// real-time upload progress callbacks.
Future<void> uploadBytesToMuxUrl({
  required String uploadUrl,
  required Uint8List bytes,
  required String contentType,
  required void Function(double progress) onProgress,
}) async {
  final ctor = globalContext.getProperty('XMLHttpRequest'.toJS);
  if (ctor == null || !ctor.typeofEquals('function')) {
    throw Exception('Browser XMLHttpRequest is unavailable.');
  }

  final completer = Completer<void>();
  final xhr = (ctor as JSFunction).callAsConstructor<JSObject>();

  xhr.callMethod('open'.toJS, 'PUT'.toJS, uploadUrl.toJS);
  xhr.callMethod('setRequestHeader'.toJS, 'Content-Type'.toJS, contentType.toJS);

  final uploadObj = xhr.getProperty('upload'.toJS);
  if (uploadObj != null && uploadObj.typeofEquals('object')) {
    final onProg = ((JSObject event) {
      final lengthComp = event.getProperty('lengthComputable'.toJS)?.dartify() == true;
      if (!lengthComp) return;
      final loaded = (event.getProperty('loaded'.toJS)?.dartify() as num?)?.toDouble() ?? 0;
      final total = (event.getProperty('total'.toJS)?.dartify() as num?)?.toDouble() ?? 0;
      if (total > 0) {
        onProgress((loaded / total).clamp(0.0, 1.0));
      }
    }).toJS;
    (uploadObj as JSObject).setProperty('onprogress'.toJS, onProg);
  }

  xhr.setProperty(
    'onload'.toJS,
    ((JSAny? _) {
      final status = (xhr.getProperty('status'.toJS)?.dartify() as num?)?.toInt() ?? 0;
      if (status >= 200 && status < 300) {
        onProgress(1.0);
        if (!completer.isCompleted) completer.complete();
      } else {
        if (!completer.isCompleted) {
          completer.completeError(
            Exception('Mux direct upload failed (HTTP $status).'),
          );
        }
      }
    }).toJS,
  );

  xhr.setProperty(
    'onerror'.toJS,
    ((JSAny? _) {
      if (!completer.isCompleted) {
        completer.completeError(
          Exception('Network or CORS error while uploading directly to Mux.'),
        );
      }
    }).toJS,
  );

  xhr.callMethod('send'.toJS, bytes.toJS);
  return completer.future;
}
