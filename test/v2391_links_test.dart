// v2.39.1: games that arrive from another phone play on this one. The other phone's folder links never come along, every game file is
// written into this phone's own storage, a damaged file is refused, a missing one says so in plain words, and PS2 / GameCube / Wii
// games (links to files for another app) go too, into this phone's BlackBook folder.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/arcade_transfer.dart';
import 'package:fix_it/emu_store.dart';
import 'package:fix_it/ext_emu.dart';
import 'package:fix_it/file_share.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/team_link.dart';
import 'package:fix_it/transfer_progress.dart';
import 'v239_transfer_test.dart' show Rig, fakeRom, until;

class BigSource implements FileSource {
  @override
  final int size;
  int reads = 0;
  BigSource(this.size);
  @override
  Future<Uint8List> read(int off, int len) async { reads++; return Uint8List(len < size - off ? len : size - off); }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory pp, emuA, emuB, files;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TeamLinkLog.file = () async => null;
    pp = Directory.systemTemp.createTempSync('bb2391pp');
    emuA = Directory.systemTemp.createTempSync('bb2391A');
    emuB = Directory.systemTemp.createTempSync('bb2391B');
    files = Directory.systemTemp.createTempSync('bb2391F');
    EmuStore.root = () async => emuA;
    EmuStore.i.fromJson({});
    ExtStore.i..persist = false..games.clear();
    ArcadeTransfer.linkReadable = (u) async => true;
    ArcadeTransfer.openLinked = (u) async => null;
    ArcadeTransfer.closeLinked = () async {};
    ShareIO.read = (p) async { final f = File(p); return f.existsSync() ? f.readAsBytes() : null; };
    ShareIO.sizeOf = (p) async { final f = File(p); return f.existsSync() ? f.lengthSync() : 0; };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (c) async => pp.path);
  });
  tearDown(() {
    TransferNotifier.reset(); TransferNotifier.appActive = () => true;
    FileShare.i.transfers.clear(); FileShare.i.batches.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('bb/extemu'), null);
    ArcadeTransfer.linkReadable = (u) async => true;
  });

  Rom linkedRom(String id) => Rom(id: id, name: 'Linked $id', core: 'mgba_libretro', system: 'gba', ext: 'gba', bytes: 4096, added: DateTime.now(), uri: 'content://com.android.externalstorage.documents/tree/primary%3ABlackBook/document/x$id');

  group('links', () {
    test('a restored record never keeps a link this phone cannot open; one it can open is kept', () async {
      final j = {'roms': [linkedRom('AAAA000000000001').toJson(), linkedRom('BBBB000000000002').toJson()], 'saves': []};
      ArcadeTransfer.linkReadable = (u) async => u.endsWith('xBBBB000000000002');
      await EmuStore.i.restore(j, (n) => null);
      final a = EmuStore.i.roms.firstWhere((r) => r.id.startsWith('AAAA')), b = EmuStore.i.roms.firstWhere((r) => r.id.startsWith('BBBB'));
      expect(a.uri, isNull); expect(a.present, isFalse, reason: 'no file here: marked as needing it');
      expect(b.uri, isNotNull); expect(b.present, isTrue);
    });

    test('a stale link with a copy in this phone\'s storage is pointed at the copy; without a copy the game is marked, nothing throws', () async {
      final have = await EmuStore.i.importBytes('Game.gba', fakeRom(1));
      final stale = EmuStore.i.roms.firstWhere((r) => r.id == have.id)..uri = 'content://other/phone/doc';
      final lost = linkedRom('CCCC000000000003'); EmuStore.i.roms.add(lost);
      ArcadeTransfer.linkReadable = (u) async => false;
      final r = await EmuStore.i.repairLinks();
      expect((r.fixed, r.missing), (1, 1));
      expect(stale.uri, isNull); expect(stale.present, isTrue);
      expect(lost.present, isFalse);
      await expectLater(ensureGameFile(EmuStore.i, lost), throwsA(contains('needs its file')));
      await ensureGameFile(EmuStore.i, stale); // fine
      var asked = false;
      final path = await EmuStore.i.playPath(stale, (u) async { asked = true; return '/never'; });
      expect(asked, isFalse, reason: 'the other phone\'s link is not opened');
      expect(path, endsWith('${stale.id}.gba'));
    });

    test('a raw platform error is shown as plain words', () {
      final raw = PlatformException(code: 'extemu', message: 'Permission Denial: opening provider com.android.externalstorage.ExternalStorageProvider from ProcessRecord{x uk.demo.fix_it} requires that you obtain access using ACTION_OPEN_DOCUMENT or related APIs');
      final t = playErrorText(raw);
      expect(t, isNot(contains('PlatformException'))); expect(t, isNot(contains('Permission Denial')));
      expect(t, contains('not on this phone'));
      expect(playErrorText('This game needs its file.'), 'This game needs its file.');
    });
  });

  group('merge into this phone\'s own storage', () {
    Future<(Rig, Batch, Batch, List<Rom>)> sendGames({int games = 3}) async {
      final roms = <Rom>[];
      for (var i = 1; i <= games; i++) {
        final r = await EmuStore.i.importBytes('Game $i.gba', fakeRom(i));
        roms.add(r);
        File(await EmuStore.i.sramPath(r)).writeAsBytesSync(List.filled(300 + i, i));
      }
      final r = Rig(); await r.init();
      final s = await r.link();
      final out = await queueArcadeBatch(s, share: r.fa);
      await until(() => r.fb.batches.isNotEmpty && r.fb.members(r.fb.batches.values.single).length == out.total);
      final inb = r.fb.batches.values.single;
      return (r, out, inb, roms);
    }

    test('a receiver record left with the other phone\'s link is repointed at the arrived file and plays without opening any link', () async {
      final (r, out, inb, roms) = await sendGames();
      // the receiving phone: an earlier transfer left records that carry the other phone's links, which it cannot open
      EmuStore.root = () async => emuB; EmuStore.i.fromJson({});
      for (final x in roms) { EmuStore.i.roms.add(linkedRom(x.id)..present = true); }
      ArcadeTransfer.linkReadable = (u) async => false;
      await r.fb.acceptBatch(inb);
      await until(() => r.fb.batchProgress(inb).done == out.total);
      final msg = await mergeArcadeBatch(inb, share: r.fb);
      expect(msg, contains('3 games'));
      expect(EmuStore.i.roms.length, 3);
      for (final x in EmuStore.i.roms) {
        expect(x.uri, isNull, reason: 'the other phone\'s link was dropped');
        expect(x.present, isTrue);
        expect(File('${emuB.path}/roms/${x.id}.gba').lengthSync(), 4096);
        var asked = false;
        final p = await EmuStore.i.playPath(x, (u) async { asked = true; return '/never'; });
        expect(asked, isFalse);
        expect(p, '${emuB.path}/roms/${x.id}.gba');
        await ensureGameFile(EmuStore.i, x);
      }
      await r.stop();
    });

    test('a game file that is not what its id says is refused and the game is marked as needing the file; the rest is added', () async {
      final roms = <Rom>[];
      for (var i = 1; i <= 2; i++) { roms.add(await EmuStore.i.importBytes('Game $i.gba', fakeRom(i))); }
      // damage the first game on the sender's disk after it was imported (the file is still sent consistently)
      final f = File('${emuA.path}/roms/${roms[0].id}.gba'); final b = f.readAsBytesSync(); b[100] ^= 0xFF; f.writeAsBytesSync(b);
      final r = Rig(); await r.init();
      final s = await r.link();
      final out = await queueArcadeBatch(s, share: r.fa);
      await until(() => r.fb.batches.isNotEmpty && r.fb.members(r.fb.batches.values.single).length == out.total);
      final inb = r.fb.batches.values.single;
      EmuStore.root = () async => emuB; EmuStore.i.fromJson({});
      await r.fb.acceptBatch(inb);
      await until(() => r.fb.batchProgress(inb).done == out.total);
      final msg = await mergeArcadeBatch(inb, share: r.fb);
      expect(msg, contains('did not arrive intact'));
      expect(File('${emuB.path}/roms/${roms[0].id}.gba').existsSync(), isFalse);
      expect(File('${emuB.path}/roms/${roms[1].id}.gba').existsSync(), isTrue);
      expect(EmuStore.i.roms.firstWhere((x) => x.id == roms[0].id).present, isFalse);
      expect(EmuStore.i.roms.firstWhere((x) => x.id == roms[1].id).present, isTrue);
      await r.stop();
    });

    test('a game file of the wrong size already here is replaced by the one that arrived; a good one is kept', () async {
      final (r, out, inb, roms) = await sendGames(games: 2);
      EmuStore.root = () async => emuB; EmuStore.i.fromJson({});
      Directory('${emuB.path}/roms').createSync(recursive: true);
      File('${emuB.path}/roms/${roms[0].id}.gba').writeAsBytesSync(List.filled(100, 1)); // truncated earlier
      File('${emuB.path}/roms/${roms[1].id}.gba').writeAsBytesSync(fakeRom(2)); // fine
      await r.fb.acceptBatch(inb);
      await until(() => r.fb.batchProgress(inb).done == out.total);
      final msg = await mergeArcadeBatch(inb, share: r.fb);
      expect(File('${emuB.path}/roms/${roms[0].id}.gba').lengthSync(), 4096);
      expect(msg, contains('1 already here'));
      await r.stop();
    });
  });

  group('console games (PS2, GameCube, Wii)', () {
    test('a linked PS2 game is offered with its file; the receiver puts it in its BlackBook folder and links it; BIOS is never sent', () async {
      final iso = File('${files.path}/Football.iso')..writeAsBytesSync(List.generate(3 * 1024 * 1024 + 17, (i) => (i * 31) & 255));
      ExtStore.i.games.add(ExtGame(id: 'X1', app: 'nethersx2', name: 'Football.iso', uri: 'content://sender/doc/Football.iso', size: iso.lengthSync()));
      ExtStore.i.games.add(ExtGame(id: 'X2', app: 'dolphin', name: 'Gone.rvz', uri: 'content://sender/doc/Gone.rvz', size: 9999));
      File('${await EmuStore.i.sysDir()}/scph1001.bin').writeAsBytesSync(List.filled(1024, 9));
      ArcadeTransfer.linkReadable = (u) async => !u.contains('Gone');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('bb/extemu'), (c) async {
        if (c.method == 'readChunk') {
          final a = c.arguments as Map; final off = (a['off'] as num).toInt(), len = a['len'] as int;
          final all = iso.openSync(); all.setPositionSync(off); final b = all.readSync(len); all.closeSync(); return Uint8List.fromList(b);
        }
        return null;
      });
      final inv = await EmuStore.i.arcadeInventory(games: true, consoles: true);
      expect(inv.count('ext'), 1);
      expect(inv.skipped, ['Gone.rvz'], reason: 'a game whose file cannot be opened is named, not silently dropped');
      expect(inv.items.any((i) => i.rel.startsWith('system/')), isFalse);
      expect((await EmuStore.i.arcadeInventory(games: true)).count('ext'), 0, reason: 'a Full transfer does not carry console games');

      final r = Rig(); await r.init();
      final s = await r.link();
      final out = await queueArcadeBatch(s, share: r.fa);
      await until(() => r.fb.batches.isNotEmpty && r.fb.members(r.fb.batches.values.single).length == out.total);
      final inb = r.fb.batches.values.single;
      EmuStore.root = () async => emuB; EmuStore.i.fromJson({}); ExtStore.i.games.clear();
      await r.fb.acceptBatch(inb);
      await until(() => r.fb.batchProgress(inb).done == out.total);
      // no BlackBook folder yet: the game waits, nothing is lost
      placeConsoleGame = (p, folder, name) async => null;
      var msg = await mergeArcadeBatch(inb, share: r.fb);
      expect(msg, contains('waiting'));
      expect(ExtStore.i.games, isEmpty);
      expect(r.fb.batches.length, 1, reason: 'the batch stays so the file is not lost');
      // a folder is set up: the file is copied in (the phone does it natively; here a copy) and linked
      String? placedFolder;
      placeConsoleGame = (p, folder, name) async {
        placedFolder = folder;
        final dest = File('${emuB.path}/BlackBook/$folder/$name')..createSync(recursive: true);
        await File(p).copy(dest.path); await File(p).delete();
        return {'uri': 'content://receiver/doc/$name', 'size': dest.lengthSync(), 'sha': 'abc'};
      };
      msg = await mergeArcadeBatch(inb, share: r.fb);
      expect(msg, contains('1 console game'));
      expect(placedFolder, 'Games/PS2');
      expect(ExtStore.i.games.single.app, 'nethersx2');
      expect(ExtStore.i.games.single.uri, 'content://receiver/doc/Football.iso');
      expect(File('${emuB.path}/BlackBook/Games/PS2/Football.iso').readAsBytesSync(), iso.readAsBytesSync(), reason: 'the whole file, byte for byte');
      expect(File('${emuB.path}/system').existsSync() && Directory('${emuB.path}/system').listSync().isNotEmpty, isFalse);
      expect(r.fb.batches, isEmpty);
      await r.stop();
    });
  });

  group('large files', () {
    test('a 6 GB game is offered and accepted between current phones (no 4 GB cap), the space check uses its whole size, and it streams in chunks', () async {
      final r = Rig(); await r.init();
      final s = await r.link();
      const big = 6 << 30;
      final src = BigSource(big);
      final t = await r.fa.offer(s, kind: 'file', name: 'Huge.iso', src: src, meta: const {});
      await until(() => r.fb.transfers.isNotEmpty);
      final inc = r.fb.transfers.values.single;
      expect(inc.size, big);
      expect(inc.state, TState.offered, reason: 'not refused as too big');
      // not enough room for all of it: refused before anything is written
      r.fb.freeBytes = (_) async => 5 << 30;
      await r.fb.accept(inc);
      expect(inc.state, isNot(TState.receiving));
      // room for it: it starts and arrives chunk by chunk
      r.fb.freeBytes = (_) async => 1 << 40;
      await r.fb.accept(inc);
      await until(() => inc.done > 2 * r.fb.chunk && src.reads > 2, 20000);
      expect(inc.done, lessThan(big));
      expect(t.size, big);
      await r.stop();
    });
  });
}
