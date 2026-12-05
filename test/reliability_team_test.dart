import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/crewsec/team2.dart';
import 'package:fix_it/team.dart';

Future<void> settle() async { for (var i = 0; i < 300; i++) { await Future<void>.delayed(Duration.zero); } }

Future<TeamStore> phone(String name) async {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': 'M$name', 'team': 'T$name', 'name': name, 'key': base64.encode(Uint8List(32)), 'members': [Member(id: 'M$name', name: name, updated: 1).toJson()]}, restore: true);
  await s.initSec(store: MemorySecrets());
  return s;
}

// Simulates a client that stops processing the admin's messages after joining.
// The remaining phones must enforce removal without relying on this client's log handler.
class GatedTransport implements LinkTransport {
  final MemoryTransport inner;
  bool ignoreIncoming = false;
  GatedTransport(this.inner);
  @override String get name => inner.name;
  @override int get maxFrame => inner.maxFrame;
  @override int get bulkFrame => inner.bulkFrame;
  @override Stream<PeerInfo> get found => inner.found;
  @override Stream<LinkConn> get incoming => inner.incoming.map((c) => GatedConn(c, this));
  @override Future<void> start({required String me, required String tag}) => inner.start(me: me, tag: tag);
  @override Future<LinkConn> connect(PeerInfo p) async => GatedConn(await inner.connect(p), this);
  @override Future<void> stop() => inner.stop();
}

class GatedConn implements LinkConn {
  final LinkConn inner;
  final GatedTransport gate;
  GatedConn(this.inner, this.gate);
  @override String get peerName => inner.peerName;
  @override Stream<Uint8List> get frames => inner.frames.where((_) => !gate.ignoreIncoming);
  @override Future<void> send(Uint8List frame) => inner.send(frame);
  @override Future<void> close() => inner.close();
}

class Rig {
  final net = MemoryNetwork();
  final hubs = <TeamStore, CrewLink>{};
  final transports = <TeamStore, GatedTransport>{};
  Future<CrewLink> hub(TeamStore s) async {
    final transport = GatedTransport(MemoryTransport(net, s.selfId));
    final hub = CrewLinkService.build(transports: [transport], store: s, confirm: (_, _) async => true);
    transports[s] = transport; hubs[s] = hub;
    await hub.start();
    return hub;
  }
  Future<LinkSession> link(TeamStore from, TeamStore to) async {
    await settle();
    final h = hubs[from]!;
    final session = await h.connect(h.peers.values.firstWhere((p) => p.name == to.me.name));
    await session.opened.timeout(const Duration(seconds: 10));
    await settle();
    return session;
  }
  Future<void> stop() async { for (final h in hubs.values) { await h.stop(); } }
}

void oldTeamData(TeamStore s) {
  final old = s.addMember('Old teammate');
  old.phone = '447700900123';
  s.addScore(old.id, 'points', 5, note: 'Old team result');
  s.addScore(s.selfId, 'reaction', 250);
  final tracker = s.addTracker(TrackerType.kitty, 'Old team kitty');
  s.track(tracker.id, member: old.id, value: 100, note: 'Old team payment');
  s.tourneys['old'] = {'id': 'old', 'u': 1, 'name': 'Old tournament'};
  s.tmatches['old'] = {'id': 'old', 'u': 1, 't': 'old'};
}

void expectOldTeamAbsent(TeamStore s) {
  expect(s.members.values.any((m) => m.name == 'Old teammate'), isFalse);
  expect(jsonEncode(s.shareable()), isNot(contains('447700900123')));
  expect(s.scores.values.any((e) => e.note == 'Old team result'), isFalse);
  expect(s.trackers, isEmpty); expect(s.events, isEmpty);
  expect(s.tourneys, isEmpty); expect(s.tmatches, isEmpty);
}

