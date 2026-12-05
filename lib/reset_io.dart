import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Deletes everything inside the app's documents, support and cache folders (store, media, documents, temp files).
Future<void> wipeAppFiles() async {
  for (final get in [getApplicationDocumentsDirectory, getApplicationSupportDirectory, getTemporaryDirectory]) {
    try {
      final d = await get();
      if (!await d.exists()) continue;
      for (final e in d.listSync()) {
        try { await e.delete(recursive: true); } catch (_) {}
      }
    } catch (_) {}
  }
}

/// Cold restart of the app process (Android). Falls back to doing nothing elsewhere.
Future<void> restartApp() async {
  try { await const MethodChannel('fixit/downloads').invokeMethod('restart'); } catch (_) {}
}
