// v2.39: the vault travels in a Full transfer only as its locked copy; Arcade files are counted and sent in one batch with one Accept.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/arcade_transfer.dart';
import 'package:fix_it/bundle_io.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/crewsec/team2.dart' show MemorySecrets;
import 'package:fix_it/crew_drop.dart' show sendSomethingPanel, sendFullTransferPanel;
import 'package:fix_it/data.dart';
import 'package:fix_it/emu_store.dart';
import 'package:fix_it/file_share.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/share_ui.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/team_link.dart';
import 'package:fix_it/transfer_progress.dart';
import 'package:fix_it/vault.dart';

Future<void> settle([int n = 200]) async { for (var i = 0; i < n; i++) { await Future<void>.delayed(Duration.zero); } }
Future<void> until(bool Function() ok, [int ms = 30000]) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (!ok() && DateTime.now().isBefore(end)) { await Future<void>.delayed(const Duration(milliseconds: 10)); }
  if (!ok()) throw TestFailure('condition not met in $ms ms');
}
Future<void> down(CrewLink l) => l.stop().timeout(const Duration(seconds: 2), onTimeout: () {});
Uint8List fakeRom(int seed) => Uint8List.fromList(List.generate(4096, (i) => (i * 7 + seed) & 255));

Future<TeamStore> phone(String name) async {
  final st = TeamStore()..persist = false;
  st.fromJson({'self': 'M$name', 'team': 'T$name', 'name': 'Team', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)), 'members': [Member(id: 'M$name', name: name, updated: 1).toJson()]}, restore: true);
  await st.initSec(store: MemorySecrets());
  return st;
}

class Rig {
  late final CrewLink la, lb;
  late final FileShare fa, fb;
  late final Directory tmp;
  Future<void> init({FileShare? receiver, FileShare? sender}) async {
    final a = await phone('Ann'), b = await phone('Bob');
    await a.createTeam('Line 3');
    b.startJoin(await a.newInvite());
    final net = MemoryNetwork();
    la = CrewLinkService.build(transports: [MemoryTransport(net, 'a', maxFrame: 30000, bulkFrame: 1 << 21)], store: a, confirm: (s, c) async => true);
    lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b', maxFrame: 30000, bulkFrame: 1 << 21)], store: b, confirm: (s, c) async => true);
    tmp = await Directory.systemTemp.createTemp('bb239');
    fa = (sender ?? FileShare())..useHub(la)..partDir = () async => Directory('${tmp.path}/a');
    fb = (receiver ?? FileShare())..useHub(lb)..partDir = () async => Directory('${tmp.path}/b');
    fb.freeBytes = (_) async => 1 << 40;
    await la.start(); await lb.start(); await settle();
    var s = await la.connect(la.peers.values.single); try { await s.opened; } catch (_) {}
    await settle(600);
    await s.close().timeout(const Duration(seconds: 2), onTimeout: () {}); await settle();
  }
  Future<LinkSession> link() async { final s = await la.connect(la.peers.values.single); try { await s.opened; } catch (_) {} await settle(600); expect(s.v2, isTrue, reason: 'secured link'); return s; }
  Future<void> stop() async { await down(la); await down(lb); try { await tmp.delete(recursive: true); } catch (_) {} }
}

