// Native storage: one JSON document in the app documents folder, encrypted at rest (v2.10) and written atomically.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'vault_crypto.dart' as vc;

const bool storeHasFiles = true;
Directory? _dir;
Future<Directory> _root() async => _dir ??= await getApplicationDocumentsDirectory();

// v2.10: the database is encrypted at rest. AES-256-GCM with a random 32-byte key kept in flutter_secure_storage
// (Android Keystore-backed). File: "FXDB1" + iv‖ciphertext‖tag. Old plaintext fixit_db.json files are read once,
// re-written encrypted, verified by reading back, and only then deleted. Media files stay as they are (vault media is
// encrypted separately).
const dbMagic = 'FXDB1';
const _kDbKey = 'fixit_db_key_v1';
const _sec = FlutterSecureStorage();
Uint8List? _key;

Future<Uint8List> dbKey() async {
  if (_key != null) return _key!;
  final s = await _sec.read(key: _kDbKey);
  if (s != null) return _key = base64Decode(s);
  final k = vc.randomBytes(32);
  await _sec.write(key: _kDbKey, value: base64Encode(k));
  return _key = k;
}

/// Test hook: forget the cached key and folder (simulates a restart).
void resetDbKeyCache() { _key = null; _dir = null; }

Future<String?> _readEnc(File f) async {
  final b = await f.readAsBytes();
  if (b.length < 6 || ascii.decode(b.sublist(0, 5), allowInvalid: true) != dbMagic) return null;
  final s = utf8.decode(vc.openBytes(await dbKey(), Uint8List.sublistView(b, 5)));
  return s.trim().isEmpty ? null : s;
}

Future<String?> readDb() async {
  final d = await _root();
  for (final n in ['fixit_db.enc', 'fixit_db.enc.bak']) {
    final f = File('${d.path}/$n');
    if (await f.exists()) {
      try {
        final s = await _readEnc(f);
        if (s != null) return s;
      } catch (_) {} // damaged / key gone: try the backup, then the legacy file
    }
  }
  // Neither encrypted copy opens: move them aside (never overwrite data we could not read) before falling back.
  for (final n in ['fixit_db.enc', 'fixit_db.enc.bak']) {
    final f = File('${d.path}/$n');
    if (await f.exists()) await f.rename('${f.path}.unreadable-${DateTime.now().millisecondsSinceEpoch}');
  }
  for (final n in ['fixit_db.json', 'fixit_db.json.bak']) { // pre-v2.10 plaintext: migrated on the next save
    final f = File('${d.path}/$n');
    if (await f.exists()) {
      final s = await f.readAsString();
      if (s.trim().isNotEmpty) return s;
    }
  }
  return null;
}

/// Encrypt, write to a temp file, keep the previous copy as .bak, then rename (atomic on the same file system).
Future<void> writeDb(String json) async {
  final d = await _root();
  final f = File('${d.path}/fixit_db.enc'), tmp = File('${d.path}/fixit_db.enc.tmp');
  final sealed = Uint8List.fromList([...ascii.encode(dbMagic), ...vc.sealBytes(await dbKey(), Uint8List.fromList(utf8.encode(json)))]);
  await tmp.writeAsBytes(sealed, flush: true);
  if (await f.exists()) await f.copy('${d.path}/fixit_db.enc.bak');
  await tmp.rename(f.path);
  // migration: delete the old plaintext copies only once the encrypted file reads back correctly
  final legacy = [File('${d.path}/fixit_db.json'), File('${d.path}/fixit_db.json.bak')];
  if (legacy.any((l) => l.existsSync()) && await _readEnc(f) == json) {
    for (final l in legacy) { if (l.existsSync()) l.deleteSync(); }
  }
}

/// v2.36: a one-time, encrypted copy of the whole database before a big data change (e.g. SOPs → jobs).
Future<void> keepDbCopy(String name, String json) async {
  final d = await _root();
  await File('${d.path}/fixit_db.$name.enc').writeAsBytes([...ascii.encode(dbMagic), ...vc.sealBytes(await dbKey(), Uint8List.fromList(utf8.encode(json)))], flush: true);
}

final _rng = Random();
Future<String> saveMedia(Uint8List bytes, String ext) async {
  final d = Directory('${(await _root()).path}/media');
  if (!await d.exists()) await d.create(recursive: true);
  final f = File('${d.path}/${DateTime.now().microsecondsSinceEpoch}_${_rng.nextInt(1 << 20)}.$ext');
  await f.writeAsBytes(bytes, flush: true);
  return f.path;
}

Future<int> mediaBytes() async {
  final d = Directory('${(await _root()).path}/media');
  if (!await d.exists()) return 0;
  var n = 0;
  await for (final e in d.list()) {
    if (e is File) n += await e.length();
  }
  return n;
}
