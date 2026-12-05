import 'storage_io.dart' if (dart.library.js_interop) 'storage_io_web.dart' as io;

enum StoreCat { photos, videos, voice, docs, data, backups, cache }

const catLabel = {StoreCat.photos: 'Photos', StoreCat.videos: 'Videos', StoreCat.voice: 'Voice', StoreCat.docs: 'Docs', StoreCat.data: 'Data', StoreCat.backups: 'Backups', StoreCat.cache: 'Cache'};

class StoredFile {
  final String path;
  final int size;
  final DateTime modified;
  final bool cache;
  StoredFile(this.path, this.size, this.modified, {this.cache = false});
  String get name => path.split(RegExp(r'[\\/]')).last;
  String get ext => name.contains('.') ? name.split('.').last.toLowerCase() : '';
  bool get vault => path.contains('/vault') || ext == 'enc';
  StoreCat get cat => catOf(path, cache: cache);
}

StoreCat catOf(String path, {bool cache = false}) {
  if (cache) return StoreCat.cache;
  final p = path.replaceAll('\\', '/');
  // Backup files themselves; their small .json metadata counts as app data.
  if (p.contains('/backups/') && RegExp(r'\.(blackbook|fettle|fixit)$').hasMatch(p.toLowerCase())) return StoreCat.backups;
  final e = p.contains('.') ? p.split('.').last.toLowerCase() : '';
  if (const {'jpg', 'jpeg', 'png', 'webp', 'heic', 'gif'}.contains(e)) return StoreCat.photos;
  if (const {'mp4', 'mov', '3gp', 'webm', 'mkv'}.contains(e)) return StoreCat.videos;
  if (const {'m4a', 'aac', 'wav', 'ogg', 'mp3', 'opus'}.contains(e)) return StoreCat.voice;
  if (const {'pdf', 'doc', 'docx', 'xls', 'xlsx', 'txt', 'csv', 'rtf', 'odt'}.contains(e)) return StoreCat.docs;
  return StoreCat.data;
}

class StorageReport {
  final List<StoredFile> files;
  StorageReport(this.files);
  Map<StoreCat, int> get bytes { final m = {for (final c in StoreCat.values) c: 0}; for (final f in files) { m[f.cat] = m[f.cat]! + f.size; } return m; }
  Map<StoreCat, int> get counts { final m = {for (final c in StoreCat.values) c: 0}; for (final f in files) { m[f.cat] = m[f.cat]! + 1; } return m; }
  int get total => files.fold(0, (a, f) => a + f.size);
  List<StoredFile> largest([int n = 10]) => ([...files.where((f) => f.cat != StoreCat.cache)]..sort((a, b) => b.size.compareTo(a.size))).take(n).toList();
}

Future<StorageReport> scanStorage() async => StorageReport(await io.scanFiles());
Future<int> clearCache() => io.clearCache();

enum BackupHealth { good, stale, never }
BackupHealth backupHealth(DateTime? last, [DateTime? now]) {
  if (last == null) return BackupHealth.never;
  return (now ?? DateTime.now()).difference(last).inDays >= 30 ? BackupHealth.stale : BackupHealth.good;
}


/// One formatter for every size on every screen (Me, Storage, Backups, share sheet, import).
String fmtBytes(int b) => b >= 1073741824 ? '${(b / 1073741824).toStringAsFixed(2)} GB' : b >= 1048576 ? '${(b / 1048576).toStringAsFixed(1)} MB' : b >= 1024 ? '${(b / 1024).toStringAsFixed(0)} KB' : '$b B';
