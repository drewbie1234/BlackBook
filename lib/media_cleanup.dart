// v2.36.3: find and remove media files that no saved item points to any more.
// Deleting an item only unlinks its media (a repeated job may share the file), so leftovers build up.
// Safe by design: only plain files in the app's own media folder, never encrypted vault files,
// never files from the last 24 hours (an edit may not be saved yet), and every file is re-checked just before it goes.
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';
import 'storage_scan.dart';
import 'store.dart';
import 'vault.dart' show VaultStore;
import 'media_io.dart' if (dart.library.js_interop) 'media_io_web.dart' as mio;

@visibleForTesting
Future<List<StoredFile>> Function() cleanupFiles = () async => (await scanStorage()).files;
@visibleForTesting
Future<void> Function(String path) cleanupDelete = mio.deleteFile;

const cleanupMinAge = Duration(hours: 24);

/// Every saved reference, as one block of text (database, every store's preferences).
Future<String> _references() async {
  final b = StringBuffer(await AppDb.i.mediaCleanupReferences());
  final v = VaultStore.i;
  if (v.unlocked) b.write(jsonEncode([for (final e in v.entries) e.toJson()]));
  final p = await SharedPreferences.getInstance();
  for (final k in p.getKeys()) {
    final v = p.get(k);
    if (v is String) b.write(v);
    if (v is List) b.write(v.join('\n'));
  }
  return b.toString();
}

bool _candidate(StoredFile f, DateTime now) {
  final p = f.path.replaceAll('\\', '/');
  return !f.cache && p.contains('/media/') && !f.vault && now.difference(f.modified) >= cleanupMinAge;
}

/// Files in the media folder that nothing refers to. Nothing is deleted here.
Future<List<StoredFile>> findUnusedMedia({DateTime? now}) async {
  if (kIsWeb) return [];
  final t = now ?? DateTime.now();
  final refs = await _references();
  return [for (final f in await cleanupFiles()) if (_candidate(f, t) && !refs.contains(f.name)) f];
}

/// Deletes the previewed files, re-checking each one against the current references. Returns bytes freed.
Future<int> deleteUnusedMedia(List<StoredFile> files) async {
  var n = 0;
  for (final f in files) {
    if (!_candidate(f, DateTime.now())) continue;
    final refs = await _references();
    if (refs.contains(f.name)) continue;
    try { await cleanupDelete(f.path); n += f.size; } catch (_) {}
  }
  return n;
}
