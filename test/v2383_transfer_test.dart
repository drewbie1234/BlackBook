// v2.38.3: an offer must reach the other phone, ask for an answer, and show an honest state on both sides; the activity
// page must never go grey.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crew_drop.dart';
import 'package:fix_it/crew_join.dart';
import 'package:fix_it/crew_link_switch.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/crewsec/team2.dart' show MemorySecrets, SealedItem;
import 'package:fix_it/emu_link.dart' show CableLink;
import 'package:fix_it/file_share.dart';
import 'package:fix_it/incoming_offers.dart';
import 'package:fix_it/main.dart' show rootNavKey;
import 'package:fix_it/team.dart';
import 'package:fix_it/team_link.dart';

Future<void> settle([int n = 200]) async { for (var i = 0; i < n; i++) { await Future<void>.delayed(Duration.zero); } }
Future<void> until(bool Function() ok, [int ms = 10000]) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (!ok() && DateTime.now().isBefore(end)) { await Future<void>.delayed(const Duration(milliseconds: 10)); }
  if (!ok()) throw TestFailure('condition not met in $ms ms');
}
/// Real time passes for the in-memory link, so wait for a widget by pumping between real delays (slow CI workers).
Future<void> pumpUntil(WidgetTester tester, Finder f, [int ms = 15000]) async {
  await tester.runAsync(() async {
    final end = DateTime.now().add(Duration(milliseconds: ms));
    while (f.evaluate().isEmpty && DateTime.now().isBefore(end)) { await Future<void>.delayed(const Duration(milliseconds: 25)); await tester.pump(const Duration(milliseconds: 50)); }
  });
  await tester.pump(const Duration(milliseconds: 400));
}
Future<void> down(CrewLink l) => l.stop().timeout(const Duration(seconds: 2), onTimeout: () {});

TeamStore phone(String name, [List<String> others = const []]) {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': 'M$name', 'team': 'T1', 'name': 'Team', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)),
    'members': [Member(id: 'M$name', name: name, updated: 1).toJson(), for (final o in others) Member(id: 'M$o', name: o, updated: 1).toJson()]}, restore: true);
  return s;
}

class Rig {
  late final CrewLink la, lb;
  late final FileShare fa, fb;
  late final Directory tmp;
  late final MemoryNetwork net;
  Future<void> init({FileShare? recv}) async {
    final a = phone('Ann', ['Bob']), b = phone('Bob', ['Ann']);
    net = MemoryNetwork();
    la = CrewLinkService.build(transports: [MemoryTransport(net, 'a', maxFrame: 600)], store: a, confirm: (s, c) async => true);
    lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b', maxFrame: 600)], store: b, confirm: (s, c) async => true);
    tmp = await Directory.systemTemp.createTemp('bb2383');
    fa = FileShare()..useHub(la)..chunk = 1000..partDir = () async => Directory('${tmp.path}/a');
    fb = (recv ?? FileShare())..useHub(lb)..chunk = 1000..partDir = () async => Directory('${tmp.path}/b');
    fb.saveHook = (p, n) async { final d = Directory('${tmp.path}/Received')..createSync(); await p.rename('${d.path}/$n'); return 'BlackBook/Received/$n'; };
    await la.start(); await lb.start(); await settle();
  }
  Future<LinkSession> link() async { final s = await la.connect(la.peers.values.single); await s.opened; await settle(); return s; }
  Future<void> stop() async { await down(la); await down(lb); }
  static List<String> texts(CrewLink h, [String? kind]) => [for (final e in h.log) if (kind == null || e.kind == kind) e.text];
}

