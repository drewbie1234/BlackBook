import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/add_content.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/emu_store.dart';
import 'package:fix_it/parts.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/store.dart';
import 'package:fix_it/tree.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/vault.dart';

Future<Map<String, Object?>> preferences() async {
  final p = await SharedPreferences.getInstance();
  return {for (final k in p.getKeys()) k: p.get(k)};
}

Future<String> records() async {
  final db = (await AppDb.i.snapshot())..remove('savedAt');
  return jsonEncode({
    'db': db, 'assets': [for (final a in assets) a.toJson()],
    'docs': [for (final d in DocStore.i.docs) d.toJson()],
    'projects': [for (final p in ProjectStore.i.projects) p.toJson()],
    'groups': [for (final g in TreeStore.i.groups) g.toJson()],
    'arcade': EmuStore.i.toJson(),
  });
}

Bundle incoming({List<Map<String, dynamic>> docs = const [], Map<String, Uint8List> media = const {}, Map<String, dynamic> extra = const {}}) => Bundle({
  'format': 'fixit', 'kind': 'full', 'title': 'Incoming',
  'assets': [{'id': 'USR-new', 'name': 'New machine'}],
  'jobs': [{'id': 'J-new', 'title': 'New job', 'steps': []}],
  'parts': [], 'docs': docs, 'groups': [], 'projects': [], ...extra,
}, media);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  var writeCount = 0;
  final originalRoot = EmuStore.root;
  final originalRemove = ShareIO.remove;
  final originalReadAsset = ShareIO.readAsset;
  String profile = 'Original';

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('blackbook-restore-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir.path);
    SharedPreferences.setMockInitialValues({'untouched': 'keep'});
    FlutterSecureStorage.setMockInitialValues({});
    AppDb.i.halt();
    VaultStore.i.lock();
    EmuStore.root = () async => Directory('${dir.path}/emu');
    EmuStore.i.roms.clear();
    assets..clear()..add(Asset('USR-old', 'Original machine', 'Maker', 'Control', 'Area', ''));
    TreeStore.i.userAssets..clear()..add(assets.single);
    TreeStore.i.groups..clear()..add(Group('old-group', 'Original group', null));
    TreeStore.i.assetGroup..clear()..['USR-old'] = 'old-group';
    TreeStore.i.edits.clear(); TreeStore.i.deleted.clear();
    jobs..clear()..add(Job('J-old', 'USR-old', 'Original job', '', '', [JobStep('Keep this step')]));
    PartsStore.i.parts.clear(); hubs.clear();
    sops.clear(); sopLinks.clear(); deletedSops.clear(); sopsMigrated = true;
    Trash.i.items.clear();
    DocStore.i.docs.clear(); ProjectStore.i.projects.clear();
    profile = 'Original';
    profileRef = () => {'name': profile};
    restoreProfile = (j) async {
      profile = j['name'];
      await (await SharedPreferences.getInstance()).setString('profile-test', profile);
    };
    writeCount = 0;
    ShareIO.write = (bytes, ext) async {
      final f = File('${dir.path}/import-${writeCount++}.$ext');
      await f.writeAsBytes(bytes);
      return f.path;
    };
    ShareIO.remove = (path) async { final f = File(path); if (await f.exists()) await f.delete(); };
    await TreeStore.i.save(); await DocStore.i.save(); await ProjectStore.i.save();
  });

  tearDown(() async {
    AppDb.i.halt(); VaultStore.i.lock();
    ShareIO.write = (_, _) async => null;
    ShareIO.remove = originalRemove;
    ShareIO.readAsset = originalReadAsset;
    EmuStore.root = originalRoot;
    profileRef = () => {}; restoreProfile = (_) async {};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
    await dir.delete(recursive: true);
  });

  test('v2.36.3: a missing attachment is skipped and counted; the rest restores', () async {
    final r = await applyBundle(incoming(docs: [{'title': 'Missing manual', 'm': 'media/missing.pdf'}], extra: {'inbox': [{'m': 'media/gone.jpg'}]}));
    expect(r.counts['missing attachments skipped'], 2);
    expect('$r', contains('2 missing attachments skipped'));
    expect(jobs.map((j) => j.title), contains('New job'));
    expect(assets.map((a) => a.id), contains('USR-new'));
    expect(writeCount, 0);
  });

  test('v2.36.3: importing the same pre-v2.36 file twice converts each SOP once', () async {
    Bundle legacy() => Bundle({'format': 'fixit', 'kind': 'sop', 'title': 'Old SOPs', 'sops': {'Belt change': Sop('Belt change', steps: [sopStep('Slacken tensioner')]).toJson()}}, const {});
    await applyBundle(legacy());
    await applyBundle(legacy());
    expect(jobs.where((j) => j.title == 'Belt change'), hasLength(1));
    expect(jobs.firstWhere((j) => j.title == 'Belt change').fromSop, 'Belt change');
    // An unrelated job with the same name doesn't stop a conversion
    jobs.removeWhere((j) => j.title == 'Belt change');
    jobs.add(Job('J-same', '', 'Belt change', '', '', [JobStep('Unrelated')], status: 'new'));
    await applyBundle(legacy());
    expect(jobs.where((j) => j.title == 'Belt change'), hasLength(2));
  });

  test('a staging write failure cleans created media and preserves current records', () async {
    final before = await records(), prefs = await preferences();
    ShareIO.write = (bytes, ext) async {
      if (writeCount++ == 1) throw const FileSystemException('Disk full');
      final f = File('${dir.path}/first.jpg'); await f.writeAsBytes(bytes); return f.path;
    };
    final b = incoming(extra: {'inbox': [{'m': 'media/1.jpg'}, {'m': 'media/2.jpg'}]}, media: {'media/1.jpg': Uint8List(1), 'media/2.jpg': Uint8List(2)});
    await expectLater(applyBundle(b), throwsA(isA<FileSystemException>()));
    expect(await records(), before);
    expect(await preferences(), prefs);
    expect(File('${dir.path}/first.jpg').existsSync(), isFalse);
  });

  test('a malformed record after replacement starts rolls memory back exactly', () async {
    sops['Legacy procedure'] = Sop('Legacy procedure', steps: [sopStep('Keep this procedure step')], info: [
      ContentItem(ContentKind.text, text: 'Keep this procedure information'),
      ContentItem(ContentKind.photo, photo: Photo(bytes: Uint8List.fromList([4, 5, 6]))),
    ]);
    sopLinks['Legacy procedure'] = {'USR-old'};
    sopsMigrated = false;
    // Rollback must preserve old state without running startup migration or pruning.
    Trash.i.items.add(TrashItem(DateTime.now().subtract(const Duration(days: 365)),
        job: Job('J-deleted', 'USR-old', 'Expired deleted job', '', '', [])));
    final before = await records(), prefs = await preferences();
    final b = incoming(extra: {'jobs': [{'id': 'J-bad', 'title': 'Bad', 'steps': [{'parts': {'P': 'not-a-number'}}]}]});
    await expectLater(applyBundle(b), throwsA(anything));
    expect(await records(), before);
    expect(await preferences(), prefs);
    expect(sops['Legacy procedure']!.info.first.text, 'Keep this procedure information');
    expect(sops['Legacy procedure']!.info.last.photo!.bytes, [4, 5, 6]);
    expect(sopLinks['Legacy procedure'], {'USR-old'});
    expect(sopsMigrated, isFalse);
    expect(jobs.map((j) => j.id), ['J-old']);
    expect(Trash.i.items.single.job!.id, 'J-deleted');
  });

  test('a late commit failure rolls back preferences and overwritten arcade saves', () async {
    EmuStore.i.roms.add(Rom.fromJson({'id': 'old-game', 'name': 'Game', 'core': 'mgba', 'system': 'gba', 'ext': 'gba', 'bytes': 1, 'added': DateTime.now().toIso8601String()}));
    final savePath = await EmuStore.i.sramPath(EmuStore.i.roms.single);
    await File(savePath).writeAsBytes([9, 8, 7]);
    final before = await records(), prefs = await preferences();
    restoreProfile = (j) async {
      if (j['name'] == 'Fail commit') throw StateError('Injected profile persistence failure');
      profile = j['name'];
    };
    final b = incoming(extra: {
      'profile': {'name': 'Fail commit'},
      'arcade': {'roms': [], 'saves': [{'rom': 'old-game', 'kind': 'sav', 'file': 'save'}]},
    }, media: {'save': Uint8List.fromList([1, 2, 3])});
    await expectLater(applyBundle(b), throwsStateError);
    expect(await records(), before);
    expect(await preferences(), prefs);
    expect(await File(savePath).readAsBytes(), [9, 8, 7]);
    expect(dir.listSync(recursive: true).whereType<File>().where((f) => f.path.contains('.before-') || f.path.contains('.import-')), isEmpty);
  });

  test('a successful restore commits the staged media and persists records', () async {
    final b = incoming(extra: {'inbox': [{'m': 'media/new.jpg'}]}, media: {'media/new.jpg': Uint8List.fromList([3, 2, 1])});
    await applyBundle(b);
    expect(jobs.single.id, 'J-new');
    expect(assets.single.id, 'USR-new');
    expect((await preferences())['fixit_tree_v2'], contains('USR-new'));
    expect(File('${dir.path}/import-0.jpg').existsSync(), isTrue);
  });

  test('full backups accept team member and gamer metadata named m', () async {
    final b = incoming(extra: {'team': {
      'self': 'member-1', 'team': 'team-1', 'name': 'Crew', 'key': base64Encode(Uint8List(32)),
      'members': [{'id': 'member-1', 'name': 'Pat', 'g': {'m': 'Luigi'}}],
      'scores': [{'id': 'score-1', 'm': 'member-1', 'k': 'wins', 'v': 1, 'at': 1, 'u': 1}],
    }});
    await applyBundle(b);
    expect(jobs.single.id, 'J-new');
  });

  test('a failed docs-only import preserves unrelated concurrent team and preference changes', () async {
    final originalJob = jobs.single;
    final originalDoc = DocRec.fromJson({'id': 'D-old', 'title': 'Original document', 'type': 'pdf', 'size': 1, 'date': DateTime.now().toIso8601String(), 'path': 'asset:original.pdf'});
    DocStore.i.docs.add(originalDoc);
    await DocStore.i.save();
    ShareIO.readAsset = (_) async {
      // Simulate an unrelated peer update after the import snapshot was taken.
      TeamStore.i.teamName = 'Concurrent team update';
      await TeamStore.i.save(strict: true);
      final p = await SharedPreferences.getInstance();
      await p.setString('untouched', 'changed concurrently');
      await p.setString('unrelated-new-key', 'new concurrent value');
      throw StateError('Injected document resolution failure');
    };
    final b = Bundle({
      'format': 'fixit', 'kind': 'section', 'title': 'Documents',
      'manifest': {'scope': 'section', 'section': 'docs'},
      'docs': [{'id': 'D-new', 'title': 'Incoming', 'path': 'asset:unavailable.pdf'}],
    }, {});
    await expectLater(applyBundle(b, replace: true), throwsStateError);
    expect(DocStore.i.docs.single.title, originalDoc.title);
    expect(identical(jobs.single, originalJob), isTrue, reason: 'Unrelated in-memory stores are not rebuilt');
    expect(TeamStore.i.teamName, 'Concurrent team update');
    final p = await preferences();
    expect(p['bb_team_v220'], contains('Concurrent team update'));
    expect(p['untouched'], 'changed concurrently');
    expect(p['unrelated-new-key'], 'new concurrent value');
  });
}
