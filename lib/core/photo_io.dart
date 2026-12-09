import 'dart:convert';
import 'dart:io' show File;
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;

/// The bytes of a picture saved by the app: a file path on the phone, or a data: URL on the web.
Future<Uint8List?> readPhotoBytes(String ref) async {
  if (ref.isEmpty) return null;
  try {
    if (ref.startsWith('data:')) {
      final i = ref.indexOf(',');
      if (i < 0) return null;
      return base64Decode(ref.substring(i + 1));
    }
    if (kIsWeb) return null;
    final f = File(ref);
    if (!await f.exists()) return null;
    return await f.readAsBytes();
  } catch (_) {
    return null;
  }
}