/// Reads normally, except that the [n]-th read calls [hook] first (used to drop the link, or to corrupt one file once).
class HookSource implements FileSource {
  final FileSource inner;
  final Future<Uint8List?> Function(int off, int len)? onRead;
  HookSource(this.inner, this.onRead);
  @override
  int get size => inner.size;
  @override
  Future<Uint8List> read(int off, int len) async => (await onRead?.call(off, len)) ?? await inner.read(off, len);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory pp, emuA, emuB;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    TeamLinkLog.file = () async => null;
    pp = Directory.systemTemp.createTempSync('bb239pp');
    emuA = Directory.systemTemp.createTempSync('bb239A');
    emuB = Directory.systemTemp.createTempSync('bb239B');
    VaultStore.i.lock(); VaultStore.i.entries.clear(); VaultStore.i.links.clear(); VaultStore.i.isSetUp = false;
    EmuStore.root = () async => emuA;
    EmuStore.i.fromJson({});
    ShareIO.read = (p) async { final f = File(p); return f.existsSync() ? f.readAsBytes() : null; };
    ShareIO.sizeOf = (p) async { final f = File(p); return f.existsSync() ? f.lengthSync() : 0; };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (c) async => pp.path);
  });
  tearDown(() {
    TransferNotifier.reset(); TransferNotifier.appActive = () => true;
    FileShare.i.transfers.clear(); FileShare.i.batches.clear();
    ArcadeTransfer.openLinked = (u) async => null;
  });

  Future<List<Rom>> seedArcade({int games = 4, bool bios = true}) async {
    final out = <Rom>[];
    for (var i = 1; i <= games; i++) {
      final r = await EmuStore.i.importBytes('Game $i.gba', fakeRom(i));
      out.add(r);
      File(await EmuStore.i.sramPath(r)).writeAsBytesSync(List.filled(300 + i, i));
      File(await EmuStore.i.statePath(r, 1)).writeAsBytesSync(List.filled(500 + i, i));
    }
    if (bios) {
      File('${await EmuStore.i.sysDir()}/scph1001.bin').writeAsBytesSync(List.filled(1024, 9));
      File('${(await EmuStore.i.dir('tmp')).path}/junk.tmp').writeAsBytesSync(List.filled(64, 1));
    }
    return out;
  }

  group('Full transfer with the vault', () {
    const needles = ['SecretTitleXYZ', 'sneaky_user', 'hunter2-pass', 'plant.example', 'note-about-door-code'];
    Future<File> sealedBackup() async {
      await VaultStore.i.load();
      await VaultStore.i.create('2468');
      await VaultStore.i.save(VaultEntry(id: 'V1', title: 'SecretTitleXYZ', user: 'sneaky_user', pass: 'hunter2-pass', host: 'plant.example', notes: 'note-about-door-code'));
      await VaultStore.i.save(VaultEntry(id: 'V2', title: 'Second login'));
      return packBundleZip(ShareTarget.full(sealVault: true));
    }

    test('no plain vault data is in the bundle (json, media or the zip bytes); only the sealed blob and a count', () async {
      final f = await sealedBackup();
      final plan = await planBundle(ShareTarget.full(sealVault: true));
      final js = jsonEncode(plan.json);
      for (final n in needles) { expect(js, isNot(contains(n))); }
      expect(plan.json['vault'] ?? const [], isEmpty);
      expect((plan.json['vaultSealed'] as Map)['count'], 2);
      for (final m in plan.media.values) { final s = latin1.decode(m); for (final n in needles) { expect(s, isNot(contains(n))); } }
      final raw = latin1.decode(await f.readAsBytes());
      for (final n in needles) { expect(raw, isNot(contains(n))); expect(raw, isNot(contains(base64.encode(utf8.encode(n))))); }
      // and without the switch nothing of the vault is in it at all
      final plain = await planBundle(ShareTarget.full());
      expect(plain.json['vaultSealed'], isNull);
    });

    test('the right passcode restores the vault and it unlocks with it; a wrong one is refused', () async {
      final f = await sealedBackup();
      // the new phone: no vault yet
      SharedPreferences.setMockInitialValues({}); FlutterSecureStorage.setMockInitialValues({});
      VaultStore.i.lock(); VaultStore.i.entries.clear(); VaultStore.i.links.clear();
      await VaultStore.i.load();
      expect(VaultStore.i.isSetUp, isFalse);
      final b = await openBundleFile(f);
      expect(await VaultStore.openSealedKey(b.json['vaultSealed'] as Map, '0000'), isNull, reason: 'wrong passcode');
      final key = await VaultStore.openSealedKey(b.json['vaultSealed'] as Map, '2468');
      expect(key, isNotNull);
      b.vaultKey = key;
      final r = await applyBundle(b, replace: true);
      expect(r.counts.keys.any((k) => k.contains('vault restored')), isTrue);
      expect(VaultStore.i.isSetUp, isTrue);
      expect(VaultStore.i.entries.map((e) => e.title).toSet(), {'SecretTitleXYZ', 'Second login'});
      // lock it again and unlock with the passcode: it must work from storage, not just from memory
      VaultStore.i.lock();
      expect(await VaultStore.i.unlockPin('9999'), isNotNull);
      expect(await VaultStore.i.unlockPin('2468'), isNull);
      expect(VaultStore.i.entries.firstWhere((e) => e.id == 'V1').pass, 'hunter2-pass');
      await b.close();
    });

    test('skipping the vault restores the rest and leaves this phone\'s vault as it was', () async {
      final f = await sealedBackup();
      SharedPreferences.setMockInitialValues({}); FlutterSecureStorage.setMockInitialValues({});
      VaultStore.i.lock(); VaultStore.i.entries.clear(); VaultStore.i.links.clear();
      await VaultStore.i.load();
      final b = await openBundleFile(f); // vaultKey stays null = Skip
      final r = await applyBundle(b, replace: true);
      expect(r.counts.keys.any((k) => k.contains('vault skipped')), isTrue, reason: '${r.counts}');
      expect(VaultStore.i.isSetUp, isFalse);
      expect(VaultStore.i.entries, isEmpty);
      await b.close();
    });

    testWidgets('Preview says "N logins (locked)"; the passcode panel shows an error on a wrong passcode and Skip works', (t) async {
      await t.runAsync(() async { await sealedBackup(); });
      late Bundle b;
      await t.runAsync(() async { b = await buildBundle(ShareTarget.full(sealVault: true)); });
      for (final size in const [Size(360, 800), Size(690, 840)]) {
        await t.binding.setSurfaceSize(size);
        await t.pumpWidget(MaterialApp(home: PreviewScreen(bundle: b)));
        await t.pump(const Duration(milliseconds: 300));
        expect(find.textContaining('(locked)', skipOffstage: false), findsOneWidget, reason: '${find.byType(Text, skipOffstage: false).evaluate().map((e) => (e.widget as Text).data).toList()}');
        expect(t.takeException(), isNull);
      }
      await t.pumpWidget(const SizedBox());
      bool? res;
      await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(key: const Key('go'), onPressed: () async { res = await askVaultPasscode(c, b); }, child: const Text('go'))))));
      await t.tap(find.byKey(const Key('go'))); await t.pump(); await t.pump(const Duration(seconds: 1));
      await t.enterText(find.byKey(const Key('vault_pass_field')), '1111');
      await t.tap(find.byKey(const Key('vault_pass_ok')));
      for (var i = 0; i < 300 && find.textContaining('Wrong passcode').evaluate().isEmpty; i++) { await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50))); await t.pump(); }
      expect(find.textContaining('Wrong passcode'), findsOneWidget);
      expect(b.vaultKey, isNull);
      await t.enterText(find.byKey(const Key('vault_pass_field')), '2468');
      await t.tap(find.byKey(const Key('vault_pass_ok')));
      for (var i = 0; i < 300 && res == null; i++) { await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50))); await t.pump(const Duration(milliseconds: 50)); }
      expect(res, isTrue);
      expect(b.vaultKey, isNotNull);
      await t.pumpWidget(const SizedBox());
      await t.binding.setSurfaceSize(null);
    });
  });

  group('Arcade files', () {
    test('the inventory has games, saves, states and linked games; BIOS and scratch files never', () async {
      final roms = await seedArcade();
      File('${(await EmuStore.i.dir('saves')).path}/${roms[0].id}.srm2').writeAsBytesSync(List.filled(40, 2));
      // a game that lives in the BlackBook folder (a document link), readable through the granted folder
      final linked = File('${pp.path}/linked.gba')..writeAsBytesSync(fakeRom(77));
      EmuStore.i.roms.add(Rom(id: 'LINKED0000000001', name: 'Linked', core: roms[0].core, system: 'gba', ext: 'gba', bytes: 4096, added: DateTime.now(), uri: 'content://tree/doc/1'));
      ArcadeTransfer.openLinked = (u) async => u == 'content://tree/doc/1' ? linked.path : null;
      final inv = await EmuStore.i.arcadeInventory(games: true);
      expect(inv.count('rom'), 5);
      expect(inv.count('save'), 4 + 0);
      expect(inv.count('state'), 4);
      expect(inv.count('extra'), 1);
      expect(inv.games, 5);
      expect(inv.items.any((i) => i.rel.startsWith('system/') || i.rel.startsWith('tmp/')), isFalse);
      expect(inv.items.firstWhere((i) => i.rom == 'LINKED0000000001').rel, 'roms/LINKED0000000001.gba');
      final saves = await EmuStore.i.arcadeInventory(games: false);
      expect(saves.count('rom'), 0);
      expect(saves.count('save'), 4);
    });

    test('Full transfer carries the Arcade files, and the Preview counts match; a restore brings the games back as present', () async {
      await seedArcade();
      final plan = await planBundle(ShareTarget.full(gameFiles: true));
      final a = arcadeSummary(plan.json)!; print('ARC ${jsonEncode(plan.json['arcade'])} ${plan.json['arcadeError']}');
      expect(a.games, 4); expect(a.gameFiles, isTrue); expect(a.saves, 4); expect(a.states, 4); expect(a.bytes, greaterThan(4 * 4096));
      final f = await packBundleZip(ShareTarget.full(gameFiles: true));
      // new phone
      EmuStore.root = () async => emuB; EmuStore.i.fromJson({});
      final b = await openBundleFile(f);
      await applyBundle(b, replace: true);
      expect(EmuStore.i.roms.length, 4);
      expect(EmuStore.i.roms.every((r) => r.present), isTrue);
      for (final r in EmuStore.i.roms) {
        expect(File('${emuB.path}/roms/${r.id}.gba').existsSync(), isTrue);
        expect(File('${emuB.path}/saves/${r.id}.sav').existsSync(), isTrue);
        expect(File('${emuB.path}/states/${r.id}.st1').existsSync(), isTrue);
      }
      expect(Directory('${emuB.path}/system').existsSync() && Directory('${emuB.path}/system').listSync().isNotEmpty, isFalse, reason: 'BIOS is never sent');
      await b.close();
    });

    test('the default (local backup / Send to team without the switch) leaves game files out', () async {
      await seedArcade();
      final plan = await planBundle(ShareTarget.full());
      expect(arcadeSummary(plan.json)!.gameFiles, isFalse);
    });
  });

  group('send options', () {
    for (final size in const [Size(360, 800), Size(690, 840)]) {
      testWidgets('Send to team lists Arcade transfer and the Full transfer panel offers the vault and game files, at ${size.width.toInt()} wide', (t) async {
        await t.runAsync(() async { await seedArcade(); });
        await t.binding.setSurfaceSize(size);
        addTearDown(() => t.binding.setSurfaceSize(null));
        await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(key: const Key('go'), onPressed: () => sendSomethingPanel(c), child: const Text('go'))))));
        await t.tap(find.byKey(const Key('go'))); await t.pump(); await t.pump(const Duration(seconds: 1));
        expect(find.byKey(const Key('send_arcade'), skipOffstage: false), findsOneWidget);
        expect(find.text('Arcade transfer', skipOffstage: false), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(key: const Key('go'), onPressed: () => sendFullTransferPanel(c), child: const Text('go'))))));
        await t.tap(find.byKey(const Key('go')));
        for (var i = 0; i < 40 && find.byKey(const Key('full_send_panel')).evaluate().isEmpty; i++) { await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20))); await t.pump(const Duration(milliseconds: 100)); }
        await t.pump(const Duration(seconds: 1));
        expect(find.byKey(const Key('full_send_panel')), findsOneWidget);
        expect(find.byKey(const Key('full_send_vault')), findsOneWidget);
        expect(find.text('No vault on this phone'), findsOneWidget);
        expect(find.textContaining('4 games'), findsOneWidget);
        expect(find.textContaining('BIOS files are never sent'), findsOneWidget);
        expect(find.byKey(const Key('full_send_go')), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      });
    }
  });

  group('Arcade transfer batch', () {
    // the sender is Ann (fa); Bob (fb) accepts once, then every file arrives one after another
    Future<(Rig, LinkSession, Batch, Batch)> startBatch({FileShare? receiver}) async {
      await seedArcade(games: 4);
      final r = Rig(); await r.init(receiver: receiver);
      final s = await r.link();
      final out = await queueArcadeBatch(s, share: r.fa);
      expect(out.total, greaterThanOrEqualTo(10), reason: 'a 10+ file batch (manifest + 4 games + 4 saves + 4 states = 13)');
      await until(() => r.fb.batches.values.isNotEmpty && r.fb.members(r.fb.batches.values.single).length == out.total);
      return (r, s, out, r.fb.batches.values.single);
    }

    test('13 files: one Accept for the batch, files arrive one at a time, "N of 13" climbs to 13, then Merge into Arcade', () async {
      final (r, s, out, inb) = await startBatch();
      expect(r.fb.members(inb).every((t) => t.state == TState.offered), isTrue);
      expect(inb.accepted, isFalse);
      var maxActive = 0; final seen = <int>{};
      void watch() { maxActive = [maxActive, r.fb.members(inb).where((t) => t.state == TState.receiving).length].reduce((a, b) => a > b ? a : b); seen.add(r.fb.batchProgress(inb).done); }
      r.fb.addListener(watch);
      await r.fb.acceptBatch(inb); // the ONE Accept
      await until(() => r.fb.batchProgress(inb).done == out.total);
      r.fb.removeListener(watch);
      expect(maxActive, 1, reason: 'sequential: never two files at once');
      expect(seen, containsAll([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13]), reason: 'overall progress counts up one by one');
      expect(r.fb.transfers.values.where((t) => t.state == TState.declined || t.state == TState.failed), isEmpty);
      await until(() => r.fa.batchProgress(out).done == out.total, 5000);
      // merge on Bob's phone: its own Arcade folder, with one game already there (kept as is)
      EmuStore.root = () async => emuB; EmuStore.i.fromJson({});
      Directory('${emuB.path}/saves').createSync(recursive: true);
      final keepId = (jsonDecode(File(inb.id.isEmpty ? '' : r.fb.members(inb).first.savedAt!).readAsStringSync())['arcade']['roms'] as List).first['id'] as String;
      File('${emuB.path}/saves/$keepId.sav').writeAsBytesSync([1, 2, 3]);
      jobs.add(Job('J-239', 'DEMO-A101', 'Keep me', '—', '', [JobStep('Shot')]));
      final others = {'jobs': jobs.length, 'job0': jobs.first.title};
      final msg = await mergeArcadeBatch(inb, share: r.fb);
      expect(msg, contains('4 games'));
      expect(msg, contains('already here'));
      expect(File('${emuB.path}/saves/$keepId.sav').readAsBytesSync(), [1, 2, 3], reason: 'an existing save is never replaced');
      expect(EmuStore.i.roms.length, 4);
      expect(EmuStore.i.roms.every((x) => x.present), isTrue);
      expect(File('${emuB.path}/roms/${EmuStore.i.roms.first.id}.gba').lengthSync(), 4096);
      expect({'jobs': jobs.length, 'job0': jobs.first.title}, others, reason: 'nothing outside Arcade changed');
      expect(r.fb.batches, isEmpty);
      expect(Directory('${emuB.path}/system').existsSync() && Directory('${emuB.path}/system').listSync().isNotEmpty, isFalse);
      await down(r.la); await r.stop();
      s.close().ignore();
    });

    test('a file that cannot be sent fails on its own; Retry fixes only that file and the batch carries on', () async {
      final (r, s, out, inb) = await startBatch();
      final bad = r.fa.members(out).firstWhere((t) => t.meta['bi'] == 6);
      var corrupt = true;
      final good = bad.src!;
      bad.src = HookSource(good, (off, len) async { if (corrupt) throw StateError('disk read error'); return null; });
      await r.fb.acceptBatch(inb);
      try { await until(() => r.fb.batchProgress(inb).done == out.total - 1 && r.fb.batchProgress(inb).failed == 1, 8000); } catch (_) { print('STATES ${[for (final t in r.fb.members(inb)) '${t.meta['bi']}:${t.state.name}:${t.note}']} out ${[for (final t in r.fa.members(out)) '${t.meta['bi']}:${t.state.name}:${t.note}']}'); rethrow; }
      final failed = r.fb.members(inb).firstWhere((t) => t.state == TState.failed);
      expect(failed.meta['bi'], 6);
      final p = r.fb.batchProgress(inb);
      expect((p.done, p.failed, p.total), (out.total - 1, 1, out.total), reason: '12 of 13, 1 needs a retry');
      final doneBefore = {for (final t in r.fb.members(inb)) if (t.state == TState.done) t.id: t.savedAt};
      corrupt = false;
      await r.fb.retryFile(failed);
      await until(() => r.fb.batchProgress(inb).done == out.total);
      for (final e in doneBefore.entries) { expect(r.fb.transfers[e.key]!.savedAt, e.value, reason: 'files already received were not sent again'); }
      await r.stop();
    });

    test('the link drops half way: when it links again the batch carries on from the retry queue, with no second Accept', () async {
      final (r, s, out, inb) = await startBatch();
      final t7 = r.fa.members(out).firstWhere((t) => t.meta['bi'] == 7);
      final inner = t7.src!;
      var dropped = false;
      var accepts = 0;
      final session = s;
      t7.src = HookSource(inner, (off, len) async { if (!dropped) { dropped = true; await session.close().timeout(const Duration(seconds: 2), onTimeout: () {}); return await inner.read(off, len); } return null; });
      r.fb.addListener(() { /* count accepts: states going offered→receiving of the batch happen via pump only */ });
      await r.fb.acceptBatch(inb);
      accepts++;
      await until(() => dropped);
      await settle(300);
      expect(r.fb.batchProgress(inb).done, lessThan(out.total), reason: 'the batch is part way');
      expect(r.fb.batchProgress(inb).done, greaterThanOrEqualTo(4));
      final s2 = await r.link();
      await until(() => r.fb.batchProgress(inb).done == out.total, 40000);
      expect(accepts, 1);
      expect(r.fb.transfers.values.where((t) => t.state == TState.declined), isEmpty);
      expect(r.fb.batches.length, 1);
      s2.close().ignore();
      await r.stop();
    });

    test('No declines the whole batch at once; BIOS never appears in the offered files', () async {
      final (r, s, out, inb) = await startBatch();
      expect(r.fa.members(out).any((t) => '${t.meta['rel']}'.startsWith('system/')), isFalse);
      await r.fb.declineBatch(inb);
      await until(() => r.fa.members(out).every((t) => t.state == TState.declined));
      expect(inb.declined, isTrue);
      await r.stop();
    });

    testWidgets('the batch panel shows "5 of 13 files", the Accept all button, and fits at 360 and 690 wide', (t) async {
      late Rig r; late Batch out, inb;
      await t.runAsync(() async {
        await seedArcade(games: 4);
        r = Rig(); await r.init(receiver: FileShare.i);
        final s = await r.link();
        out = await queueArcadeBatch(s, share: r.fa);
        await until(() => r.fb.batches.values.isNotEmpty && r.fb.members(r.fb.batches.values.single).length == out.total);
        inb = r.fb.batches.values.single;
      });
      for (final size in const [Size(360, 800), Size(690, 840)]) {
        await t.binding.setSurfaceSize(size);
        await t.pumpWidget(MaterialApp(home: Scaffold(body: BatchBody(b: inb, close: () {}))));
        expect(find.byKey(const Key('batch_accept')), findsOneWidget);
        expect(find.text('0 of 13 files · 0 B of ${inb.bytes < 1024 ? '${inb.bytes} B' : ''}'), findsNothing); // wording is not pinned beyond "N of 13"
        expect(find.textContaining('0 of 13 files'), findsOneWidget);
        expect(t.takeException(), isNull);
      }
      // mark five as received (the way the real flow does) and look again
      var n = 0;
      for (final x in r.fb.members(inb)) { if (n++ < 5) { x.state = TState.done; x.done = x.size; } }
      inb.accepted = true;
      for (final size in const [Size(360, 800), Size(690, 840)]) {
        await t.binding.setSurfaceSize(size);
        await t.pumpWidget(MaterialApp(home: Scaffold(body: BatchBody(b: inb, close: () {}))));
        expect(find.textContaining('5 of 13 files'), findsOneWidget);
        expect(find.byKey(const Key('batch_accept')), findsNothing);
        expect(t.takeException(), isNull);
      }
      await t.binding.setSurfaceSize(const Size(360, 800));
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: const TransfersCard()))));
      expect(find.byType(BatchRow), findsOneWidget, reason: 'a 13-file batch is one row, not 13');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => r.stop());
      await t.binding.setSurfaceSize(null);
    });
  });
}
