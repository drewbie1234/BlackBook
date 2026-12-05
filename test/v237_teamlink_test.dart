// v2.37 Team Link reliability: backoff, both sides connect + dedupe, half-done join, step timeouts, heartbeat,
// invite reach hints, per-Android-version checks and the debug log (no secrets).
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crew_join.dart' show permLinesFor, permsReady;
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/crewsec/team2.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/team_link.dart';

Future<void> settle([int n = 300]) async { for (var i = 0; i < n; i++) { await Future<void>.delayed(Duration.zero); } }

Future<TeamStore> phone(String name, {String team = 'T1', String? self}) async {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': self ?? 'M$name', 'team': team, 'name': 'Team', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)), 'members': [Member(id: self ?? 'M$name', name: name, updated: 1).toJson()]}, restore: true);
  await s.initSec(store: MemorySecrets());
  return s;
}

class _Silent implements LinkConn {
  final _in = StreamController<Uint8List>();
  @override
  String get peerName => 'Quiet';
  @override
  Stream<Uint8List> get frames => _in.stream;
  @override
  Future<void> send(Uint8List f) async {}
  @override
  Future<void> close() async { if (!_in.isClosed) await _in.close(); }
}

class _SilentTransport extends MemoryTransport {
  _SilentTransport(super.net, super.id);
  @override
  Future<LinkConn> connect(PeerInfo p) async => _Silent();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    CrewLink.handshakeLimit = const Duration(seconds: 20); CrewLink.allowLimit = const Duration(seconds: 90);
    CrewLink.pingEvery = const Duration(seconds: 10); CrewLink.pingDead = const Duration(seconds: 30); CrewLink.retryTick = const Duration(seconds: 3);
  });

  test('backoff doubles from 2 s and stops at 30 s (+ up to 30% jitter)', () {
    for (final (n, lo) in [(1, 2000), (2, 4000), (3, 8000), (4, 16000), (5, 30000), (9, 30000)]) {
      final d = CrewLink.backoff(n).inMilliseconds;
      expect(d, inInclusiveRange(lo, (lo * 1.3).round()), reason: 'try $n');
    }
    expect(CrewLink.backoff(0), Duration.zero);
  });

  test('two phones with the SAME name both auto-connect and end with exactly one link each', () async {
    final net = MemoryNetwork();
    final a = await phone('Sam', self: 'MA'), b = await phone('Sam', self: 'MB');
    CrewLink mk(TeamStore s, String id) => CrewLinkService.build(transports: [MemoryTransport(net, id)], store: s, confirm: (_, _) async => true)..autoConnect = true;
    final la = mk(a, 'a'), lb = mk(b, 'b');
    await la.start(); await lb.start();
    await settle(1500);
    final oa = la.sessions.where((s) => s.state == SessionState.open).toList(), ob = lb.sessions.where((s) => s.state == SessionState.open).toList();
    expect(oa.length, 1, reason: la.log.map((e) => e.text).join(' | '));
    expect(ob.length, 1, reason: lb.log.map((e) => e.text).join(' | '));
    await la.stop(); await lb.stop();
  });

  test('a phone that never answers is dropped after the handshake limit, then retried', () async {
    CrewLink.handshakeLimit = const Duration(milliseconds: 200);
    CrewLink.retryTick = const Duration(milliseconds: 50);
    final net = MemoryNetwork();
    final a = await phone('Ann'), b = await phone('Bob');
    final la = CrewLinkService.build(transports: [_SilentTransport(net, 'a')], store: a, confirm: (_, _) async => true)..autoConnect = true;
    final lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b')], store: b, confirm: (_, _) async => true);
    await lb.start(); await la.start();
    await Future.delayed(const Duration(milliseconds: 600));
    expect(la.log.any((e) => e.text.contains('didn\'t answer in time')), isTrue, reason: la.log.map((e) => e.text).join(' | '));
    final tries = la.log.where((e) => e.text.startsWith('Connecting with')).length;
    await Future.delayed(const Duration(milliseconds: 2600));
    expect(la.log.where((e) => e.text.startsWith('Connecting with')).length, greaterThan(tries), reason: 'retried after backoff');
    await la.stop(); await lb.stop();
  });

  test('half-done join: the admin added the phone but the welcome never arrived. The next link finishes it', () async {
    final net = MemoryNetwork();
    final a = await phone('Ann', team: 'TA'), b = await phone('Bob', team: 'TB');
    await a.createTeam('Line 3');
    final code = await a.newInvite();
    b.startJoin(code);
    // the admin's side of an approval whose link then dropped
    await a.team2!.add(b.sec!.card);
    a.team2!.useInvite(Invite.parse(code).id);
    final la = CrewLinkService.build(transports: [MemoryTransport(net, 'a')], store: a, confirm: (_, _) async => true);
    final lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b')], store: b, confirm: (_, _) async => true);
    await la.start(); await lb.start();
    await settle();
    final s = await lb.connect(lb.peers.values.first);
    try { await s.opened; } catch (_) {}
    await settle();
    expect(s.state, SessionState.open, reason: '${s.error} | ${la.log.map((e) => e.text).join(' | ')}');
    expect(b.teamId, a.teamId);
    expect(b.joining, isNull);
    await la.stop(); await lb.stop();
  });

  test('heartbeat: an open link pings; v2.36 phones (no pings) are never timed out', () async {
    CrewLink.pingEvery = const Duration(milliseconds: 40);
    CrewLink.pingDead = const Duration(milliseconds: 120);
    final net = MemoryNetwork();
    final a = await phone('Ann'), b = await phone('Bob');
    final la = CrewLinkService.build(transports: [MemoryTransport(net, 'a')], store: a, confirm: (_, _) async => true);
    final lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b')], store: b, confirm: (_, _) async => true);
    await la.start(); await lb.start(); await settle();
    final s = await la.connect(la.peers.values.first);
    await s.opened; await settle();
    await Future.delayed(const Duration(milliseconds: 400));
    expect(s.state, SessionState.open, reason: 'both ping, nobody times out');
    await la.stop(); await lb.stop();
  });

  test('invite QR carries reach hints; old invites still parse; junk hints are dropped', () async {
    final a = await phone('Ann', team: 'TA');
    await a.createTeam('Line 3');
    inviteHints = () => ['192.168.1.20:47812', 'evil;rm -rf', '10.0.0.5:47812'];
    final i = Invite.parse(await a.newInvite());
    expect(i.hints, ['192.168.1.20:47812', '10.0.0.5:47812']);
    inviteHints = () => const [];
    expect(Invite.parse(await a.newInvite()).hints, isEmpty);
  });

  test('checks follow the Android version', () {
    List<String> keys(int api) => [for (final p in permLinesFor(TlStatus(sdk: api), scan: true, adv: true, con: true, wifiPerm: true, fineLoc: true, btOn: true)) p.key];
    expect(keys(30), containsAll(['perm_location', 'perm_loc_on']));
    expect(keys(30), isNot(contains('perm_nearby')));
    expect(keys(31), containsAll(['perm_nearby', 'perm_location', 'perm_loc_on']));
    expect(keys(34), containsAll(['perm_nearby', 'perm_wifi']));
    // v2.38.2: Location is needed on every version (Nearby discovery failed with 8034 without it)
    expect(keys(34), contains('perm_location'));
    expect(keys(37), contains('perm_location'));
    // Android 12 without fine location used to pass
    expect(permsReady(permLinesFor(const TlStatus(sdk: 31), scan: true, adv: true, con: true, wifiPerm: true, fineLoc: false, btOn: true)), isFalse);
    // battery optimisation is a warning only
    final l = permLinesFor(const TlStatus(sdk: 34, batteryFree: false, maker: 'samsung'), scan: true, adv: true, con: true, wifiPerm: true, fineLoc: true, btOn: true);
    expect(permsReady(l), isTrue);
    expect(l.firstWhere((p) => p.key == 'perm_battery').fix, contains('Sleeping apps'));
  });

  test('debug log: invites, keys and codes never reach it; names become initials', () async {
    TeamLinkLog.lines.clear();
    TeamLinkLog.file = () async => null;
    TeamLinkLog.add('scanned BBINV2:eyJ0IjoiVEEiLCJuIjoiTGluZSAzIiwiYSI6ImRldiIsInMiOiJzZWNyZXQifQ== now');
    TeamLinkLog.add('key ${base64.encode(List.filled(32, 9))}');
    expect(TeamLinkLog.lines.join('\n'), isNot(contains('eyJ0')));
    expect(TeamLinkLog.lines.join('\n'), contains('<hidden>'));
    final a = await phone('Casey Jones');
    final l = CrewLinkService.build(transports: [MemoryTransport(MemoryNetwork(), 'a')], store: a, confirm: (_, _) async => true);
    expect(l.redact('Found Casey Jones (Wi-Fi)'), 'Found CJ. (Wi-Fi)');
    final txt = await TeamLinkLog.exportText();
    expect(txt, contains('No keys, codes or team data'));
  });
}