Uint8List data(int n) => Uint8List.fromList(List.generate(n, (i) => (i * 7 + 3) & 255));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TeamLinkLog.file = () async => null;
    IncomingOffers.enabled = false;
  });
  tearDown(() { IncomingOffers.enabled = true; IncomingOffers.reset(); CrewLink.debugSink = null; });

  group('two-node send and accept', () {
    test('delivered confirmation, accept, bytes arrive, both activity logs tell the story', () async {
      final r = Rig(); await r.init();
      final s = await r.link();
      final got = <Transfer>[];
      r.fb.onIncomingOffer = got.add;
      final t = await r.fa.offer(s, kind: 'file', name: 'rota.pdf', src: BytesSource(data(4500)));
      expect(await r.fa.awaitDelivery(t), TState.delivered, reason: 'the other phone confirmed it has the offer');
      expect(TransfersCard.statusText(t).toLowerCase(), allOf(contains('delivered'), contains('accept')));
      expect(got, hasLength(1), reason: 'the receiver is told once, so it can ask');
      final inc = r.fb.transfers.values.single;
      expect(inc.state, TState.offered);
      await r.fb.accept(inc);
      await until(() => t.state == TState.done && inc.state == TState.done);
      expect(File('${r.tmp.path}/Received/rota.pdf').readAsBytesSync(), data(4500));
      final a = Rig.texts(r.la).join('\n'), b = Rig.texts(r.lb).join('\n');
      expect(a, contains('Offered')); expect(a, contains('rota.pdf')); expect(a, contains('has the offer'));
      try { await until(() => Rig.texts(r.la).join('\n').contains('Sent') && Rig.texts(r.lb).join('\n').contains('Received')); } catch (_) { fail('A:\n${Rig.texts(r.la).join('\n')}\nB:\n${Rig.texts(r.lb).join('\n')}'); }
      final a2 = Rig.texts(r.la).join('\n');
      expect(a, contains('accepted')); expect(a2, contains('Sent'));
      final b2 = Rig.texts(r.lb).join('\n');
      expect(b, contains('wants to send you')); expect(b, contains('You accepted')); expect(b2, contains('Received'));
      expect(Rig.texts(r.lb, 'transfer'), isNotEmpty, reason: 'transfer kind, so the activity page shows its own icon');
      await r.stop();
    });

    test('decline is logged on both sides and the sender sees it', () async {
      final r = Rig(); await r.init();
      final s = await r.link();
      final t = await r.fa.offer(s, kind: 'file', name: 'x.bin', src: BytesSource(data(100)));
      await r.fa.awaitDelivery(t);
      await r.fb.decline(r.fb.transfers.values.single);
      await until(() => t.state == TState.declined);
      expect(Rig.texts(r.lb).join('\n'), contains('You declined'));
      expect(Rig.texts(r.la).join('\n'), contains('declined'));
      await r.stop();
    });

    test('a second link to the same phone re-offers the same transfer, never a second copy, and it still completes', () async {
      final r = Rig(); await r.init();
      final s = await r.link();
      final t = await r.fa.offer(s, kind: 'file', name: 'a.bin', src: BytesSource(data(3000)));
      await r.fa.awaitDelivery(t);
      final s2 = await r.link();
      await settle(400);
      expect(r.fb.transfers.length, 1, reason: 'one transfer, whatever the number of links');
      final inc = r.fb.transfers.values.single;
      expect(inc.state, TState.offered);
      await r.fb.accept(inc);
      await until(() => t.state == TState.done && inc.state == TState.done);
      expect(s2, isNotNull);
      await r.stop();
    });
  });

  group('not delivered: queued, then sent again when the phone links', () {
    test('an offer on a closed link is queued with a reason, then arrives on the next link', () async {
      final r = Rig(); await r.init();
      final s = await r.link();
      await s.close().timeout(const Duration(seconds: 2), onTimeout: () {});
      await settle();
      final t = await r.fa.offer(s, kind: 'file', name: 'later.bin', src: BytesSource(data(800)));
      expect(t.state, TState.queued);
      expect(t.note, isNotEmpty);
      expect(Rig.texts(r.la).join('\n'), contains('Not delivered'));
      expect(r.fb.transfers, isEmpty);
      // the phone links again
      final s2 = await r.link();
      expect(s2, isNot(same(s)));
      await until(() => r.fb.transfers.isNotEmpty, 8000);
      await r.fa.awaitDelivery(t, wait: const Duration(seconds: 4));
      expect(t.state, TState.delivered);
      expect(r.fb.transfers.values.single.state, TState.offered);
      expect(Rig.texts(r.la).join('\n'), contains('again'));
      await r.fb.accept(r.fb.transfers.values.single);
      await until(() => t.state == TState.done);
      await r.stop();
    });

    test('a waiting offer whose link drops becomes queued and says so in the activity log', () async {
      final r = Rig(); await r.init();
      final s = await r.link();
      final t = await r.fa.offer(s, kind: 'file', name: 'drop.bin', src: BytesSource(data(300)));
      await r.fa.awaitDelivery(t);
      await s.close().timeout(const Duration(seconds: 2), onTimeout: () {});
      await until(() => t.state == TState.queued);
      expect(Rig.texts(r.la).join('\n'), contains('link dropped'));
      await r.stop();
    });
  });

  group('silent drops are now logged', () {
    test('an offer of a kind this version cannot take is written to the receiver log', () async {
      final r = Rig(); await r.init();
      final s = await r.link();
      await s.send('files', 'offer', {'id': 'zz1', 'k': 'hologram', 'n': 'q', 'z': 1});
      await settle(300);
      expect(Rig.texts(r.lb, 'error').join('\n'), contains('hologram'));
      await r.stop();
    });
    test('a message that throws while being read is traced, not swallowed', () async {
      final r = Rig(); await r.init();
      final s = await r.link();
      final lines = <String>[]; CrewLink.debugSink = lines.add;
      await s.send('files', 'offer', {'id': 7, 'k': 'file', 'n': 5, 'z': 'big', 'v': 2});
      await settle(300);
      expect(lines.join('\n') + Rig.texts(r.lb).join('\n'), anyOf(contains('could not be read'), contains('error')));
      await r.stop();
    });
  });

  group('Crew drop (small items) logs and asks too', () {
    test('sent, received and accepted or declined are in both activity logs; a queued item says why', () async {
      final net = MemoryNetwork();
      Future<TeamStore> tp(String name) async {
        final st = TeamStore()..persist = false;
        st.fromJson({'self': 'M$name', 'team': 'T$name', 'name': 'Team', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)), 'members': [Member(id: 'M$name', name: name, updated: 1).toJson()]}, restore: true);
        await st.initSec(store: MemorySecrets());
        return st;
      }
      final a = await tp('Ann'), b = await tp('Bob');
      await a.createTeam('Line 3');
      b.startJoin(await a.newInvite());
      final ha = CrewLinkService.build(transports: [MemoryTransport(net, 'a', maxFrame: 30000, bulkFrame: 30000)], store: a, confirm: (s, c) async => true);
      final hb = CrewLinkService.build(transports: [MemoryTransport(net, 'b', maxFrame: 30000, bulkFrame: 30000)], store: b, confirm: (s, c) async => true);
      final da = CrewDrop()..team = (() => a.team2)..dir = (() async => null);
      final db = CrewDrop()..team = (() => b.team2)..dir = (() async => null);
      da.useHub(ha); db.useHub(hb);
      final seen = <DropIn>[]; db.onIncoming = seen.add;
      await ha.start(); await hb.start(); await settle();
      var s = await ha.connect(ha.peers.values.firstWhere((p) => p.name == 'Bob')); try { await s.opened; } catch (_) {}
      await settle(600);
      await s.close().timeout(const Duration(seconds: 2), onTimeout: () {}); await settle();
      final it = await SealedItem.make(a.team2!, kind: 'photo', name: 'Leak', data: Uint8List.fromList([1, 2, 3]));
      expect(await da.send(it), 0);
      expect(Rig.texts(ha).join('\n'), contains('queued'), reason: 'the sender says it is waiting for them');
      s = await ha.connect(ha.peers.values.firstWhere((p) => p.name == 'Bob')); try { await s.opened; } catch (_) {}
      await settle(600);
      expect(seen.map((x) => x.name), ['Leak'], reason: 'the receiver is told, so it can ask on screen');
      expect(Rig.texts(ha).join('\n'), contains('Sent "Leak"'));
      expect(Rig.texts(hb).join('\n'), contains('sent you "Leak"'));
      db.landers['photo'] = (c, x) async => 'Photos';
      await db.accept(db.pending.single);
      expect(Rig.texts(hb).join('\n'), contains('You accepted "Leak"'));
      final it2 = await SealedItem.make(a.team2!, kind: 'photo', name: 'Other', data: Uint8List.fromList([4]));
      await da.send(it2); await settle(400);
      db.decline(db.pending.single);
      expect(Rig.texts(hb).join('\n'), contains('You declined "Other"'));
      await down(ha); await down(hb);
    });
  });

  group('activity page cannot go grey', () {
    testWidgets('live events of the same kind plus odd entries: no exception, errors reach the debug log', (tester) async {
      await tester.runAsync(() async { TeamLinkLog.lines.clear(); });
      final net = MemoryNetwork();
      final hub = CrewLinkService.build(transports: [MemoryTransport(net, 'a')], store: phone('Ann'), confirm: (s, c) async => true);
      CableLink.i.hub = hub;
      addTearDown(() { CableLink.i.hub = null; crewLinkTick.value++; });
      crewLinkTick.value++;
      await tester.binding.setSurfaceSize(const Size(412, 874));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(navigatorKey: rootNavKey, home: Builder(builder: (c) => Scaffold(body: TextButton(key: const Key('open'), onPressed: () => crewLinkLogPanel(c), child: const Text('open'))))));
      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
      expect(find.text('Nothing yet. Turn on Team Link to start.'), findsOneWidget);
      for (var i = 0; i < 40; i++) {
        hub.note(i.isEven ? 'transfer' : 'info', 'event $i');
        if (i % 7 == 0) await tester.pump();
      }
      hub.note('error', '');
      hub.note('weird-kind-that-does-not-exist', 'x' * 5000, fix: '');
      hub.note('transfer', 'line\nbreak\u0000nul', fix: 'fix ' * 300);
      hub.note('found', '🙂 emoji ünïcode');
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('cl_log')), findsOneWidget);
      // many more, scrolling while they arrive
      for (var i = 0; i < 60; i++) {
        hub.note('info', 'burst $i');
        await tester.pump(const Duration(milliseconds: 16));
        if (i == 20) await tester.drag(find.byKey(const Key('cl_log')), const Offset(0, -300));
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('cl_log')), findsOneWidget);
      await tester.drag(find.byKey(const Key('cl_log')), const Offset(0, 5000));
      await tester.pumpAndSettle();
      expect(find.textContaining('burst 59'), findsOneWidget, reason: 'newest on top');
      // a null entry in the row builder shows a placeholder, never a red/grey box
      final w = TeamLinkLogView.row(tester.element(find.byKey(const Key('cl_log'))), null, 3);
      expect(w, isA<ListTile>());
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => down(hub));
      TeamLinkLog.watchErrors();
    });

    testWidgets('a build error is written to the debug log', (tester) async {
      TeamLinkLog.watchErrors();
      TeamLinkLog.lines.clear();
      final h = FlutterError.onError;
      TeamLinkLog.watchErrors(); // a second call changes nothing
      expect(FlutterError.onError, same(h));
      FlutterError.reportError(FlutterErrorDetails(exception: StateError('boom in a row'), context: ErrorDescription('while building the activity page')));
      await tester.pump(const Duration(seconds: 3));
      tester.takeException();
      expect(TeamLinkLog.lines.join('\n'), contains('boom in a row'));
    });
  });

  group('the prompt', () {
    for (final size in [const Size(360, 800), const Size(412, 874), const Size(690, 840), const Size(800, 960)]) {
      testWidgets('an incoming offer asks Accept / No / Later on ${size.width.toInt()}x${size.height.toInt()}', (tester) async {
        IncomingOffers.enabled = true; IncomingOffers.reset();
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(MaterialApp(navigatorKey: rootNavKey, home: const Scaffold(body: Text('home'))));
        IncomingOffers.install();
        final r = Rig();
        await tester.runAsync(() async { await r.init(recv: FileShare.i); });
        final s = await tester.runAsync(() => r.link());
        final t = await tester.runAsync(() => r.fa.offer(s!, kind: 'file', name: 'a very long file name for the rota of the whole team in November.pdf', src: BytesSource(data(2000))));
        await tester.runAsync(() => until(() => FileShare.i.transfers.isNotEmpty, 15000));
        await pumpUntil(tester, find.byKey(const Key('offer_prompt')));
        expect(find.byKey(const Key('offer_prompt')), findsOneWidget);
        expect(find.byKey(const Key('offer_accept')), findsOneWidget);
        expect(find.byKey(const Key('offer_no')), findsOneWidget);
        expect(find.byKey(const Key('offer_later')), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'fits without overflow');
        // No
        await tester.tap(find.byKey(const Key('offer_no')));
        await tester.pumpAndSettle();
        await tester.runAsync(() => until(() => t!.state == TState.declined, 15000));
        expect(Rig.texts(r.la).join('\n'), contains('declined'));
        await tester.runAsync(() => r.stop());
        FileShare.i.transfers.clear();
      });
    }

    testWidgets('in the background it notifies, and asks when the app is back', (tester) async {
      IncomingOffers.enabled = true; IncomingOffers.reset();
      await tester.pumpWidget(MaterialApp(navigatorKey: rootNavKey, home: const Scaffold(body: Text('home'))));
      IncomingOffers.install();
      final notes = <String>[];
      var active = false;
      final oa = IncomingOffers.appActive, on = IncomingOffers.notify;
      IncomingOffers.appActive = () => active; IncomingOffers.notify = (t, x, id) async { notes.add('$t|$x'); };
      addTearDown(() { IncomingOffers.appActive = oa; IncomingOffers.notify = on; });
      final r = Rig();
      await tester.runAsync(() async { await r.init(recv: FileShare.i); });
      final s = await tester.runAsync(() => r.link());
      await tester.runAsync(() => r.fa.offer(s!, kind: 'file', name: 'later.pdf', src: BytesSource(data(500))));
      await tester.runAsync(() => until(() => FileShare.i.transfers.isNotEmpty, 15000));
      await tester.runAsync(() => until(() => notes.isNotEmpty, 15000));
      await tester.pump();
      expect(notes, hasLength(1));
      expect(notes.single, contains('Ann'));
      expect(notes.single, contains('later.pdf'));
      expect(find.byKey(const Key('offer_prompt')), findsNothing);
      // back in the app
      active = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpUntil(tester, find.byKey(const Key('offer_prompt')));
      expect(find.byKey(const Key('offer_prompt')), findsOneWidget);
      await tester.tap(find.byKey(const Key('offer_later')));
      await tester.pumpAndSettle();
      expect(FileShare.i.transfers.values.single.state, TState.offered, reason: 'Later keeps it waiting; nothing was accepted');
      await tester.runAsync(() => r.stop());
      FileShare.i.transfers.clear();
    });
  });
}
