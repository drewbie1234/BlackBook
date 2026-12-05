// v2.10: main database encrypted at rest + safe migration from the old plaintext file.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/store_io.dart' as io;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('fixit_enc');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (c) async => dir.path);
    FlutterSecureStorage.setMockInitialValues({});
    io.resetDbKeyCache();
  });

  test('legacy plaintext DB is migrated: read once, written encrypted, verified, plaintext removed, no data lost', () async {
    final legacy = jsonEncode({'v': 7, 'jobs': [{'id': 'J-0142', 'title': 'Replace ceramic guide — Łódź ✓'}]});
    File('${dir.path}/fixit_db.json').writeAsStringSync(legacy);
    File('${dir.path}/fixit_db.json.bak').writeAsStringSync(legacy);
    expect(await io.readDb(), legacy, reason: 'old file still opens');
    await io.writeDb(legacy);
    expect(File('${dir.path}/fixit_db.json').existsSync(), isFalse);
    expect(File('${dir.path}/fixit_db.json.bak').existsSync(), isFalse);
    final raw = File('${dir.path}/fixit_db.enc').readAsBytesSync();
    expect(ascii.decode(raw.sublist(0, 5)), 'FXDB1');
    expect(latin1.decode(raw).contains('J-0142'), isFalse, reason: 'nothing readable on disk');
    io.resetDbKeyCache(); // "restart": key comes back from secure storage
    expect(await io.readDb(), legacy);
  });

  test('every save keeps an encrypted .bak; a damaged main file falls back to it', () async {
    await io.writeDb('{"n":1}');
    await io.writeDb('{"n":2}');
    expect(File('${dir.path}/fixit_db.enc.bak').existsSync(), isTrue);
    File('${dir.path}/fixit_db.enc').writeAsBytesSync([1, 2, 3, 4, 5, 6, 7, 8]);
    expect(await io.readDb(), '{"n":1}');
  });

  test('if the key is lost, unreadable files are moved aside, never overwritten', () async {
    await io.writeDb('{"n":1}');
    FlutterSecureStorage.setMockInitialValues({});
    io.resetDbKeyCache();
    expect(await io.readDb(), isNull);
    expect(dir.listSync().map((f) => f.path.split('/').last).where((n) => n.contains('unreadable')), isNotEmpty);
  });
}
