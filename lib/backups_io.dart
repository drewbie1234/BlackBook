import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'bundle_io.dart';

Future<Directory> _dir() async {
  final d = Directory('${(await getApplicationDocumentsDirectory()).path}/backups');
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}

/// Files: `<id>.fixit` + `<id>.json` (metadata).
Future<List<(String, String)>> listMeta() async {
  final d = await _dir();
  final out = <(String, String)>[];
  for (final f in d.listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
    out.add((f.uri.pathSegments.last.replaceAll('.json', ''), await f.readAsString()));
  }
  return out;
}

Future<void> writeBackup(String id, Uint8List bytes, String meta) async {
  final d = await _dir();
  final tmp = File('${d.path}/$id.fixit.tmp');
  await tmp.writeAsBytes(bytes, flush: true);
  await tmp.rename('${d.path}/$id.fixit');
  await File('${d.path}/$id.json').writeAsString(meta, flush: true);
}

Future<Uint8List?> readBackup(String id) async {
  final f = File('${(await _dir()).path}/$id.fixit');
  return await f.exists() ? f.readAsBytes() : null;
}

Future<void> deleteBackup(String id) async {
  final d = await _dir();
  for (final e in ['fixit', 'json']) {
    final f = File('${d.path}/$id.$e');
    if (await f.exists()) await f.delete();
  }
}


Future<void> writeBackupFile(String id, File src, String meta) async {
  final d = await _dir();
  final tmp = File('${d.path}/$id.fixit.tmp');
  if (await tmp.exists()) await tmp.delete();
  await copyFileStreamed(src, tmp);
  final dest = File('${d.path}/$id.fixit');
  if (await dest.exists()) await dest.delete();
  await tmp.rename(dest.path);
  await File('${d.path}/$id.json').writeAsString(meta, flush: true);
}

Future<File?> backupFile(String id) async {
  final f = File('${(await _dir()).path}/$id.fixit');
  return await f.exists() ? f : null;
}
