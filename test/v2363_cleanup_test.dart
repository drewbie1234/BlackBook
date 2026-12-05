import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/media_cleanup.dart';
import 'package:fix_it/storage_scan.dart';
import 'package:fix_it/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final old = DateTime(2026, 10, 1), now = DateTime(2026, 10, 16, 12);
  late List<String> deleted;
  setUp(() {
    deleted = [];
    AppDb.i.halt();
    cleanupDelete = (p) async => deleted.add(p);
  });

  test('only old, unreferenced, non-vault files in the media folder are offered and deleted', () async {
    SharedPreferences.setMockInitialValues({'fixit_docs_v1': '[{"path":"/d/media/kept_pref.jpg"}]'});
    cleanupFiles = () async => [
          StoredFile('/d/media/orphan.jpg', 100, old),
          StoredFile('/d/media/kept_pref.jpg', 100, old),
          StoredFile('/d/media/new.jpg', 100, now.subtract(const Duration(hours: 2))),
          StoredFile('/d/media/secret.enc', 100, old),
          StoredFile('/d/docs/manual.pdf', 100, old),
          StoredFile('/t/media/tmp.jpg', 100, old, cache: true),
        ];
    final found = await findUnusedMedia(now: now);
    expect(found.map((f) => f.name), ['orphan.jpg']);
    // A file that becomes referenced between preview and confirm is kept.
    SharedPreferences.setMockInitialValues({'x': 'orphan.jpg'});
    expect(await deleteUnusedMedia(found), 0);
    expect(deleted, isEmpty);
    SharedPreferences.setMockInitialValues({});
    expect(await deleteUnusedMedia(found), 100);
    expect(deleted, ['/d/media/orphan.jpg']);
  });

  test('the database counts as a reference', () async {
    SharedPreferences.setMockInitialValues({});
    cleanupFiles = () async => [StoredFile('${Directory.systemTemp.path}/media/zz_unique_name.jpg', 1, old)];
    expect(await findUnusedMedia(now: now), hasLength(1));
  });
}
