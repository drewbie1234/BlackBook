import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final originalSeal = ShareIO.sealVault;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await VaultStore.i.load();
    await VaultStore.i.create('2468');
  });
  tearDown(() {
    VaultStore.i.lock();
    ShareIO.write = (_, _) async => null;
    ShareIO.sealVault = originalSeal;
  });

  testWidgets('locking the vault hides edit fields and requires unlock to reveal them', (t) async {
    await t.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final entry = VaultEntry(id: 'V-edit', title: 'PLC', user: 'engineer', pass: 'secret-credential');
    await VaultStore.i.save(entry);
    await t.pumpWidget(MaterialApp(home: VaultForm(entry: entry)));
    expect(find.byKey(const Key('vf_pass')), findsOneWidget);

    await VaultStore.i.setTimeout(1);
    await t.pump(const Duration(seconds: 2));
    await t.pump();
    expect(find.byKey(const Key('vf_pass')), findsNothing);
    expect(find.byKey(const Key('vf_save')), findsNothing);
    expect(find.byTooltip('Show'), findsNothing);
    expect(find.byKey(const Key('vault_unlock')), findsOneWidget);

    expect(await t.runAsync(() => VaultStore.i.unlockPin('2468')), isNull);
    await t.pump();
    expect(find.byKey(const Key('vf_pass')), findsOneWidget);
    await t.enterText(find.byKey(const Key('vf_title')), 'Edited PLC');
    await t.tap(find.byKey(const Key('vf_save')));
    await t.pumpAndSettle();
    expect(VaultStore.i.entries.where((x) => x.id == entry.id), hasLength(1));
    expect(VaultStore.i.entries.single.title, 'Edited PLC');
    VaultStore.i.lock();
    await t.pumpWidget(const SizedBox.shrink());
  });

  test('restoring vault photos and photo groups never writes plaintext media', () async {
    final writes = <String>[];
    ShareIO.write = (bytes, ext) async { writes.add(ext); return '/media/import.$ext'; };
    final bytes = Uint8List.fromList([1, 2, 3, 4]);
    final bundle = Bundle({
      'format': 'fixit', 'kind': 'vault', 'title': 'Vault photos',
      'vault': [{
        'id': 'V-photo', 'title': 'PLC', 'content': [
          {'k': 'photo', 'ph': {'m': 'media/photo.jpg'}},
          {'k': 'group', 'ps': [{'m': 'media/photo.jpg'}]},
        ],
      }],
    }, {'media/photo.jpg': bytes});

    await applyBundle(bundle);
    expect(writes, isEmpty);
    VaultStore.i.lock();
    expect(await VaultStore.i.unlockPin('2468'), isNull);
    final entry = VaultStore.i.entries.single;
    expect(entry.content.first.photo!.bytes, bytes);
    expect(entry.content.last.photos.single.bytes, bytes);
  });

  test('a vault lock during import aborts and preserves the existing encrypted logins', () async {
    await VaultStore.i.save(VaultEntry(id: 'V-original', title: 'Original', pass: 'keep-secret'));
    ShareIO.write = (_, _) async => '/media/import.enc';
    ShareIO.sealVault = (bytes) async {
      final encrypted = await originalSeal(bytes);
      VaultStore.i.lock(); // For example, a resume after the background timeout.
      return encrypted;
    };
    final bundle = Bundle({
      'format': 'fixit', 'kind': 'vault', 'title': 'Incoming',
      'vault': [{'id': 'V-incoming', 'title': 'Incoming', 'content': [{'k': 'video', 'v': {'m': 'media/clip.mp4'}}]}],
    }, {'media/clip.mp4': Uint8List.fromList([1, 2, 3])});
    await expectLater(applyBundle(bundle), throwsStateError);
    expect(VaultStore.i.unlocked, isFalse);
    expect(await VaultStore.i.unlockPin('2468'), isNull);
    expect(VaultStore.i.entries.single.id, 'V-original');
    expect(VaultStore.i.entries.single.pass, 'keep-secret');
  });
}
