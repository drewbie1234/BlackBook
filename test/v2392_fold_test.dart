// v2.39.2: folding the phone (or any rebuild / resume) in the middle of a transfer never asks again, never freezes the app, and
// Cancel / No is final on both phones: a cancelled or refused transfer is never offered again by the retry queue.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/app_log.dart';
import 'package:fix_it/arcade_transfer.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/emu_store.dart';
import 'package:fix_it/file_share.dart';
import 'package:fix_it/incoming_offers.dart';
import 'package:fix_it/main.dart' show rootNavKey;
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/team_link.dart';
import 'package:fix_it/transfer_progress.dart';
import 'package:fix_it/vault.dart';
import 'v239_transfer_test.dart' show Rig, HookSource, fakeRom, settle;

Future<void> until(bool Function() ok, [int ms = 12000]) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (!ok() && DateTime.now().isBefore(end)) { await Future<void>.delayed(const Duration(milliseconds: 10)); }
  if (!ok()) throw TestFailure('condition not met in $ms ms\n${StackTrace.current.toString().split('\n').where((l) => l.contains('v2392')).take(3).join('\n')}');
}

Uint8List data(int n) => Uint8List.fromList(List.generate(n, (i) => (i * 7 + 3) & 255));

Future<void> pumpUntil(WidgetTester tester, bool Function() ok, [int ms = 30000]) async {
  await tester.runAsync(() async {
    final end = DateTime.now().add(Duration(milliseconds: ms));
    while (!ok() && DateTime.now().isBefore(end)) { await Future<void>.delayed(const Duration(milliseconds: 25)); await tester.pump(const Duration(milliseconds: 50)); }
  });
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory pp, emuA;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    TeamLinkLog.file = () async => null;
    pp = Directory.systemTemp.createTempSync('bb2392pp');
    emuA = Directory.systemTemp.createTempSync('bb2392A');
    VaultStore.i.lock(); VaultStore.i.entries.clear(); VaultStore.i.links.clear(); VaultStore.i.isSetUp = false;
    EmuStore.root = () async => emuA;
    EmuStore.i.fromJson({});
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

  Future<void> seedArcade({int games = 4}) async {
    for (var i = 1; i <= games; i++) {
      final r = await EmuStore.i.importBytes('Game $i.gba', fakeRom(i));
      File(await EmuStore.i.sramPath(r)).writeAsBytesSync(List.filled(300 + i, i));
      File(await EmuStore.i.statePath(r, 1)).writeAsBytesSync(List.filled(500 + i, i));
    }
  }

  /// Ann (fa) sends to Bob (fb). [prompts] counts every time Bob's phone would ask about an incoming offer.
  Future<(Rig, LinkSession)> pair({FileShare? receiver}) async {
    final r = Rig(); await r.init(receiver: receiver);
    r.fa.chunk = 4000;
    r.fb.saveHook = (p, n) async { final d = Directory('${r.tmp.path}/Received')..createSync(); await p.rename('${d.path}/$n'); return 'BlackBook/Received/$n'; };
    return (r, await r.link());
  }

  group('the same offer or accept twice, resume from the byte offset', () {
    test('a duplicate accept and a duplicate offer in the middle of a transfer change nothing: no new question, the file arrives whole', () async {
      final (r, s) = await pair();
      var prompts = 0; r.fb.onIncomingOffer = (_) => prompts++;
      final bytes = data(5 << 20);
      final gate = Completer<void>();
      final t = await r.fa.offer(s, kind: 'file', name: 'dup.bin', src: HookSource(BytesSource(bytes), (off, len) async { if (off >= 2 << 20 && !gate.isCompleted) await gate.future; return null; }));
      await until(() => r.fb.transfers.isNotEmpty && prompts >= 1);
      final inc = r.fb.transfers.values.single;
      await until(() => prompts == 1);
      await r.fb.accept(inc);
      await until(() => inc.state == TState.receiving && inc.done >= 1 << 20);
      await r.fb.accept(inc);                                                   // a second accept (the old "keeps sending an accept")
      await r.fa.offer(s, kind: 'file', name: 'dup.bin', src: t.src, idOverride: t.id); // and a second offer, as a retry would
      await settle(100);
      expect(prompts, 1, reason: 'an offer that is already accepted and arriving never asks again');
      expect(inc.state, TState.receiving);
      gate.complete();
      await until(() => inc.state == TState.done);
      expect(File('${r.tmp.path}/Received/dup.bin').readAsBytesSync(), bytes);
      expect(prompts, 1);
      await r.stop();
    });

    test('the link drops half way: it says "Transfer stopped", carries on from the bytes already there, and never asks again', () async {
      final (r, s) = await pair();
      var prompts = 0; r.fb.onIncomingOffer = (_) => prompts++;
      final bytes = data(5 << 20);
      var dropped = false, relinked = false;
      final after = <int>[];
      final t = await r.fa.offer(s, kind: 'file', name: 'resume.bin', src: HookSource(BytesSource(bytes), (off, len) async {
        if (relinked) after.add(off);
        if (!dropped && off >= 2 << 20) { dropped = true; await s.close().timeout(const Duration(seconds: 2), onTimeout: () {}); }
        return null;
      }));
      await until(() => r.fb.transfers.isNotEmpty && prompts >= 1);
      final inc = r.fb.transfers.values.single;
      await r.fb.accept(inc);
      await until(() => dropped);
      await until(() => inc.state == TState.paused);
      expect(inc.note, contains('Transfer stopped'));
      final part = File('${r.tmp.path}/b/${inc.id}.part');
      final have = part.lengthSync();
      expect(have, greaterThan(0)); expect(have, lessThan(bytes.length));
      relinked = true;
      await r.link();
      await until(() => inc.state == TState.done);
      expect(File('${r.tmp.path}/Received/resume.bin').readAsBytesSync(), bytes);
      expect(t.from0, greaterThanOrEqualTo(have), reason: 'continued from the byte offset, not from the start');
      expect(t.from0, greaterThan(0));
      expect(prompts, 1, reason: 'no new invite');
      expect(t.state, TState.done);
      await r.stop();
    });

    test('an accepted transfer is remembered on disk: a restarted phone does not ask again, and a refused one stays refused', () async {
      final (r, s) = await pair();
      final t = await r.fa.offer(s, kind: 'file', name: 'keep.bin', src: HookSource(BytesSource(data(5 << 20)), (off, len) async { await Future<void>.delayed(const Duration(milliseconds: 5)); return null; }));
      final t2 = await r.fa.offer(s, kind: 'file', name: 'no.bin', src: BytesSource(data(2000)));
      await until(() => r.fb.transfers.length == 2);
      await r.fb.accept(r.fb.transfers[t.id]!);
      await r.fb.decline(r.fb.transfers[t2.id]!);
      final restarted = FileShare()..partDir = () async => Directory('${r.tmp.path}/b');
      expect(await restarted.wasAccepted(id: t.id), isTrue);
      expect(await restarted.isDead(id: t2.id), isTrue);
      expect(await restarted.isDead(id: t.id), isFalse);
      await until(() => r.fb.transfers[t.id]!.state == TState.done);
      expect(await FileShare().wasAccepted(id: t.id), isFalse, reason: 'only forgotten once a different instance has a different folder');
      await r.stop();
    });
  });

  group('Cancel and No are final, on both phones', () {
    test('the sender cancels while the link is down: the cancel is delivered when it links again and the retry queue never re-offers', () async {
      final (r, s) = await pair();
      var prompts = 0; r.fb.onIncomingOffer = (_) => prompts++;
      final t = await r.fa.offer(s, kind: 'file', name: 'gone.bin', src: BytesSource(data(30000)));
      await until(() => r.fb.transfers.isNotEmpty && prompts >= 1);
      final inc = r.fb.transfers.values.single;
      expect(prompts, 1);
      await s.close().timeout(const Duration(seconds: 2), onTimeout: () {});
      await until(() => t.state == TState.queued || t.state == TState.paused || t.state == TState.waiting && t.s?.state != SessionState.open);
      await r.fa.cancel(t);
      expect(t.state, TState.declined); expect(t.cancelPending, isTrue);
      await r.link();                                    // the 1-hour retry queue runs here
      await until(() => inc.state == TState.declined);
      await settle(300);
      expect(prompts, 1, reason: 'no second invite after a cancel');
      expect(r.fb.transfers.length, 1);
      expect(inc.note, contains('Cancelled'));
      expect(t.cancelPending, isFalse);
      expect(t.state, TState.declined);
      await r.stop();
    });

    test('the receiver says No: a re-offer of the same transfer is ignored without a prompt, and the sender stops retrying', () async {
      final (r, s) = await pair();
      var prompts = 0; r.fb.onIncomingOffer = (_) => prompts++;
      final bytes = data(5000);
      final t = await r.fa.offer(s, kind: 'file', name: 'refused.bin', src: BytesSource(bytes));
      await until(() => r.fb.transfers.isNotEmpty && prompts >= 1);
      final inc = r.fb.transfers.values.single;
      await r.fb.decline(inc);
      await until(() => t.state == TState.declined);
      // what the retry queue does, after a drop and a relink
      await r.fa.offer(s, kind: 'file', name: 'refused.bin', src: BytesSource(bytes), idOverride: t.id);
      await settle(300);
      expect(prompts, 1, reason: 'a refused transfer is never asked about again');
      expect(inc.state, TState.declined);
      expect(r.fb.transfers.length, 1);
      expect(r.fa.transfers[t.id]!.state, TState.declined, reason: 'the sender was told, so it drops the offer from its queue');
      final s2 = await r.link();
      await settle(300);
      expect(prompts, 1);
      // only a fresh, user-started Send creates a new offer
      final fresh = await r.fa.offer(s2, kind: 'file', name: 'refused.bin', src: BytesSource(bytes));
      expect(fresh.id, isNot(t.id));
      await until(() => r.fb.transfers.length == 2);
      expect(prompts, 2);
      expect(r.fb.transfers[fresh.id]!.state, TState.offered);
      await r.stop();
    });

    test('the receiver cancels half way: the partial file is removed, the sender stops, and a re-offer is ignored', () async {
      final (r, s) = await pair();
      var prompts = 0; r.fb.onIncomingOffer = (_) => prompts++;
      final gate = Completer<void>();
      final bytes = data(5 << 20);
      final t = await r.fa.offer(s, kind: 'file', name: 'half.bin', src: HookSource(BytesSource(bytes), (off, len) async { if (off >= 2 << 20 && !gate.isCompleted) await gate.future; return null; }));
      await until(() => r.fb.transfers.isNotEmpty && prompts >= 1);
      final inc = r.fb.transfers.values.single;
      await r.fb.accept(inc);
      await until(() => inc.state == TState.receiving && inc.done >= 1 << 20);
      await r.fb.cancel(inc);
      await until(() => t.state == TState.declined);
      gate.complete();
      await settle(300);
      expect(File('${r.tmp.path}/b/${inc.id}.part').existsSync(), isFalse);
      await r.fa.offer(s, kind: 'file', name: 'half.bin', src: BytesSource(bytes), idOverride: t.id);
      await settle(300);
      expect(prompts, 1);
      expect(inc.state, TState.declined);
      expect(File('${r.tmp.path}/Received/half.bin').existsSync(), isFalse);
      await r.stop();
    });
  });

  group('an Arcade batch', () {
    Future<(Rig, LinkSession, Batch, Batch)> startBatch({FileShare? receiver}) async {
      await seedArcade();
      final (r, s) = await pair(receiver: receiver);
      final out = await queueArcadeBatch(s, share: r.fa);
      await until(() => r.fb.batches.values.isNotEmpty && r.fb.members(r.fb.batches.values.single).length == out.total);
      return (r, s, out, r.fb.batches.values.single);
    }

    test('Cancel transfer on the receiver ends the whole batch for both: nothing is re-offered after the link comes back', () async {
      final (r, s, out, inb) = await startBatch();
      var prompts = 0; r.fb.onIncomingOffer = (_) => prompts++;
      await r.fb.acceptBatch(inb);
      await until(() => r.fb.batchProgress(inb).done >= 2);
      await r.fb.cancelBatch(inb);
      await until(() => r.fa.members(out).every((t) => t.state == TState.declined || t.state == TState.done));
      await s.close().timeout(const Duration(seconds: 2), onTimeout: () {});
      await r.link();
      await settle(400);
      expect(prompts, 0);
      expect(r.fb.transfers.values.where((t) => t.state == TState.offered || t.state == TState.receiving), isEmpty);
      expect(r.fa.members(out).where((t) => t.state == TState.sending || t.state == TState.waiting), isEmpty);
      expect(await r.fb.isDead(batch: inb.id), isTrue);
      await r.stop();
    });

    test('Cancel transfer on the sender ends it on the receiver too', () async {
      final (r, s, out, inb) = await startBatch();
      await r.fb.acceptBatch(inb);
      await until(() => r.fb.batchProgress(inb).done >= 2);
      await r.fa.cancelBatch(out);
      await until(() => r.fb.members(inb).every((t) => t.state == TState.declined || t.state == TState.done));
      expect(out.declined, isTrue);
      expect(r.fb.members(inb).where((t) => t.state == TState.receiving), isEmpty);
      await r.stop();
    });

    for (final size in [const Size(360, 800), const Size(412, 874), const Size(690, 840), const Size(800, 960)]) {
      testWidgets('folding mid-batch at ${size.width.toInt()}x${size.height.toInt()}: repeated pause/resume, a link drop and a relink never show a second prompt and never freeze', (tester) async {
        IncomingOffers.enabled = true; IncomingOffers.reset();
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(MaterialApp(navigatorKey: rootNavKey, home: const Scaffold(body: Text('home'))));
        IncomingOffers.install();
        void fold() {
          final b = tester.binding;
          b.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          b.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
          b.handleAppLifecycleStateChanged(AppLifecycleState.paused);
          b.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
          b.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          b.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        }
        late Rig r; late LinkSession s; late Batch out; late Batch inb;
        var dropped = false;
        await tester.runAsync(() async {
          await seedArcade();
          final p = await pair(receiver: FileShare.i);
          r = p.$1; s = p.$2;
          out = await queueArcadeBatch(s, share: r.fa);
          await until(() => r.fb.batches.values.isNotEmpty && r.fb.members(r.fb.batches.values.single).length == out.total);
          inb = r.fb.batches.values.single;
          // slow one file down and drop the link there
          final t7 = r.fa.members(out).firstWhere((t) => t.meta['bi'] == 7);
          final inner = t7.src!;
          t7.src = HookSource(inner, (off, len) async { if (!dropped) { dropped = true; await s.close().timeout(const Duration(seconds: 2), onTimeout: () {}); } return null; });
        });
        await pumpUntil(tester, () => find.byKey(const Key('offer_prompt')).evaluate().isNotEmpty);
        expect(find.byKey(const Key('offer_prompt')), findsOneWidget, reason: 'one question for the whole batch');
        fold(); fold();                                                  // the Fold closes and opens while the question is up
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('offer_prompt')), findsOneWidget, reason: 'still one, and the app did not spin');
        await tester.tap(find.byKey(const Key('offer_accept')));
        await tester.pump(); await tester.pump(const Duration(seconds: 1));
        fold();                                                          // the members that are still waiting are not new offers
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('offer_prompt')), findsNothing);
        await pumpUntil(tester, () => dropped, 30000);
        expect(dropped, isTrue);
        fold();
        expect(find.byKey(const Key('offer_prompt')), findsNothing);
        await tester.runAsync(() async { await r.link(); });             // the link is back (it may already be)
        fold();
        await pumpUntil(tester, () => r.fb.batchProgress(inb).done == out.total, 60000);
        fold();
        await tester.pump(const Duration(milliseconds: 300));
        expect(r.fb.batchProgress(inb).done, out.total);
        expect(find.byKey(const Key('offer_prompt')), findsNothing, reason: 'never asked a second time');
        expect(r.fb.transfers.values.where((t) => t.state == TState.declined), isEmpty);
        expect(tester.takeException(), isNull);
        await tester.runAsync(() => r.stop());
        FileShare.i.transfers.clear(); FileShare.i.batches.clear();
      });
    }
  });

  group('crash log', () {
    test('an error nobody caught is written to the app debug log with its stack', () async {
      final dir = Directory.systemTemp.createTempSync('bb2392log');
      AppLog.file = () async => File('${dir.path}/applog.txt');
      AppLog.lines.clear();
      await AppLog.error('crash', StateError('froze here'), StackTrace.current, where: 'uncaught');
      expect(AppLog.lines.join('\n'), contains('froze here'));
    });
  });
}
