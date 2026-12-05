// v2.38.4: a received backup is checked (size + SHA-256), renamed from <id>.part to its real .blackbook name, kept once,
// logged once, listed in Backups, and restorable in one tap; the receiver sees percent / MB / speed while it arrives.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/backups.dart';
import 'package:fix_it/bundle_io.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/crewsec/team2.dart' show MemorySecrets;
import 'package:fix_it/data.dart';
import 'package:fix_it/file_share.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/team_link.dart';
import 'package:fix_it/transfer_progress.dart';

Future<void> settle([int n = 200]) async { for (var i = 0; i < n; i++) { await Future<void>.delayed(Duration.zero); } }
Future<void> until(bool Function() ok, [int ms = 15000]) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (!ok() && DateTime.now().isBefore(end)) { await Future<void>.delayed(const Duration(milliseconds: 10)); }
  if (!ok()) throw TestFailure('condition not met in $ms ms');
}
Future<void> down(CrewLink l) => l.stop().timeout(const Duration(seconds: 2), onTimeout: () {});

Future<TeamStore> phone(String name) async {
  final st = TeamStore()..persist = false;
  st.fromJson({'self': 'M$name', 'team': 'T$name', 'name': 'Team', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)), 'members': [Member(id: 'M$name', name: name, updated: 1).toJson()]}, restore: true);
  await st.initSec(store: MemorySecrets());
  return st;
}

/// Two phones in one team with secured (v2) links, like the real thing: offers are signed and chunks are sealed.
class Rig {
  late final CrewLink la, lb;
  late final FileShare fa, fb;
  late final Directory tmp;
  Future<void> init() async {
    final a = await phone('Ann'), b = await phone('Bob');
    await a.createTeam('Line 3');
    b.startJoin(await a.newInvite());
    final net = MemoryNetwork();
    la = CrewLinkService.build(transports: [MemoryTransport(net, 'a', maxFrame: 30000, bulkFrame: 1 << 21)], store: a, confirm: (s, c) async => true);
    lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b', maxFrame: 30000, bulkFrame: 1 << 21)], store: b, confirm: (s, c) async => true);
    tmp = await Directory.systemTemp.createTemp('bb2384');
    fa = FileShare()..useHub(la)..partDir = () async => Directory('${tmp.path}/a');
    fb = FileShare()..useHub(lb)..partDir = () async => Directory('${tmp.path}/b');
    fb.freeBytes = (_) async => 1 << 40;
    await la.start(); await lb.start(); await settle();
    // the first link makes Bob a member; the next one is the normal secured link
    var s = await la.connect(la.peers.values.single); try { await s.opened; } catch (_) {}
    await settle(600);
    await s.close().timeout(const Duration(seconds: 2), onTimeout: () {}); await settle();
  }
  Future<LinkSession> link() async { final s = await la.connect(la.peers.values.single); try { await s.opened; } catch (_) {} await settle(600); expect(s.v2, isTrue, reason: 'secured link'); return s; }
  Future<void> stop() async { await down(la); await down(lb); try { await tmp.delete(recursive: true); } catch (_) {} }
  static List<String> texts(CrewLink h) => [for (final e in h.log) e.text];
  static int count(CrewLink h, String part) => texts(h).where((t) => t.contains(part)).length;
}

