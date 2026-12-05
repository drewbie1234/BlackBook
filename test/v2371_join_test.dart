// v2.37.1: real-phone join failure. The joiner saw "Waiting for the admin to tap Allow" then, 1-3 s later,
// "The admin didn't add this phone", and the admin never saw an Allow card.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/crewsec/team2.dart';

Future<void> settle([int n = 400]) async { for (var i = 0; i < n; i++) { await Future<void>.delayed(Duration.zero); } }

Future<TeamStore> phone(String name, {String team = 'T1'}) async {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': 'M$name', 'team': team, 'name': 'Team', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)), 'members': [Member(id: 'M$name', name: name, updated: 1).toJson()]}, restore: true);
  await s.initSec(store: MemorySecrets());
  return s;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<(CrewLink, CrewLink, List<String>, Completer<bool>)> rig(TeamStore a, TeamStore b, {bool auto = true}) async {
    final net = MemoryNetwork();
    final asked = <String>[];
    final allow = Completer<bool>();
    final la = CrewLinkService.build(transports: [MemoryTransport(net, 'a')], store: a, confirm: (s, c) { asked.add('admin:${s.joinRequest != null}'); return allow.future; })..autoConnect = auto;
    final lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b')], store: b, confirm: (s, c) async { asked.add('joiner'); return true; })..autoConnect = auto;
    await la.start(); await lb.start();
    return (la, lb, asked, allow);
  }

  test('fresh join: the admin is asked, and the joiner waits for Allow (no "didn\'t add" before it)', () async {
    final a = await phone('Engineer 1', team: 'TA'), b = await phone('Phone', team: 'TB');
    await a.createTeam('Team Yellow');
    await b.createTeam('Own team');
    b.startJoin(await a.newInvite());
    final (la, lb, asked, allow) = await rig(a, b);
    await settle(1500);
    expect(lb.log.any((e) => e.text.contains('didn\'t add')), isFalse, reason: lb.log.map((e) => e.text).join(' | '));
    expect(asked, contains('admin:true'), reason: 'admin: ${la.log.map((e) => e.text).join(' | ')}');
    allow.complete(true);
    await settle(1500);
    expect(b.teamId, a.teamId, reason: lb.log.map((e) => e.text).join(' | '));
    await la.stop(); await lb.stop();
  });

  test('rejoin after leaving: the admin still lists the phone. It must still join', () async {
    final a = await phone('Engineer 1', team: 'TA'), b = await phone('Phone', team: 'TB');
    await a.createTeam('Team Yellow');
    await a.team2!.add(b.sec!.card); // admitted earlier, the phone then left / reset on its own
    b.startJoin(await a.newInvite());
    final (la, lb, asked, allow) = await rig(a, b);
    await settle(1500);
    if (!allow.isCompleted) allow.complete(true);
    await settle(1500);
    expect(b.teamId, a.teamId, reason: 'joiner: ${lb.log.map((e) => e.text).join(' | ')}\nadmin: ${la.log.map((e) => e.text).join(' | ')}');
    await la.stop(); await lb.stop();
  });

  test('real-phone shape: Nearby + Wi-Fi on both, both auto-connect, slow radio. Admin must be asked; no "didn\'t add"', () async {
    final a = await phone('Engineer 1', team: 'TA'), b = await phone('Phone', team: 'TB');
    await a.createTeam('Team Yellow');
    await b.createTeam('Own team');
    b.startJoin(await a.newInvite());
    final nn = MemoryNetwork(), wn = MemoryNetwork();
    final asked = <String>[];
    final allow = Completer<bool>();
    final la = CrewLinkService.build(transports: [MemoryTransport(nn, 'a', kind: 'nearby', delay: const Duration(milliseconds: 300)), MemoryTransport(wn, 'a', kind: 'wifi', delay: const Duration(milliseconds: 50))], store: a,
        confirm: (s, c) { asked.add('admin:${s.joinRequest != null}'); return allow.future; })..autoConnect = true;
    final lb = CrewLinkService.build(transports: [MemoryTransport(nn, 'b', kind: 'nearby', delay: const Duration(milliseconds: 300)), MemoryTransport(wn, 'b', kind: 'wifi', delay: const Duration(milliseconds: 50))], store: b,
        confirm: (s, c) async { asked.add('joiner'); await Future<void>.delayed(const Duration(milliseconds: 200)); return true; })..autoConnect = true;
    await la.start(); await lb.start();
    await Future<void>.delayed(const Duration(seconds: 4));
    final logs = 'joiner: ${lb.log.map((e) => e.text).join(' | ')}\nadmin: ${la.log.map((e) => e.text).join(' | ')}\nasked: $asked';
    expect(lb.log.any((e) => e.text.contains('didn\'t add')), isFalse, reason: logs);
    expect(asked, contains('admin:true'), reason: logs);
    allow.complete(true);
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(b.teamId, a.teamId, reason: logs);
    await la.stop(); await lb.stop();
  });

  test('after Allow on both phones a late second link (Wi-Fi) must not undo the join', () async {
    final a = await phone('Engineer 1', team: 'TA'), b = await phone('Phone', team: 'TB');
    await a.createTeam('Team Yellow');
    await b.createTeam('Own team');
    b.startJoin(await a.newInvite());
    final nn = MemoryNetwork(), wn = MemoryNetwork();
    final asked = <String>[];
    final la = CrewLinkService.build(transports: [MemoryTransport(nn, 'a', kind: 'nearby', delay: const Duration(milliseconds: 100)), MemoryTransport(wn, 'a', kind: 'wifi', delay: const Duration(milliseconds: 900))], store: a,
        confirm: (s, c) async { asked.add('admin'); await Future<void>.delayed(const Duration(milliseconds: 700)); return true; })..autoConnect = true;
    final lb = CrewLinkService.build(transports: [MemoryTransport(nn, 'b', kind: 'nearby', delay: const Duration(milliseconds: 100)), MemoryTransport(wn, 'b', kind: 'wifi', delay: const Duration(milliseconds: 900))], store: b,
        confirm: (s, c) async { asked.add('joiner'); await Future<void>.delayed(const Duration(milliseconds: 600)); return true; })..autoConnect = true;
    await la.start(); await lb.start();
    await Future<void>.delayed(const Duration(seconds: 5));
    final logs = 'joiner: ${lb.log.map((e) => e.text).join(' | ')}\nadmin: ${la.log.map((e) => e.text).join(' | ')}\nasked: $asked';
    expect(b.teamId, a.teamId, reason: logs);
    expect(b.joining, isNull, reason: logs);
    expect(asked.where((x) => x == 'admin').length, 1, reason: 'one Allow only. $logs');
    expect(la.log.any((e) => e.kind == 'joined'), isTrue, reason: logs);
    expect(lb.log.any((e) => e.kind == 'joined'), isTrue, reason: logs);
    await la.stop(); await lb.stop();
  });

  test('Allow was tapped on a link that then dropped: the retry joins WITHOUT showing the code again (was: code every ~10 s)', () async {
    final a = await phone('Engineer 1', team: 'TA'), b = await phone('Phone', team: 'TB');
    await a.createTeam('Team Yellow');
    final code = await a.newInvite();
    b.startJoin(code);
    await a.team2!.add(b.sec!.card); // approved on the earlier link
    a.team2!.useInvite(Invite.parse(code).id);
    final net = MemoryNetwork();
    final asked = <String>[];
    final la = CrewLinkService.build(transports: [MemoryTransport(net, 'a')], store: a, confirm: (s, c) async { asked.add('admin'); return true; })..autoConnect = true;
    final lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b')], store: b, confirm: (s, c) { asked.add('joiner'); return Completer<bool>().future; })..autoConnect = true;
    await la.start(); await lb.start();
    await Future<void>.delayed(const Duration(seconds: 2));
    final logs = 'joiner: ${lb.log.map((e) => e.text).join(' | ')}\nadmin: ${la.log.map((e) => e.text).join(' | ')}\nasked: $asked';
    expect(b.teamId, a.teamId, reason: logs);
    expect(lb.sessions.any((x) => x.state == SessionState.open), isTrue, reason: 'open without a second tap. $logs');
    expect(la.log.any((e) => e.text.contains('already allowed')), isTrue, reason: 'admin logs the retry. $logs');
    expect(la.log.any((e) => e.kind == 'joined'), isTrue, reason: 'admin got the ack. $logs');
    await la.stop(); await lb.stop();
  });
}
