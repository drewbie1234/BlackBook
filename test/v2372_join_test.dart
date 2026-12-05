// v2.37.2: join as a strict single attempt over Nearby. Real phones showed Nearby + Wi-Fi links at once,
// two codes ("Codes didn't match" though the user tapped match) and disconnect loops.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/team_screen.dart' show crewConfirm;
import 'package:fix_it/crew_join.dart' show linkPhase, JoinPhase;
import 'package:fix_it/crewsec/team2.dart';

Future<TeamStore> phone(String name, {String team = 'T1'}) async {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': 'M$name', 'team': team, 'name': 'Team', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)), 'members': [Member(id: 'M$name', name: name, updated: 1).toJson()]}, restore: true);
  await s.initSec(store: MemorySecrets());
  return s;
}

class _NullConn implements LinkConn {
  @override String get peerName => 'x';
  @override Stream<Uint8List> get frames => const Stream.empty();
  @override Future<void> send(Uint8List f) async {}
  @override Future<void> close() async {}
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> run({Object? wifiFail}) async {
    final a = await phone('Engineer 1', team: 'TA'), b = await phone('Phone', team: 'TB');
    await a.createTeam('Team Yellow');
    b.startJoin(await a.newInvite());
    final nN = MemoryNetwork(), nW = MemoryNetwork();
    final aN = MemoryTransport(nN, 'a', kind: 'nearby', delay: const Duration(milliseconds: 40)), aW = MemoryTransport(nW, 'a2', kind: 'wifi');
    final bN = MemoryTransport(nN, 'b', kind: 'nearby', delay: const Duration(milliseconds: 300)), bW = MemoryTransport(nW, 'b2', kind: 'wifi', failStart: wifiFail);
    final adminCodes = <String>[], joinerCodes = <String>[];
    final la = CrewLinkService.build(transports: [aN, aW], store: a, confirm: (s, c) async {
      adminCodes.add(c); await Future<void>.delayed(const Duration(seconds: 3)); return true; // slow Allow
    })..autoConnect = true;
    final lb = CrewLinkService.build(transports: [bN, bW], store: b, confirm: (s, c) async { joinerCodes.add(c); return true; })..autoConnect = true;
    // both phones discover each other on both transports at the same moment
    await Future.wait([la.start(), lb.start()]);
    for (var i = 0; i < 8; i++) { aN.rediscover(); bN.rediscover(); aW.rediscover(); bW.rediscover(); await Future<void>.delayed(const Duration(milliseconds: 250)); }
    await Future<void>.delayed(const Duration(seconds: 4));
    final logs = 'joiner: ${lb.log.map((e) => e.text).join(' | ')}\nadmin: ${la.log.map((e) => e.text).join(' | ')}\ncodes a=$adminCodes b=$joinerCodes';
    expect(b.teamId, a.teamId, reason: logs);
    expect(adminCodes.length, 1, reason: 'one Allow card. $logs');
    expect(joinerCodes, adminCodes, reason: 'the same code on both. $logs');
    expect(bW.connects, 0, reason: 'no Wi-Fi during a join. $logs');
    expect(bN.connects, 1, reason: 'exactly one attempt. $logs');
    expect([...la.log, ...lb.log].any((e) => e.text.contains('didn\'t match') || e.text.contains('didn\'t add')), isFalse, reason: logs);
    expect(lb.log.any((e) => e.kind == 'joined') && la.log.any((e) => e.kind == 'joined'), isTrue, reason: logs);
    await la.stop(); await lb.stop();
  }

  test('Nearby + Wi-Fi found at once, repeated discoveries, slow Allow: one attempt, one code, joined', () => run());
  test('Wi-Fi off on the joiner: Nearby still joins', () => run(wifiFail: 'Wi-Fi is off'));

