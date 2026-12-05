import 'package:fix_it/sop_migrate.dart';
// v2.2: full backup → Reset (Start empty) → restart → restore → restart. Every store must come back intact.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/main.dart' show quickInbox;
import 'package:fix_it/me.dart';
import 'package:fix_it/parts.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/reset.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/shift.dart';
import 'package:fix_it/store.dart';
import 'package:fix_it/tree.dart';

Future<Map<String, dynamic>> state() async {
  final db = await AppDb.i.snapshot();
  db.remove('savedAt');
  db.remove('hubs');
  db.remove('sops'); // effective SOPs compared below (demo SOPs are created lazily) // compared below as effective content (demo hubs are created lazily)
  String hubJ(String id) { final h = hubFor(id); return jsonEncode([h.sops, h.manuals, h.notes, h.links, [for (final p in h.parts) [p.name, p.qty]], [for (final p in h.photos) p.asset ?? p.bytes?.length]]); }
  return {
    'db': db,
    'assets': [for (final a in assets) a.toJson()],
    'hubs': {for (final a in assets) a.id: hubJ(a.id)},
    'sops': {for (final t in allSopTitles()) t: jsonEncode(sopFor(t).toJson())},
    'groups': [for (final g in TreeStore.i.groups) g.toJson()],
    'assetGroup': Map.of(TreeStore.i.assetGroup),
    'projects': [for (final p in ProjectStore.i.projects) p.toJson()],
    'shift': ShiftStore.i.toJson(),
    'settings': {for (final e in StoredSettings.values.entries) e.key: e.value.value, for (final e in StoredSettings.ints.entries) e.key: e.value.value},
    'me': meName.value,
    'docs': [for (final d in DocStore.i.docs) {'title': d.title, 'assets': d.assets.toList()..sort()}],
  };
}