Uint8List fragment(int id, int index, int count, [List<int> payload = const []]) {
  final out = Uint8List(Chunker.header + payload.length);
  out..[0] = 0x42..[1] = 0x4c..[2] = 1;
  final data = ByteData.sublistView(out);
  data.setUint32(3, id); data.setUint16(7, index); data.setUint16(9, count);
  out.setRange(Chunker.header, out.length, payload);
  return out;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('joining a different team cannot forward former teammates or shared history', () async {
    final a = await phone('Ann'), b = await phone('Bob');
    await a.createTeam('New team'); await b.createTeam('Old team');
    oldTeamData(b);
    b.startJoin(await a.newInvite());
    final rig = Rig(); addTearDown(rig.stop);
    await rig.hub(a); await rig.hub(b); await rig.link(b, a);
    expect(b.teamId, a.teamId);
    expectOldTeamAbsent(b); expectOldTeamAbsent(a);
    expect(b.me.name, 'Bob');
    expect(b.scores.values.any((s) => s.member == b.selfId && s.kind == 'reaction'), isTrue);
  });

  test('legacy team switch clears former team data and stale security identity', () async {
    final a = await phone('Ann'), b = await phone('Bob');
    await b.createTeam('Old team'); oldTeamData(b);
    b.acceptInvite(a.inviteCode());
    await settle();
    expectOldTeamAbsent(b);
    expect(b.teamId, a.teamId); expect(b.key, a.key);
    expect(b.team2, isNull); expect(b.members.containsKey(a.selfId), isTrue);
    final stored = await b.secrets.read('bb_team2_v232');
    expect(stored, isNull);
  });

  test('remaining phones close a removed member even when that peer ignores the removal', () async {
    final a = await phone('Ann'), b = await phone('Bob'), c = await phone('Cat');
    await a.createTeam('Team');
    final rig = Rig(); addTearDown(rig.stop);
    final admin = await rig.hub(a);
    c.startJoin(await a.newInvite()); final teammate = await rig.hub(c); await rig.link(c, a);
    b.startJoin(await a.newInvite()); await rig.hub(b);
    final removed = await rig.link(b, a);
    final otherRemoved = await rig.link(b, c);
    final adminSession = admin.sessions.firstWhere((s) => s.peerId == b.selfId);
    rig.transports[b]!.ignoreIncoming = true;
    a.removeMember(b.selfId);
    await settle();
    expect(b.upgraded, isTrue, reason: 'The hostile client did not apply its removal');
    expect(adminSession.state, SessionState.closed);
    expect(admin.sessions.any((s) => s.peerId == b.selfId), isFalse);
    expect(teammate.sessions.any((s) => s.peerId == b.selfId), isFalse);
    expect(removed.state, SessionState.closed);
    expect(otherRemoved.state, SessionState.closed);
  });

  test('revoked peer cannot inject a sync before the removal is broadcast', () async {
    final a = await phone('Ann'), b = await phone('Bob');
    await a.createTeam('Team'); b.startJoin(await a.newInvite());
    final rig = Rig(); addTearDown(rig.stop);
    final admin = await rig.hub(a); await rig.hub(b);
    final removed = await rig.link(b, a);
    await a.team2!.remove(b.sec!.dev.id);
    await removed.send('sync', 'offer', {'members': [Member(id: 'Injected', name: 'Injected', updated: 100).toJson()]});
    await settle();
    expect(a.members.containsKey('Injected'), isFalse);
    expect(admin.sessions, isEmpty);
  });

  test('incomplete-message quotas cannot be bypassed with empty payloads', () {
    var now = DateTime.utc(2026);
    final r = Reassembler(now: () => now);
    for (var i = 0; i < Reassembler.maxPending; i++) { r.add(fragment(i, 0, 2)); }
    expect(r.add(fragment(100, 0, 2, [7])), isNull);
    expect(r.add(fragment(100, 1, 2, [8])), isNull, reason: 'The extra message was never retained');
    now = now.add(Reassembler.idleLimit);
    expect(r.add(fragment(100, 0, 2, [7])), isNull);
    expect(r.add(fragment(100, 1, 2, [8])), orderedEquals([7, 8]));
  });

  test('fragment-slot budget bounds allocation independently of payload bytes', () {
    final r = Reassembler();
    r.add(fragment(1, 0, 65535));
    r.add(fragment(2, 0, 2, [7]));
    expect(r.add(fragment(2, 1, 2, [8])), isNull);
    // A mismatched count discards the first message and releases its allocation.
    r.add(fragment(1, 0, 2));
    r.add(fragment(2, 0, 2, [7]));
    expect(r.add(fragment(2, 1, 2, [8])), orderedEquals([7, 8]));
  });

  test('reassembly enforces one total byte budget across partial messages', () {
    final r = Reassembler();
    r.add(fragment(1, 0, 2, Uint8List(Chunker.maxMessage - 1)));
    r.add(fragment(2, 0, 2, [7, 8]));
    expect(r.add(fragment(2, 1, 2)), isNull);
    // Complete the first message; the previously refused second message remains incomplete.
    expect(r.add(fragment(1, 1, 2)), hasLength(Chunker.maxMessage - 1));
    expect(r.add(fragment(2, 0, 2, [7, 8])), orderedEquals([7, 8]));
    expect(r.add(fragment(3, 0, 1, Uint8List(Chunker.maxMessage + 1))), isNull);
  });
}
