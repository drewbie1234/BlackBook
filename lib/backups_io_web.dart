import 'dart:typed_data';

final _files = <String, Uint8List>{};
final _meta = <String, String>{};
Future<List<(String, String)>> listMeta() async => [for (final e in _meta.entries) (e.key, e.value)];
Future<void> writeBackup(String id, Uint8List bytes, String meta) async { _files[id] = bytes; _meta[id] = meta; }
Future<Uint8List?> readBackup(String id) async => _files[id];
Future<void> deleteBackup(String id) async { _files.remove(id); _meta.remove(id); }

Future<void> writeBackupFile(String id, dynamic src, String meta) async => writeBackup(id, Uint8List(0), meta);
Future<dynamic> backupFile(String id) async => null;
