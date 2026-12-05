import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/add_content.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/media_cleanup.dart';
import 'package:fix_it/parts.dart';
import 'package:fix_it/storage_scan.dart';
import 'package:fix_it/store.dart';
import 'package:fix_it/store_io.dart' as native;
import 'package:fix_it/vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final originalFiles = cleanupFiles;
  final originalDelete = cleanupDelete;
  final originalInbox = inboxRef;
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('blackbook-cleanup-review-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => root.path);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    native.resetDbKeyCache();
    AppDb.i.halt();
    VaultStore.i.lock();
    assets.clear(); jobs.clear(); hubs.clear(); sops.clear(); sopLinks.clear();
    deletedSops.clear(); sopsMigrated = true;
    PartsStore.i.parts.clear(); Trash.i.items.clear(); quickGroups.clear();
    inboxRef = () => [];
    AppDb.i.loaded = true;
  });

  tearDown(() async {
    AppDb.i.halt(); VaultStore.i.lock();
    cleanupFiles = originalFiles; cleanupDelete = originalDelete; inboxRef = originalInbox;
    native.resetDbKeyCache();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
    await root.delete(recursive: true);
  });

  test('cleanup preserves a live byte-backed photo through save and reload', () async {
    final photo = Photo(bytes: Uint8List.fromList([7, 8, 9]));
    jobs.add(Job('J-review', '', 'Still active', '', '', [JobStep('Keep photo', photos: [photo])]));
    await AppDb.i.save(strict: true);
    final saved = jsonDecode((await native.readDb())!) as Map;
    final path = saved['jobs'][0]['steps'][0]['photos'][0]['p'] as String;
    final file = File(path);
    expect(await file.readAsBytes(), [7, 8, 9]);
    expect(photo.path, isNull, reason: 'The live Photo still contains bytes; its saved path is only cached privately');

    // Simulate the same app session surviving past the cleanup age threshold.
    await file.setLastModified(DateTime.now().subtract(const Duration(hours: 48)));
    cleanupFiles = () async => [StoredFile(file.path, await file.length(), await file.lastModified())];
    cleanupDelete = (path) async { await File(path).delete(); };
    final found = await findUnusedMedia();
    expect(found, isEmpty, reason: 'The current database and cached photo path are references');
    // A stale preview must be checked again before deletion too.
    expect(await deleteUnusedMedia(await cleanupFiles()), 0);
    expect(await file.exists(), isTrue);
    expect(jobs.single.steps.single.photos.single.bytes, [7, 8, 9]);

    // Autosave can safely reuse the cached path.
    await AppDb.i.save(strict: true);
    final after = jsonDecode((await native.readDb())!) as Map<String, dynamic>;
    expect(after['jobs'][0]['steps'][0]['photos'][0]['p'], path);
    expect(await file.readAsBytes(), [7, 8, 9]);
    AppDb.i.restore(after, migrateLegacy: false);
    final reloaded = jobs.single.steps.single.photos.single;
    expect(reloaded.bytes, isNull);
    expect(reloaded.path, path);
    expect(await File(reloaded.path!).readAsBytes(), [7, 8, 9]);
  });

  test('cleanup protects committed references while live changes are unsaved', () async {
    final file = File('${root.path}/media/committed.jpg');
    await file.parent.create();
    await file.writeAsBytes([1]);
    await file.setLastModified(DateTime.now().subtract(const Duration(days: 2)));
    jobs.add(Job('J-committed', '', 'Saved job', '', '', [JobStep('Photo', photos: [Photo(path: file.path)])]));
    await AppDb.i.save(strict: true);
    jobs.clear();
    cleanupFiles = () async => [StoredFile(file.path, 1, await file.lastModified())];
    expect(await findUnusedMedia(), isEmpty);
    await AppDb.i.save(strict: true);
    expect(await findUnusedMedia(), hasLength(1), reason: 'The file is unused after removal is committed');
  });

  test('cleanup rechecks references between files and still deletes true orphans', () async {
    final dir = Directory('${root.path}/media'); await dir.create();
    final first = File('${dir.path}/first.jpg'), second = File('${dir.path}/second.jpg');
    for (final file in [first, second]) {
      await file.writeAsBytes([1]);
      await file.setLastModified(DateTime.now().subtract(const Duration(days: 2)));
    }
    cleanupFiles = () async => [for (final file in [first, second]) StoredFile(file.path, 1, await file.lastModified())];
    final found = await findUnusedMedia();
    expect(found, hasLength(2));
    cleanupDelete = (path) async {
      await File(path).delete();
      // An import or another asynchronous update links the next file meanwhile.
      jobs.add(Job('J-arrived', '', 'New reference', '', '', [JobStep('Photo', photos: [Photo(path: second.path)])]));
    };
    expect(await deleteUnusedMedia(found), 1);
    expect(await first.exists(), isFalse);
    expect(await second.exists(), isTrue);
  });
}