Uint8List data(int n, [int seed = 3]) => Uint8List.fromList(List.generate(n, (i) => (i * 7 + seed) & 255));
const _bundle = {'bb': 'bundle'};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory pp;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TeamLinkLog.file = () async => null;
    pp = await Directory.systemTemp.createTemp('bb2384pp');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (c) async => pp.path);
  });
  tearDown(() { TransferNotifier.reset(); TransferNotifier.appActive = () => true; });

  group('finalise: verify, rename, keep once', () {
    test('a received backup is checked, renamed to its real .blackbook name and the .part is gone', () async {
      final r = Rig(); await r.init();
      final s = await r.link();
      final bytes = data(2500000);
      final t = await r.fa.offer(s, kind: 'file', name: 'Full transfer.blackbook', src: BytesSource(bytes), meta: _bundle);
      await r.fa.awaitDelivery(t);
      final inc = r.fb.transfers.values.single;
      await r.fb.accept(inc);
      await until(() => inc.state == TState.done && t.state == TState.done);
      expect(inc.finalPath, endsWith('/done/Full transfer.blackbook'));
      expect(inc.savedAt, inc.finalPath);
      expect(File(inc.finalPath!).readAsBytesSync(), bytes, reason: 'complete and byte for byte');
      expect(File('${r.tmp.path}/b/${inc.id}.part').existsSync(), isFalse, reason: 'no .part left behind');
      expect(isReceivedBackup(inc), isTrue);
      expect(Rig.count(r.lb, 'size and checksum match'), 1);
      await r.stop();
    });

    test('the log says Received once and Sent once, even if "done", "accept" or the offer arrive again', () async {
      final r = Rig(); await r.init();
      final s = await r.link();
      final t = await r.fa.offer(s, kind: 'file', name: 'a.blackbook', src: BytesSource(data(3000)), meta: _bundle);
      await r.fa.awaitDelivery(t);
      final inc = r.fb.transfers.values.single;
      await r.fb.accept(inc);
      await until(() => inc.state == TState.done && t.state == TState.done);
      // an impatient second send of the same file, a second "done", a second "accept"
      final again = await r.fa.offer(s, kind: 'file', name: 'a.blackbook', src: BytesSource(data(3000)), meta: _bundle);
      expect(again, same(t));
      await s.send('files', 'done', {'id': t.id, 'z': 3000});
      await s.send('files', 'accept', {'id': t.id, 'from': 3000});
      await settle(400);
      expect(Rig.count(r.lb, 'Received "a.blackbook"'), 1);
      expect(Rig.count(r.la, 'Sent "a.blackbook"'), 1);
      expect(Rig.count(r.la, 'accepted "a.blackbook"'), 1);
      expect(Rig.count(r.lb, 'You accepted'), 1);
      expect(inc.state, TState.done);
      await r.stop();
    });

    test('a file that changed on the way fails the checksum, is removed and says so', () async {
      final r = Rig(); await r.init();
      final s = await r.link();
      final bytes = data(2500000);
      // on the last read, flip a byte of what the receiver already wrote: the size still matches, the checksum cannot
      final src = _TamperSource(bytes, () { final f = File('${r.tmp.path}/b/${r.fb.transfers.keys.single}.part'); final raf = f.openSync(mode: FileMode.append); raf.setPositionSync(10); raf.writeByteSync(0xEE); raf.closeSync(); });
      final t = await r.fa.offer(s, kind: 'file', name: 'bad.blackbook', src: src, meta: _bundle);
      await r.fa.awaitDelivery(t);
      final inc = r.fb.transfers.values.single;
      await r.fb.accept(inc);
      await until(() => inc.state == TState.failed);
      expect(inc.note, contains('did not arrive intact'));
      expect(inc.finalPath, isNull);
      expect(Directory('${r.tmp.path}/b/done').existsSync() ? Directory('${r.tmp.path}/b/done').listSync() : [], isEmpty);
      expect(File('${r.tmp.path}/b/${inc.id}.part').existsSync(), isFalse);
      expect(Rig.texts(r.lb).join('\n'), contains('failed the checksum'));
      await r.stop();
    });

    test('a name clash keeps both: "x.blackbook" and "x (1).blackbook"', () async {
      final r = Rig(); await r.init();
      final s = await r.link();
      for (final n in [1000, 1001]) {
        final t = await r.fa.offer(s, kind: 'file', name: 'x.blackbook', src: BytesSource(data(n)), meta: _bundle);
        await r.fa.awaitDelivery(t);
        final inc = r.fb.transfers.values.firstWhere((x) => x.size == n);
        await r.fb.accept(inc);
        await until(() => inc.state == TState.done);
      }
      final names = Directory('${r.tmp.path}/b/done').listSync().map((e) => e.path.split('/').last).toList()..sort();
      expect(names, ['x (1).blackbook', 'x.blackbook']);
      await r.stop();
    });

    test('the received file is a real backup: it opens from its final path with the PIN (restore reads this file)', () async {
      final job = Job('J-2384', 'DEMO-A101', 'Recv job', '—', '', [JobStep('Shot')]);
      jobs.add(job);
      addTearDown(() => jobs.removeWhere((j) => j.id == 'J-2384'));
      final b = await buildBundle(ShareTarget('job', 'Recv job', jobs: [job]));
      final sealed = await sealBundleArgon(b, pin: '4821');
      final r = Rig(); await r.init();
      final s = await r.link();
      final t = await r.fa.offer(s, kind: 'file', name: 'Full transfer.blackbook', src: BytesSource(sealed), meta: _bundle);
      await r.fa.awaitDelivery(t);
      final inc = r.fb.transfers.values.single;
      await r.fb.accept(inc);
      await until(() => inc.state == TState.done);
      final f = File(inc.finalPath!);
      expect(isFixit(await f.readAsBytes()), isTrue);
      final peek = await peekProtection(f);
      expect(peek.$2, isTrue, reason: 'asks for the PIN');
      final back = await openBundleFile(f, pin: '4821');
      expect(previewOf(back).counts['jobs'], 1);
      await back.close();
      await r.stop();
    });
  });

  group('the list of received files and stale cleanup', () {
    test('lists kept backups and old v2.38.3 ".part" backups; cleanup removes old junk, never a backup', () async {
      final r = Rig(); await r.init();
      final base = Directory('${r.tmp.path}/b')..createSync(recursive: true);
      final done = Directory('${base.path}/done')..createSync();
      File('${done.path}/Mine.blackbook').writeAsBytesSync([...ascii('FIXIT1'), ...List.filled(40, 1)]);
      final orphan = File('${base.path}/F408828343574a02.part')..writeAsBytesSync([...ascii('FIXIT1'), 3, ...List.filled(60, 2)]);
      final junk = File('${base.path}/Fjunk.part')..writeAsBytesSync(List.filled(50, 9));
      final l = await r.fb.receivedFiles();
      expect(l.map((x) => x.name), containsAll(['Mine.blackbook', 'Received backup (F4088…)']));
      expect(l.where((x) => x.orphan).length, 1);
      expect(l.any((x) => x.file.path == junk.path), isFalse);
      junk.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 9)));
      orphan.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 9)));
      await r.fb.cleanStale();
      expect(junk.existsSync(), isFalse);
      expect(orphan.existsSync(), isTrue, reason: 'a backup is never deleted by itself');
      await r.stop();
    });
  });

  group('Backups screen', () {
    for (final size in [const Size(360, 800), const Size(690, 840)]) {
      testWidgets('lists "Received from team" with Restore, Keep, Save/Share, Delete on ${size.width.toInt()}x${size.height.toInt()}', (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final base = Directory.systemTemp.createTempSync('bb2384ui');
        final done = Directory('${base.path}/done')..createSync();
        File('${done.path}/Full transfer.blackbook').writeAsBytesSync([...ascii('FIXIT1'), ...List.filled(40, 1)]);
        File('${base.path}/F408828343574a02.part').writeAsBytesSync([...ascii('FIXIT1'), 3, ...List.filled(60, 2)]);
        final old = FileShare.i.partDir;
        FileShare.i.partDir = () async => base;
        addTearDown(() { FileShare.i.partDir = old; try { base.deleteSync(recursive: true); } catch (_) {} });
        await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: const BackupsScreen()));
        final card = find.byKey(const Key('recv_Full transfer.blackbook'), skipOffstage: false);
        for (var i = 0; i < 400 && card.evaluate().isEmpty; i++) { await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50))); await tester.pump(const Duration(milliseconds: 50)); }
        final rl = await tester.runAsync(() => FileShare.i.receivedFiles());
        expect(rl!.length, 2, reason: 'both files found by the scan');
        for (var i = 0; i < 6 && card.evaluate().isEmpty; i++) { await tester.drag(find.byType(Scrollable).first, const Offset(0, -400)); await tester.pump(const Duration(milliseconds: 100)); }
        expect(find.textContaining('RECEIVED FROM TEAM · 2', skipOffstage: false), findsOneWidget);
        expect(card, findsOneWidget);
        expect(find.byKey(const Key('recv_F408828343574a02.part'), skipOffstage: false), findsOneWidget);
        await tester.ensureVisible(find.byKey(const Key('recv_Full transfer.blackbook')));
        await tester.tap(find.descendant(of: find.byKey(const Key('recv_Full transfer.blackbook')), matching: find.byType(PopupMenuButton<String>)));
        await tester.pump(const Duration(milliseconds: 500));
        for (final t in ['Restore', 'Keep in app', 'Save / Share', 'Delete']) { expect(find.text(t), findsWidgets); }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  group('progress', () {
    test('progressLine: percent, MB of MB, speed, time left', () {
      final t = Transfer(id: 'F1', kind: 'file', name: 'x.blackbook', size: 319 << 20, meta: const {}, incoming: true, peerId: 'p', peerName: 'E1', state: TState.receiving)..done = 134 << 20..rate = 31.5 * (1 << 20);
      final l = progressLine(t);
      expect(l, contains('42%'));
      expect(l, contains('134.0 MB of 319.0 MB'));
      expect(l, contains('31.5 MB/s'));
      expect(l, contains('about 6 s left'));
    });

    test('the receiver measures speed while chunks arrive', () async {
      final r = Rig(); await r.init();
      final s = await r.link();
      final t = await r.fa.offer(s, kind: 'file', name: 'speed.blackbook', src: BytesSource(data(6 << 20)), meta: _bundle);
      await r.fa.awaitDelivery(t);
      final inc = r.fb.transfers.values.single;
      final seen = <String>[];
      r.fb.addListener(() { if (inc.state == TState.receiving) seen.add(progressLine(inc)); });
      await r.fb.accept(inc);
      await until(() => inc.state == TState.done);
      expect(seen, isNotEmpty);
      expect(seen.any((x) => RegExp(r'^\d+% · [\d.]+ MB of 6\.0 MB').hasMatch(x)), isTrue);
      expect(inc.rate, greaterThanOrEqualTo(0));
      await r.stop();
    });

    for (final size in [const Size(360, 800), const Size(412, 874), const Size(690, 840), const Size(800, 960)]) {
      testWidgets('progress, done and failed bodies fit ${size.width.toInt()}x${size.height.toInt()}', (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final t = Transfer(id: 'F2', kind: 'file', name: 'A very long backup name for the whole line three team in November.blackbook', size: 319 << 20, meta: _bundle, incoming: true, peerId: 'p', peerName: 'E1', state: TState.receiving)..done = 134 << 20..rate = 31.5 * (1 << 20);
        Future<void> show() async {
          await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: TransferProgressBody(t: t, close: () {})))));
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
        await show();
        expect(find.byKey(const Key('tp_bar')), findsOneWidget);
        expect(find.textContaining('42%'), findsOneWidget);
        expect(find.byKey(const Key('tp_hide')), findsOneWidget);
        t.verifying = true;
        await show();
        expect(find.textContaining('Checking'), findsOneWidget);
        t..verifying = false..state = TState.done..finalPath = '/x/done/Full transfer.blackbook'..savedAt = '/x/done/Full transfer.blackbook';
        await show();
        expect(find.byKey(const Key('tp_restore')), findsOneWidget);
        expect(find.text('Restore from this backup'), findsOneWidget);
        expect(find.byKey(const Key('tp_keep')), findsOneWidget);
        expect(find.byKey(const Key('tp_save')), findsOneWidget);
        t..state = TState.failed..note = 'The file did not arrive intact. It was not kept.'..finalPath = null;
        await show();
        expect(find.textContaining('did not arrive'), findsWidgets);
        expect(find.byKey(const Key('tp_restore')), findsNothing);
      });
    }

    test('in the background: a progress notification, then a result notification', () async {
      final log = <String>[];
      TransferNotifier.appActive = () => false;
      TransferNotifier.progress = (id, t, x, m, v) async => log.add('p:$v:$t');
      TransferNotifier.notify = (t, x, id) async => log.add('n:$t');
      TransferNotifier.cancel = (id) async => log.add('c');
      TransferNotifier.install();
      final fs = FileShare.i;
      final t = Transfer(id: 'Fbg', kind: 'file', name: 'bg.blackbook', size: 1000, meta: _bundle, incoming: true, peerId: 'p', peerName: 'E1', state: TState.receiving)..done = 500;
      fs.transfers['Fbg'] = t;
      fs.notifyListeners();
      expect(log.single, 'p:50:Receiving bg.blackbook');
      t.done = 600; fs.notifyListeners();
      expect(log.length, 1, reason: 'updates are at most once a second');
      t..state = TState.done..finalPath = '/x/done/bg.blackbook'..done = 1000;
      fs.notifyListeners();
      expect(log, ['p:50:Receiving bg.blackbook', 'c', 'n:Received bg.blackbook']);
      fs.transfers.clear();
    });
  });
}

List<int> ascii(String s) => s.codeUnits;

/// Serves [bytes]; just before the final chunk is read it runs [beforeLast] (tests corrupt what the receiver wrote).
class _TamperSource implements FileSource {
  final Uint8List b; final void Function() beforeLast; bool _done = false;
  _TamperSource(this.b, this.beforeLast);
  @override int get size => b.length;
  @override
  Future<Uint8List> read(int off, int len) async {
    if (!_done && off + len >= b.length && off > 0) { _done = true; await Future<void>.delayed(const Duration(milliseconds: 300)); beforeLast(); }
    return Uint8List.sublistView(b, off, off + len > b.length ? b.length : off + len);
  }
}