/// Simulated app restart: in-memory stores are rebuilt from what was persisted.
Future<void> restart(Map<String, dynamic> savedDb) async {
  wipeMemory();
  await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load(), loadMe()]);
  AppDb.i.restore(AppDb.migrate(jsonDecode(jsonEncode(savedDb))));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('blackbook-full-restore-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir.path);
    FlutterSecureStorage.setMockInitialValues({});
  });
  tearDown(() async {
    AppDb.i.halt();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
    await dir.delete(recursive: true);
  });

  test('full backup → reset → restore brings back every store (deep equal)', () async {
    SharedPreferences.setMockInitialValues({});
    inboxRef = () => quickInbox;
    final dark = ValueNotifier(true), glove = ValueNotifier(false), vmax = ValueNotifier(60);
    StoredSettings.values..clear()..addAll({'dark': dark, 'glove': glove});
    StoredSettings.ints..clear()..addAll({'videoMax': vmax});
    await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load(), loadMe()]);

    // ── seed every store with NON-demo data on top of the demo ──
    final cell = TreeStore.i.add('Cell X', null);
    final lathe = TreeStore.i.newAsset('Lathe X', 'Colchester', cell.id);
    hubFor(lathe.id).notes.add('Check headstock oil weekly');
    final part = PartRec('P-X1', 'X-123', 'Drive belt XPZ', 'Optibelt', '123-456', 'Rack 4', 'Belts', source: 'Added', assets: {lathe.id}, notes: ['spare in van']);
    PartsStore.i.parts.add(part);
    final step1 = JobStep('Isolate and remove guard', photos: [Photo(bytes: Uint8List.fromList(List.generate(900, (i) => i % 256)), label: 'guard')], parts: {'P-X1': 2},
        clips: [VideoClip(asset: 'assets/demo/clip.mp4', ms: 4000, size: 1, label: 'run')], audio: [VoiceNote(asset: 'assets/demo/voice.m4a', ms: 4000, transcript: 'belt glazed')]);
    jobs.add(Job('J-X1', lathe.id, 'Replace drive belt', 'E-99', '11/10/2026', [step1, JobStep('Refit guard, test run')], notes: 'took 40 min', projectId: 'PR-X'));
    final pj = ProjectStore.i.projects.first.toJson()..['id'] = 'PR-X'..['name'] = 'Lathe X overhaul'..['jobIds'] = ['J-X1']..['assets'] = [lathe.id];
    ProjectStore.i.projects.add(Project.fromJson(pj));
    sops['Belt change X'] = Sop('Belt change X', steps: [sopStep('Isolate'), sopStep('Swap belt')]);
    sopLinks['Belt change X'] = {lathe.id};
    migrateSopsToJobs(); // v2.36: the app converts SOPs to jobs on load
    final sh = ShiftStore.i;
    sh.pattern!.name = 'Rota X';
    sh.exc['2026-11-03'] = [Exc.fromJson({...sh.exc.values.first.first.toJson(), 'kind': 'sick'})];
    sh.adj.add(Adj('2026-10-01', 7.5, 'TOIL carried over'));
    sh.allowanceDays = 27;
    sh.lieuRatio = 1.5;
    quickInbox.add(Photo(bytes: Uint8List.fromList([9, 8, 7]), label: 'inbox shot'));
    dark.value = false;
    vmax.value = 120;
    meName.value = 'Andy';

    final before = await state();
    final jobsBefore = jobs.length, stepsBefore = jobs.fold<int>(0, (a, j) => a + j.steps.length);

    // ── full backup ──
    final b = await buildBundle(ShareTarget.full());
    final file = sealBundle(b, pin: '2468');

    // ── reset: Start empty, then restart ──
    await wipeStorage(startEmpty: true);
    await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load()]);
    expect(await afterReset(), 'empty');
    final emptyDb = await AppDb.i.snapshot();
    await restart(emptyDb);
    expect(jobs, isEmpty);
    dark.value = true; vmax.value = 60; meName.value = 'Engineer 1';

    // ── restore ──
    final r = await applyBundle(openBundle(file, pin: '2468'));
    expect(r.counts['jobs'], jobsBefore);
    expect(r.counts['shift pattern'], 1);

    // ── persist and restart again: everything must survive ──
    await restart(await AppDb.i.snapshot());
    final after = await state();

    expect(jobs.length, jobsBefore);
    expect(jobs.fold<int>(0, (a, j) => a + j.steps.length), stepsBefore);
    final jx = jobs.firstWhere((j) => j.id == 'J-X1');
    expect([jx.assetId, jx.projectId, jx.steps.first.parts, jx.steps.first.photos.single.bytes!.length, jx.steps.first.audio.single.transcript], [lathe.id, 'PR-X', {'P-X1': 2}, 900, 'belt glazed']);
    expect(ShiftStore.i.pattern!.name, 'Rota X');
    expect(ShiftStore.i.adj.any((a) => a.note == 'TOIL carried over'), isTrue);
    expect(ShiftStore.i.exc['2026-11-03']!.single.kind, 'sick');
    for (final k in before.keys) {
      if (k == 'db') {
        for (final s in (before['db'] as Map).keys) {
          dynamic norm(dynamic v) => v is Map ? Map.fromEntries((v.entries.toList()..sort((a, b) => '${a.key}'.compareTo('${b.key}'))).map((e) => MapEntry('${e.key}', norm(e.value)))) : v is List ? v.map(norm).toList() : v;
          expect(jsonEncode(norm(after['db'][s])), jsonEncode(norm(before['db'][s])), reason: 'store section "$s" differs after restore');
        }
      } else {
        expect(jsonEncode(after[k]), jsonEncode(before[k]), reason: '"$k" differs after restore');
      }
    }
      final rc = {for (final x in restoreCounts()) x.$1: x.$2};
    expect(rc['Jobs'], jobs.length);
    expect(rc['Jobs'], greaterThan(0));
    expect(rc['Shift pattern'], 1);
    expect(rc['Leave register entries'], greaterThan(0));
});
}