  testWidgets('a closing card closes only itself: the other card keeps its own code and answer', (t) async {
    final store = await t.runAsync(() => phone('Engineer 1'));
    final hub = CrewLinkService.build(transports: const [], store: store!, confirm: (s, c) async => false);
    LinkSession mk() => LinkSession(_NullConn(), hub.identity(), 1024, hub)..state = SessionState.confirm..mode = LinkMode.join..peerName = 'Engineer 1';
    final sA = mk(), sB = mk();
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) { ctx = c; return const SizedBox(); })));
    bool? ra, rb;
    crewConfirm(ctx, 'Engineer 1', '1111', sA).then((v) => ra = v);
    await t.pumpAndSettle();
    crewConfirm(ctx, 'Engineer 1', '2222', sB).then((v) => rb = v);
    await t.pumpAndSettle();
    sA.state = SessionState.closed; // the first link dropped
    await t.pump(const Duration(seconds: 2)); await t.pumpAndSettle();
    expect(ra, isFalse);
    expect(rb, isNull, reason: 'card B must still be open');
    expect(find.text('2 2 2 2'), findsOneWidget);
    await t.tap(find.byKey(const Key('link_ok')));
    await t.pumpAndSettle();
    expect(rb, isTrue);
    sB.state = SessionState.closed;
    await t.pump(const Duration(seconds: 2));
  });

  test('screen recording: disconnected, Retry, Wi-Fi times out, code shows later. Wi-Fi never ends the join; status follows the live link', () async {
    final a = await phone('Engineer 1', team: 'TA'), b = await phone('Phone', team: 'TB');
    await a.createTeam('Team Yellow');
    b.startJoin(await a.newInvite());
    final nN = MemoryNetwork(), nW = MemoryNetwork();
    final aN = MemoryTransport(nN, 'a', kind: 'nearby'), aW = MemoryTransport(nW, 'a2', kind: 'wifi');
    final bN = MemoryTransport(nN, 'b', kind: 'nearby', delay: const Duration(seconds: 2));
    final bW = MemoryTransport(nW, 'b2', kind: 'wifi', delay: const Duration(milliseconds: 700), connectError: 'SocketException: Connection timed out (10.103.220.32 port 47812)');
    var dropFirst = true;
    final admin = <(LinkSession, String)>[], joiner = <(LinkSession, String)>[];
    final la = CrewLinkService.build(transports: [aN, aW], store: a, confirm: (s, c) async {
      admin.add((s, c));
      if (dropFirst) { dropFirst = false; await s.close(); return false; } // "Engineer 1: disconnected" on the joiner
      await Future<void>.delayed(const Duration(seconds: 3)); return true;
    })..autoConnect = true;
    final lb = CrewLinkService.build(transports: [bN, bW], store: b, confirm: (s, c) async { joiner.add((s, c)); return true; })..autoConnect = true;
    await Future.wait([la.start(), lb.start()]);
    await Future<void>.delayed(const Duration(seconds: 3));
    expect(lb.log.any((e) => e.text.contains('disconnected')), isTrue, reason: lb.log.map((e) => e.text).join(' | '));
    final failedWhileLive = <String>[];
    lb.addListener(() { final (p, t, _) = linkPhase(lb); if (p == JoinPhase.failed && lb.joinBusy) failedWhileLive.add(t); });
    await lb.retryNow();
    for (var i = 0; i < 6; i++) { bW.rediscover(); bN.rediscover(); await Future<void>.delayed(const Duration(milliseconds: 300)); }
    await Future<void>.delayed(const Duration(seconds: 6));
    final logs = 'joiner: ${lb.log.map((e) => e.text).join(' | ')}\nadmin: ${la.log.map((e) => e.text).join(' | ')}';
    expect(bW.connects, 0, reason: 'no Wi-Fi during a join. $logs');
    expect(lb.log.any((e) => e.text.contains('SocketException')), isFalse, reason: logs);
    expect(failedWhileLive, isEmpty, reason: 'status said failed while a link was live. $logs');
    expect(b.teamId, a.teamId, reason: logs);
    // every code the joiner was shown belongs to its own session, and matches the admin's code for that link
    final last = joiner.last;
    expect(admin.last.$2, last.$2, reason: logs);
    expect(joiner.map((e) => e.$1).toSet().length, joiner.length, reason: 'one code card per session');
    await la.stop(); await lb.stop();
  });
}
