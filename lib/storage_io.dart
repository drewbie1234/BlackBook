import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'storage_scan.dart';

/// Walks the app's own folders and returns every file (real sizes, nothing estimated).
Future<List<StoredFile>> scanFiles() async {
  final out = <StoredFile>[];
  Future<void> walk(Directory d, {bool cache = false}) async {
    if (!await d.exists()) return;
    await for (final e in d.list(recursive: true, followLinks: false)) {
      if (e is File) {
        try { out.add(StoredFile(e.path, await e.length(), (await e.lastModified()), cache: cache)); } catch (_) {}
      }
    }
  }
  await walk(await getApplicationDocumentsDirectory());
  try { await walk(await getApplicationSupportDirectory()); } catch (_) {}
  await walk(await getTemporaryDirectory(), cache: true);
  return out;
}

Future<int> clearCache() async {
  final d = await getTemporaryDirectory();
  var n = 0;
  if (!await d.exists()) return 0;
  await for (final e in d.list(followLinks: false)) {
    try {
      if (e is File) { n += await e.length(); await e.delete(); }
      else if (e is Directory) {
        await for (final f in e.list(recursive: true)) { if (f is File) n += await f.length(); }
        await e.delete(recursive: true);
      }
    } catch (_) {}
  }
  return n;
}
