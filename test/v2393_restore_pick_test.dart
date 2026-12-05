// v2.39.3: selective restore. Each Contents row on the Import screen is a tick box; only ticked categories are restored; steps go with
// their jobs, machines with their groups, media with what holds it; everything ticked is the old full restore; the buttons never wrap.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/app_log.dart';
import 'package:fix_it/bundle_io.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/ds.dart';
import 'package:fix_it/emu_store.dart';
import 'package:fix_it/main.dart' show quickInbox;
import 'package:fix_it/me.dart';
import 'package:fix_it/parts.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/restore_pick.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/share_ui.dart';
import 'package:fix_it/shift.dart';
import 'package:fix_it/store.dart';
import 'package:fix_it/tree.dart';
import 'package:fix_it/vault.dart';
import 'package:fix_it/video_io.dart' as vio;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Rom rom;
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('bb2393');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir.path);
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    ShareIO.read = (p) async { try { return await vio.readBytes(p); } catch (_) { return null; } };
    ShareIO.sizeOf = (p) async { try { return await vio.sizeOf(p); } catch (_) { return 0; } };
    ShareIO.write = (b, ext) async => vio.writeBytes(b, ext);
    ShareIO.writeFile = (src, ext) async => vio.writeFromFile(src, ext);
    diskFreeHook = null;
    AppLog.file = () async => File('${dir.path}/app_debug.log');
    inboxRef = () => quickInbox;
    await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load(), loadMe()]);
    EmuStore.root = () async => Directory('${dir.path}/emu')..createSync(recursive: true);
    rom = Rom(id: 'abcd1234abcd1234', name: 'Game', core: 'mgba', system: 'gba', ext: 'gba', bytes: 100, added: DateTime.now());
    EmuStore.i.roms..clear()..add(rom);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
  });

  Future<void> tapKey(WidgetTester t, Key k) async {
    await t.ensureVisible(find.byKey(k));
    await t.pump();
    await t.tap(find.byKey(k));
    await t.pump();
  }

  void wipe() {
    jobs.clear(); PartsStore.i.parts.clear(); ProjectStore.i.projects.clear();
    TreeStore.i.groups.clear(); TreeStore.i.assetGroup.clear();
    assets.removeWhere((a) => a.id.startsWith('USR')); TreeStore.i.userAssets.clear();
  }
  Future<void> seed(String who) async {
    wipe();
    final local = who == 'phone';
    final g = Group(local ? 'G2' : 'G1', local ? 'Local cell' : 'Cell 1', null);
    TreeStore.i.groups.add(g);
    final m = Asset(local ? 'USR-LOCAL' : 'USR-A', local ? 'Local press' : 'Press A', '—', '—', '', '');
    assets.add(m); TreeStore.i.userAssets.add(m); TreeStore.i.assetGroup[m.id] = g.id;
    if (local) {
      jobs.add(Job('JL', 'USR-LOCAL', 'Local job', '—', '', [JobStep('local step')]));
    } else {
      final ph = File('${dir.path}/p.jpg')..writeAsBytesSync(List.generate(3000, (i) => i % 256));
      jobs.add(Job('J1', 'USR-A', 'Backed-up job', '—', '', [JobStep('step one', photos: [Photo(path: ph.path, label: 'p')]), JobStep('step two')]));
    }
    PartsStore.i.parts.add(PartRec(local ? 'PL' : 'PX1', local ? 'PN-L' : 'PN-1', local ? 'Local part' : 'Backed-up part', 'M', '', 'L', 'Cat'));
    ProjectStore.i.projects.add(Project(id: local ? 'PRL' : 'PRJ1', name: local ? 'Local project' : 'Backed-up project'));
    final sav = File(await EmuStore.i.sramPath(rom))..createSync(recursive: true)..writeAsBytesSync(List.filled(40, local ? 9 : 7));
    final st = File(await EmuStore.i.statePath(rom, 1));
    if (local) { if (st.existsSync()) st.deleteSync(); } else { st.writeAsBytesSync(List.filled(500, 5)); }
    expect(sav.existsSync(), isTrue);
  }
  /// The full backup of the "backed-up" phone, as a zip, and then the phone becomes the "local" phone.
  Future<File> backupZip() async {
    await seed('backup');
    final zip = await packBundleZip(ShareTarget.full());
    await seed('phone');
    return zip;
  }
  Future<Map<String, Object?>> snap() async {
    final sav = File(await EmuStore.i.sramPath(rom)), st = File(await EmuStore.i.statePath(rom, 1));
    return {
      // (jobs made from the file's procedures depend on this phone's own links, so only the ones this test made are compared)
      'jobs': [for (final j in jobs) if (!j.id.startsWith('J-0')) '${j.id}:${j.steps.length}:${j.steps.fold<int>(0, (a, s) => a + s.photos.length)}']..sort(),
      'parts': [for (final p in PartsStore.i.parts) p.id]..sort(),
      'projects': [for (final p in ProjectStore.i.projects) p.id]..sort(),
      'groups': [for (final g in TreeStore.i.groups) g.id]..sort(),
      'userAssets': [for (final a in assets) if (a.id.startsWith('USR')) a.id]..sort(),
      'assetGroup': {for (final e in TreeStore.i.assetGroup.entries) if (e.key.startsWith('USR')) e.key: e.value},
      'sav': sav.existsSync() ? sav.readAsBytesSync().first : null,
      'state': st.existsSync(),
    };
  }
  Future<void> restore(Bundle b) async { await applyBundleSafely(b, replace: true); await b.close(); }

  group('the categories and the rules', () {
    test('every category the file holds is a row, everything starts ticked, Select none / all work', () async {
      final b = await openBundleFile(await backupZip());
      final pick = RestorePick(b);
      expect(pick.ids, containsAll(['machines', 'groups', 'jobs', 'steps', 'photos', 'parts', 'sops', 'docs', 'projects', 'arcade_games', 'arcade_saves', 'arcade_states', 'shift', 'safety', 'crew', 'team', 'profile']));
      expect(pick.chosen, pick.ids);
      expect(pick.isAll, isTrue); expect(pick.count, pick.total);
      pick.setAll(false);
      expect(pick.isNone, isTrue);
      pick.setAll(true);
      expect(pick.isAll, isTrue);
      expect(identical(pick.result, b), isTrue, reason: 'everything ticked imports the file as it is');
      await b.close();
    });

    test('Steps go with their jobs and Machines with their groups (auto-tick with a note), and unticking the parent unticks the child', () async {
      final b = await openBundleFile(await backupZip());
      final pick = RestorePick(b)..setAll(false);
      pick.toggle('steps');
      expect(pick.on('jobs'), isTrue); expect(pick.note, contains('Jobs is ticked too'));
      pick.toggle('machines');
      expect(pick.on('groups'), isTrue); expect(pick.note, contains('Groups is ticked too'));
      pick.toggle('jobs');
      expect(pick.on('steps'), isFalse); expect(pick.note, contains('Steps is unticked too'));
      pick.toggle('groups');
      expect(pick.on('machines'), isFalse); expect(pick.note, contains('Machines is unticked too'));
      await b.close();
    });

    test('photos with nothing to hold them are skipped (and the row says so); with steps or parts ticked they are kept', () async {
      final b = await openBundleFile(await backupZip());
      final pick = RestorePick(b)..setAll(false);
      pick.toggle('photos');
      expect(pick.orphan('photos'), isTrue);
      expect(pick.effective, isEmpty); expect(pick.isNone, isTrue);
      expect(pick.note, contains('steps, parts or machines'));
      pick.toggle('parts');
      expect(pick.orphan('photos'), isFalse);
      expect(pick.effective, {'photos', 'parts'});
      await b.close();
    });
  });

  group('a partial restore changes only what is ticked', () {
    test('Jobs + Steps: the phone gets the backup\'s jobs (with steps, no photos); parts, projects, groups, machines and Arcade are untouched', () async {
      final b = await openBundleFile(await backupZip());
      final before = await snap();
      final pick = RestorePick(b)..setAll(false);
      pick.toggle('steps'); // ticks Jobs too
      await restore(pick.result);
      final after = await snap();
      expect(after['jobs'], ['J1:2:0'], reason: 'the local job was replaced by the backup\'s, steps kept, photos not ticked');
      for (final k in ['parts', 'projects', 'groups', 'userAssets', 'assetGroup', 'sav', 'state']) { expect(after[k], before[k], reason: k); }
      await b.close();
    });

    test('Jobs + Steps + Photos brings the step photo; Parts alone leaves the jobs as they are', () async {
      var b = await openBundleFile(await backupZip());
      var pick = RestorePick(b)..setAll(false);
      pick.toggle('steps'); pick.toggle('photos');
      await restore(pick.result);
      expect((await snap())['jobs'], ['J1:2:1']);
      expect(File(jobs.single.steps.first.photos.single.path!).existsSync(), isTrue);
      await seed('phone');
      b = await openBundleFile(await backupZip());
      pick = RestorePick(b)..setAll(false);
      pick.toggle('parts');
      await restore(pick.result);
      final s = await snap();
      expect(s['parts'], ['PX1']); expect(s['jobs'], ['JL:1:0']); expect(s['projects'], ['PRL']);
    });

    test('Machines (auto-ticks Groups): those two are replaced, jobs and parts stay', () async {
      final b = await openBundleFile(await backupZip());
      final pick = RestorePick(b)..setAll(false);
      pick.toggle('machines');
      await restore(pick.result);
      final s = await snap();
      expect(s['groups'], ['G1']); expect(s['userAssets'], ['USR-A']); expect(s['assetGroup'], {'USR-A': 'G1'});
      expect(s['jobs'], ['JL:1:0']); expect(s['parts'], ['PL']); expect(s['projects'], ['PRL']);
    });

    test('Arcade save states only: the state comes back, the local save and everything else stay', () async {
      final b = await openBundleFile(await backupZip());
      final pick = RestorePick(b)..setAll(false);
      pick.toggle('arcade_states');
      await restore(pick.result);
      final s = await snap();
      expect(s['state'], isTrue);
      expect(s['sav'], 9, reason: 'the phone\'s own save was not ticked');
      expect(s['jobs'], ['JL:1:0']);
    });

    test('Projects only; and a FIXIT1 (sealed, PIN) backup restores the same ticked part', () async {
      await seed('backup');
      final sealed = await sealBundleArgon(await buildBundle(ShareTarget.full()), pin: '4821');
      await seed('phone');
      final b = await openBundleAny(sealed, pin: '4821');
      expect(b.full, isTrue);
      final pick = RestorePick(b)..setAll(false);
      pick.toggle('projects');
      await restore(pick.result);
      final s = await snap();
      expect(s['projects'], ['PRJ1']); expect(s['jobs'], ['JL:1:0']); expect(s['parts'], ['PL']); expect(s['groups'], ['G2']);
    });
  });

  group('everything ticked is the old full restore', () {
    test('same result as restoring the file directly (raw zip and FIXIT1)', () async {
      final zip = await backupZip();
      final direct = await openBundleFile(zip);
      await restore(direct);
      final expected = await snap();
      await seed('phone');
      final viaPick = await openBundleFile(zip);
      final pick = RestorePick(viaPick);
      expect(pick.isAll, isTrue);
      await restore(pick.result);
      expect(await snap(), expected);
      expect(expected['jobs'], ['J1:2:1']);
      expect(expected['parts'], ['PX1']); expect(expected['groups'], ['G1']); expect(expected['userAssets'], ['USR-A']);
      // sealed
      await seed('backup');
      final sealed = await sealBundleArgon(await buildBundle(ShareTarget.full()), pin: '1234');
      await seed('phone');
      final b3 = await openBundleAny(sealed, pin: '1234');
      await restore(RestorePick(b3).result);
      expect(await snap(), expected);
    });

    test('a partial selection is not the same as the full restore (the local items survive)', () async {
      final b = await openBundleFile(await backupZip());
      final pick = RestorePick(b)..setAll(true)..toggle('parts');
      expect(pick.isAll, isFalse);
      await restore(pick.result);
      final s = await snap();
      expect(s['parts'], ['PL']); expect(s['jobs'], ['J1:2:1']);
    });
  });

  group('the Import screen', () {
    Future<Bundle> jobBundle({bool withVault = false}) async {
      await seed('backup');
      final vaultEntry = VaultEntry(id: 'V1', title: 'Login one');
      final b = await buildBundle(ShareTarget('job', 'Job share', jobs: [jobs.single], vault: withVault ? [vaultEntry] : const []));
      await seed('phone');
      return b;
    }

    for (final size in [const Size(360, 800), const Size(412, 874), const Size(690, 840), const Size(800, 960)]) {
      testWidgets('${size.width.toInt()}x${size.height.toInt()}: tick boxes, Select all / none, "Restore 3 of N", Cancel and the action each on one line', (t) async {
        await t.binding.setSurfaceSize(size);
        addTearDown(() => t.binding.setSurfaceSize(null));
        late Bundle b;
        await t.runAsync(() async { b = await openBundleFile(await backupZip()); });
        await t.pumpWidget(MaterialApp(home: PreviewScreen(bundle: b)));
        await t.pump();
        expect(find.byKey(const Key('restore_picker')), findsOneWidget);
        expect(find.text('Replace'), findsWidgets);
        double h(Finder f) => t.renderObject<RenderParagraph>(find.descendant(of: f, matching: find.byType(Text)).first).size.height;
        expect(h(find.byKey(const Key('cancel_share'))), lessThan(26), reason: 'Cancel is one line');
        expect(h(find.byKey(const Key('accept_share'))), lessThan(26));
        // none, then tick Jobs / Steps / Parts
        await tapKey(t, const Key('restore_none'));
        expect(t.widget<PrimaryButton>(find.byKey(const Key('accept_share'))).onPressed, isNull, reason: 'nothing ticked, nothing to restore');
        await tapKey(t, const Key('cat_steps'));
        expect(find.byKey(const Key('restore_note')), findsOneWidget, reason: 'Steps ticked Jobs, and says so');
        await tapKey(t, const Key('cat_parts'));
        final n = RestorePick(b).total;
        expect(find.text('Restore 3 of $n'), findsOneWidget);
        expect(h(find.byKey(const Key('accept_share'))), lessThan(26));
        expect(h(find.byKey(const Key('cancel_share'))), lessThan(26));
        expect(t.takeException(), isNull);
        await tapKey(t, const Key('restore_all'));
        expect(find.text('Replace'), findsWidgets);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.runAsync(() => b.close());
      });
    }

    testWidgets('the vault passcode is only asked for when Vault is ticked; a partial selection of a share is merged, never replaced', (t) async {
      late Bundle b;
      await t.runAsync(() async { b = await jobBundle(withVault: true); });
      await t.binding.setSurfaceSize(const Size(412, 874));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(home: PreviewScreen(bundle: b)));
      await t.pump();
      expect(find.byKey(const Key('cat_vault')), findsOneWidget);
      await tapKey(t, const Key('cat_vault'));   // unticked
      expect(find.textContaining(RegExp(r'Merge \d of \d')), findsOneWidget, reason: 'partial share: merge label');
      expect(find.widgetWithText(PrimaryButton, 'Replace'), findsNothing);
      await t.tap(find.byKey(const Key('accept_share')));
      for (var i = 0; i < 20 && find.byType(MergeScreen).evaluate().isEmpty; i++) { await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50))); await t.pump(const Duration(milliseconds: 100)); }
      expect(find.byType(VaultSetupScreen), findsNothing, reason: 'Vault is not ticked: no passcode');
      expect(find.byType(VaultUnlockScreen), findsNothing);
      expect(find.byType(MergeScreen), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      // with the vault ticked it is asked for
      late Bundle b2;
      await t.runAsync(() async { b2 = await jobBundle(withVault: true); });
      await t.pumpWidget(MaterialApp(home: PreviewScreen(bundle: b2)));
      await t.pump();
      await t.tap(find.byKey(const Key('accept_share')));
      for (var i = 0; i < 30 && find.byType(VaultSetupScreen).evaluate().isEmpty && find.byType(VaultUnlockScreen).evaluate().isEmpty; i++) { await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50))); await t.pump(const Duration(milliseconds: 100)); }
      expect(find.byType(VaultSetupScreen).evaluate().length + find.byType(VaultUnlockScreen).evaluate().length, 1, reason: 'Vault ticked: the passcode screen opens');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('two-button footers: the shared Primary / Secondary buttons never wrap, even in a narrow half (Fold cover)', (t) async {
      for (final (w, scale) in [(360.0, 1.0), (690.0, 1.0), (360.0, 1.6), (240.0, 1.0), (200.0, 1.5)]) {
        await t.binding.setSurfaceSize(Size(w, 800));
        await t.pumpWidget(MaterialApp(builder: (c, ch) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: ch!), home: Scaffold(body: Padding(padding: const EdgeInsets.all(8), child: Row(children: [
          Expanded(child: SecondaryButton('Cancel', icon: Icons.close, onPressed: () {})),
          const SizedBox(width: 8),
          Expanded(child: PrimaryButton('Restore 12 of 20', icon: Icons.swap_horiz, onPressed: () {})),
        ])))));
        for (final label in ['Cancel', 'Restore 12 of 20']) {
          final box = t.renderObject<RenderParagraph>(find.text(label));
          expect(box.size.height, lessThan(26 * scale), reason: '$label on one line at ${w.toInt()} x$scale');
        }
        expect(t.takeException(), isNull);
      }
      await t.binding.setSurfaceSize(null);
    });
  });
}
