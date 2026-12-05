// v2.39.2 (BB-3): the Arcade transfer send panel lets the person choose what goes. A checklist grouped by console, saves and
// states as sub-items, Select all / none overall and per console, a running count and size, everything ticked to start with, and
// only the ticked files go into the batch.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/arcade_pick.dart';
import 'package:fix_it/arcade_transfer.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/emu_store.dart';
import 'package:fix_it/ext_emu.dart';
import 'package:fix_it/file_share.dart';
import 'package:fix_it/incoming_offers.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/storage_scan.dart' show fmtBytes;
import 'package:fix_it/team_link.dart';
import 'package:fix_it/transfer_progress.dart';
import 'package:fix_it/vault.dart';
import 'v239_transfer_test.dart' show Rig, fakeRom, until;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory pp, emuA;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    TeamLinkLog.file = () async => null;
    pp = Directory.systemTemp.createTempSync('bb2392pk');
    emuA = Directory.systemTemp.createTempSync('bb2392pkA');
    VaultStore.i.lock(); VaultStore.i.entries.clear(); VaultStore.i.links.clear(); VaultStore.i.isSetUp = false;
    EmuStore.root = () async => emuA;
    EmuStore.i.fromJson({});
    ExtStore.i..persist = false..games.clear();
    ArcadeTransfer.linkReadable = (u) async => true;
    IncomingOffers.enabled = false; IncomingOffers.reset();
    ShareIO.read = (p) async { final f = File(p); return f.existsSync() ? f.readAsBytes() : null; };
    ShareIO.sizeOf = (p) async { final f = File(p); return f.existsSync() ? f.lengthSync() : 0; };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (c) async => pp.path);
  });
  tearDown(() {
    IncomingOffers.enabled = true; IncomingOffers.reset();
    TransferNotifier.reset(); TransferNotifier.appActive = () => true;
    FileShare.i.transfers.clear(); FileShare.i.batches.clear();
  });

  /// 2 GBA games (one with a save and two states), 1 Game Boy game with a save, 1 PS2 game (a link to a file for another app).
  Future<void> seed() async {
    final g1 = await EmuStore.i.importBytes('Kart.gba', fakeRom(1));
    final g2 = await EmuStore.i.importBytes('Zelda.gba', fakeRom(2));
    final g3 = await EmuStore.i.importBytes('Tetris.gb', fakeRom(3));
    File(await EmuStore.i.sramPath(g1)).writeAsBytesSync(List.filled(300, 1));
    File(await EmuStore.i.statePath(g1, 1)).writeAsBytesSync(List.filled(500, 1));
    File(await EmuStore.i.statePath(g1, 2)).writeAsBytesSync(List.filled(700, 1));
    File(await EmuStore.i.sramPath(g3)).writeAsBytesSync(List.filled(200, 3));
    ExtStore.i.games.add(ExtGame(id: 'X1', app: 'nethersx2', name: 'Football.iso', uri: 'content://sender/doc/Football.iso', size: 90000));
    expect(g2.id, isNot(g1.id));
  }

  group('the picker model', () {
    test('grouped by console with saves and states under their game; everything is ticked to start with; the total adds up', () async {
      await seed();
      final inv = await EmuStore.i.arcadeInventory(games: true, consoles: true);
      final pick = ArcadePick(inv);
      expect([for (final g in pick.groups) g.name], ['Game Boy', 'Game Boy Advance', 'PlayStation 2']);
      final gba = pick.groups.firstWhere((g) => g.id == 'gba');
      expect([for (final e in gba.entries) e.title], hasLength(2));
      final kart = gba.entries.firstWhere((e) => e.title.contains('Kart'));
      expect(kart.files, hasLength(1)); expect(kart.saves, hasLength(1)); expect(kart.states, hasLength(2));
      expect(kart.gameBytes, 4096);
      expect(pick.count, pick.total); expect(pick.total, inv.items.length);
      expect(pick.bytes, inv.bytes);
      expect(pick.stateOf(inv.items), isTrue);
      expect(pick.chosen, {for (final i in inv.items) i.rel});
    });

    test('ticking and unticking: one item, a whole console, Select none, Select all; the count and size follow', () async {
      await seed();
      final inv = await EmuStore.i.arcadeInventory(games: true, consoles: true);
      final pick = ArcadePick(inv);
      final gba = pick.groups.firstWhere((g) => g.id == 'gba');
      final kart = gba.entries.firstWhere((e) => e.title.contains('Kart'));
      pick.toggle(kart.states.first);
      expect(pick.count, pick.total - 1);
      expect(pick.stateOf(gba.items), isNull, reason: 'some of the console');
      expect(pick.bytes, inv.bytes - kart.states.first.size);
      pick.setAll(gba.items, false);
      expect(pick.stateOf(gba.items), isFalse);
      expect(pick.count, pick.total - gba.items.length);
      pick.setAll(pick.inv.items, false);
      expect(pick.count, 0); expect(pick.bytes, 0);
      pick.setAll(gba.items, true);
      expect(pick.count, gba.items.length);
      pick.setAll(pick.inv.items, true);
      expect(pick.count, pick.total);
      pick.toggleAll(gba.items);
      expect(pick.stateOf(gba.items), isFalse, reason: 'tapping a console that is fully ticked unticks it');
      pick.toggleAll(gba.items);
      expect(pick.stateOf(gba.items), isTrue);
    });

    test('the chosen subset keeps records only for games that have a ticked file; a game with just its save is "needs its file"', () async {
      await seed();
      final inv = await EmuStore.i.arcadeInventory(games: true, consoles: true);
      final pick = ArcadePick(inv);
      final all = pick.groups.expand((g) => g.entries).toList();
      final kart = all.firstWhere((e) => e.title.contains('Kart')), zelda = all.firstWhere((e) => e.title.contains('Zelda')), tetris = all.firstWhere((e) => e.title.contains('Tetris'));
      pick.setAll(zelda.all, false);                       // Zelda: nothing
      pick.setAll(tetris.files, false);                    // Tetris: only its save
      pick.setAll(pick.groups.firstWhere((g) => g.id == 'ps2').items, false);
      final sub = pick.selected;
      final ids = [for (final r in sub.json['roms'] as List) (r as Map)['id']];
      expect(ids, containsAll([kart.id.substring(2), tetris.id.substring(2)]));
      expect(ids, isNot(contains(zelda.id.substring(2))));
      final tet = (sub.json['roms'] as List).cast<Map>().firstWhere((r) => r['id'] == tetris.id.substring(2));
      expect(tet['present'], isFalse);
      expect((sub.json['roms'] as List).cast<Map>().firstWhere((r) => r['id'] == kart.id.substring(2))['present'], isTrue);
      expect(sub.json['ext'], isNull);
      expect([for (final f in sub.json['files'] as List) (f as Map)['rel']], [for (final i in sub.items) i.rel]);
      expect(sub.items.any((i) => i.rel.startsWith('ext/')), isFalse);
    });
  });

  group('only the ticked files go into the batch', () {
    test('the other phone is offered exactly the chosen files plus the game list, in one batch', () async {
      await seed();
      final r = Rig(); await r.init();
      final s = await r.link();
      final inv = await EmuStore.i.arcadeInventory(games: true, consoles: true);
      final pick = ArcadePick(inv);
      final gba = pick.groups.firstWhere((g) => g.id == 'gba');
      final kart = gba.entries.firstWhere((e) => e.title.contains('Kart'));
      pick.setAll(pick.groups.firstWhere((g) => g.id == 'ps2').items, false);          // no PS2 game
      pick.setAll(gba.entries.firstWhere((e) => e.title.contains('Zelda')).all, false); // not Zelda
      pick.toggle(kart.states.last);                                                    // not Kart's second state
      final out = await queueArcadeBatch(s, share: r.fa, inventory: inv, only: pick.chosen);
      expect(out.total, pick.count + 1, reason: 'the chosen files and the game list');
      await until(() => r.fb.batches.values.isNotEmpty && r.fb.members(r.fb.batches.values.single).length == out.total);
      final inb = r.fb.batches.values.single;
      expect(r.fb.batches.length, 1, reason: 'one batch, so one Accept');
      final names = {for (final t in r.fb.members(inb)) t.meta['role'] == 'manifest' ? 'arcade.json' : '${t.meta['rel']}'};
      expect(names, {...pick.chosen, 'arcade.json'});
      expect(names.any((n) => n.startsWith('ext/')), isFalse);
      expect(names, isNot(contains(kart.states.last.rel)));
      expect(names.any((n) => n.contains('Zelda')), isFalse);
      // and what arrives is complete: accept once and everything chosen lands
      await r.fb.acceptBatch(inb);
      await until(() => r.fb.batchProgress(inb).done == out.total, 30000);
      await r.stop();
    }, skip: false);

    test('with nothing ticked there is nothing to send', () async {
      await seed();
      final r = Rig(); await r.init();
      final s = await r.link();
      expect(() => queueArcadeBatch(s, share: r.fa, only: <String>{}), throwsA(isA<String>()));
      await r.stop();
    });
  });

  group('the picker on screen', () {
    for (final size in [const Size(360, 800), const Size(412, 874), const Size(690, 840), const Size(800, 960)]) {
      testWidgets('${size.width.toInt()}x${size.height.toInt()}: console groups, sub-items, Select all / none and the running total, no overflow', (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        late ArcadeInventory inv;
        await tester.runAsync(() async { await seed(); inv = await EmuStore.i.arcadeInventory(games: true, consoles: true); });
        final pick = ArcadePick(inv);
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: ArcadePicker(pick: pick)))));
        expect(find.byKey(const Key('arcade_pick_total')), findsOneWidget);
        expect(tester.widget<Text>(find.byKey(const Key('arcade_pick_total'))).data, '${inv.items.length} of ${inv.items.length} files · ${fmtBytes(inv.bytes)}');
        expect(find.byKey(const Key('pick_group_gba')), findsOneWidget);
        expect(find.byKey(const Key('pick_group_gb')), findsOneWidget);
        expect(find.text('Save'), findsWidgets);
        expect(find.textContaining('Save state 1'), findsOneWidget);
        // untick a console with its All / None button
        await tester.tap(find.byKey(const Key('pick_group_none_gba')));
        await tester.pump();
        final gba = pick.groups.firstWhere((g) => g.id == 'gba');
        expect(pick.count, inv.items.length - gba.items.length);
        expect(find.byKey(const Key('tick_off')), findsWidgets);
        // Select none, then tick one console back with a tap on its header
        await tester.tap(find.byKey(const Key('arcade_pick_none')));
        await tester.pump();
        expect(pick.count, 0);
        expect(tester.widget<Text>(find.byKey(const Key('arcade_pick_total'))).data, 'Nothing ticked');
        await tester.tap(find.byKey(const Key('pick_group_gb')));
        await tester.pump();
        expect(pick.count, pick.groups.firstWhere((g) => g.id == 'gb').items.length);
        // Select all
        await tester.tap(find.byKey(const Key('arcade_pick_all')));
        await tester.pump();
        expect(pick.count, inv.items.length);
        // one sub-item
        final kart = gba.entries.firstWhere((e) => e.title.contains('Kart'));
        await tester.ensureVisible(find.byKey(Key('pick_${kart.id}_s_${kart.saves.single.rel}')));
        await tester.tap(find.byKey(Key('pick_${kart.id}_s_${kart.saves.single.rel}')));
        await tester.pump();
        expect(pick.on(kart.saves.single), isFalse);
        expect(pick.count, inv.items.length - 1);
        expect(find.byKey(const Key('tick_some')), findsWidgets, reason: 'a console with part of it ticked shows a dash');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the send panel: untick, tap Send, and only the ticked files reach the other phone (cover and inner screen sizes)', (tester) async {
      for (final size in [const Size(360, 800), const Size(690, 840)]) {
        await tester.binding.setSurfaceSize(size);
        FileShare.i.transfers.clear(); FileShare.i.batches.clear();
        late Rig r; late LinkSession s;
        await tester.runAsync(() async { await seed(); r = Rig(); await r.init(sender: FileShare.i); s = await r.link(); });
        late BuildContext ctx;
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) { ctx = c; return const SizedBox(); }))));
        unawaited2(sendArcadePanel(ctx, to: s));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
        await tester.pump(); await tester.pump(const Duration(seconds: 1));
        expect(find.byKey(const Key('arcade_send_panel')), findsOneWidget);
        expect(find.byKey(const Key('arcade_picker')), findsOneWidget);
        await tester.ensureVisible(find.byKey(const Key('pick_group_none_gba')));
        await tester.tap(find.byKey(const Key('pick_group_none_gba')));
        await tester.pump();
        await tester.ensureVisible(find.byKey(const Key('pick_group_none_ps2')));
        await tester.tap(find.byKey(const Key('pick_group_none_ps2')));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'fits at ${size.width.toInt()} wide');
        final total = tester.widget<Text>(find.byKey(const Key('arcade_pick_total'))).data!;
        final n = int.parse(total.split(' ').first);
        await tester.ensureVisible(find.byKey(const Key('arcade_send_go')));
        await tester.tap(find.byKey(const Key('arcade_send_go')));
        await tester.pump(); await tester.pump(const Duration(seconds: 1));
        for (var k = 0; k < 400 && !(r.fb.batches.values.isNotEmpty && r.fb.members(r.fb.batches.values.single).length == n + 1); k++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(r.fb.batches.values, isNotEmpty);
        final names = {for (final t in r.fb.members(r.fb.batches.values.single)) '${t.meta['rel']}'};
        expect(names.any((x) => x.contains('Kart') || x.contains('.gba')), isFalse);
        expect(names.any((x) => x.startsWith('ext/')), isFalse);
        expect(names.any((x) => x.endsWith('.gb')), isTrue, reason: 'the Game Boy game stayed ticked');
        expect(r.fb.batches.length, 1);
        await tester.runAsync(() => r.stop());
        await tester.binding.setSurfaceSize(null);
        await tester.pumpWidget(const SizedBox());
        // fresh state for the second size
        await tester.runAsync(() async { for (final f in emuA.listSync()) { f.deleteSync(recursive: true); } });
        EmuStore.i.fromJson({}); ExtStore.i.games.clear();
      }
    });
  });
}

void unawaited2(Future<void> f) { f.catchError((_) {}); }
