import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/reset.dart';
import 'package:fix_it/startup.dart';
import 'package:fix_it/store.dart';
import 'package:fix_it/store_io.dart' as io;
import 'package:fix_it/tree.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() {
    AppDb.i.halt();
    wipeMemory();
    sopsMigrated = true;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('blackbook_startup_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir.path);
    io.resetDbKeyCache();
  });

  tearDown(() async {
    AppDb.i.halt();
    wipeMemory();
    io.resetDbKeyCache();
    await dir.delete(recursive: true);
  });

  test('real cold-start order preserves a custom machine photo on disk', () async {
    final asset = TreeStore.i.newAsset('User machine', 'Maker', null);
    asset.photo = Photo(bytes: Uint8List.fromList([1, 2, 3]), label: 'Machine plate');
    final id = asset.id;
    await TreeStore.i.save(strict: true);
    AppDb.i.loaded = true;
    await AppDb.i.save(strict: true);

    AppDb.i.halt();
    wipeMemory();
    await loadWorkStores();
    final restored = assets.singleWhere((a) => a.id == id);
    expect(restored.photo?.label, 'Machine plate');
    expect(await File(restored.photo!.path!).readAsBytes(), [1, 2, 3]);
    final saved = jsonDecode((await io.readDb())!) as Map;
    expect((saved['assetPhotos'] as Map).containsKey(id), isTrue);
  });

  test('paused saves cannot persist intermediate restore state', () async {
    AppDb.i.loaded = true;
    jobs.add(Job('kept', '', 'Before restore', '', '', []));
    await AppDb.i.save(strict: true);
    final before = await io.readDb();
    await AppDb.i.withSavesPaused(() async {
      jobs.clear();
      await AppDb.i.save();
      expect(await io.readDb(), before);
      jobs.add(Job('kept', '', 'Before restore', '', '', []));
    });
    expect(await io.readDb(), before);
    await AppDb.i.save(strict: true);
    expect((jsonDecode((await io.readDb())!)['jobs'] as List).single['id'], 'kept');
  });

  test('pause drains an in-flight write before changing live records', () async {
    final enteredWrite = Completer<void>(), releaseWrite = Completer<void>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async {
      if (!enteredWrite.isCompleted) enteredWrite.complete();
      await releaseWrite.future;
      return dir.path;
    });
    AppDb.i.loaded = true;
    jobs.add(Job('kept', '', 'Before restore', '', '', []));
    final saving = AppDb.i.save(strict: true);
    await enteredWrite.future;
    var enteredBody = false;
    final transaction = AppDb.i.withSavesPaused(() async {
      enteredBody = true;
      expect((jsonDecode((await io.readDb())!)['jobs'] as List).single['id'], 'kept');
    });
    await Future<void>.delayed(Duration.zero);
    expect(enteredBody, isFalse);
    releaseWrite.complete();
    await Future.wait([saving, transaction]);
    expect(enteredBody, isTrue);
  });

  test('strict commit surfaces write failure and pause is released after error', () async {
    AppDb.i.loaded = true;
    final obstruction = Directory('${dir.path}/fixit_db.enc.tmp')..createSync();
    await expectLater(
      AppDb.i.withSavesPaused(() => AppDb.i.save(strict: true, allowWhilePaused: true)),
      throwsA(isA<FileSystemException>()),
    );
    await obstruction.delete();
    await AppDb.i.save(strict: true);
    expect(await io.readDb(), isNotNull);
  });
}
