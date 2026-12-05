// v2.32 Crew security foundation: device keys, signed team log, rotation, one-time invites, Noise links,
// per-item end-to-end encryption, streamed encrypted files, migration from v2.20 crews.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/crewsec/sec.dart';
import 'package:fix_it/crewsec/team2.dart';
import 'package:fix_it/file_share.dart';
import 'package:fix_it/team.dart';

Future<void> settle([int n = 300]) async { for (var i = 0; i < n; i++) { await Future<void>.delayed(Duration.zero); } }

Future<TeamStore> phone(String name, {bool keys = true, String team = 'T1'}) async {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': 'M$name', 'team': team, 'name': 'Team', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)), 'members': [Member(id: 'M$name', name: name, updated: 1).toJson()]}, restore: true);
  if (keys) await s.initSec(store: MemorySecrets());
  return s;
}

class Rig {
  final net = MemoryNetwork();
  final hubs = <TeamStore, CrewLink>{};
  final transports = <TeamStore, MemoryTransport>{};
  final codes = <String, String>{};
  bool approve = true;
  Future<CrewLink> hub(TeamStore s, String id, {int frame = 600, int bulk = 600}) async {
    final t = MemoryTransport(net, id, maxFrame: frame, bulkFrame: bulk);
    final l = CrewLinkService.build(transports: [t], store: s, confirm: (sess, c) async { codes[id] = c; return approve; });
    hubs[s] = l; transports[s] = t;
    await l.start();
    return l;
  }
  Future<LinkSession> link(TeamStore a, TeamStore b) async {
    final la = hubs[a]!;
    await settle();
    final p = la.peers.values.firstWhere((p) => p.name == b.me.name);
    final s = await la.connect(p);
    try { await s.opened; } catch (_) {}
    await settle();
    return s;
  }
  Future<void> stop() async { for (final h in hubs.values) { await h.stop(); } }
}

LinkSession? other(CrewLink l) => l.sessions.firstOrNull;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('team log', () {
    Future<(Team2, DeviceKeys, KeyCard)> founder() async {
      final d = await DeviceKeys.make();
      final c = await d.card('MAnn', 'Ann');
      return (await Team2.create('T9', 'Line 3', d, c), d, c);
    }
    Future<(DeviceKeys, KeyCard)> dev(String n) async { final d = await DeviceKeys.make(); return (d, await d.card('M$n', n)); }
    Future<Team2> copy(Team2 t, DeviceKeys me) => Team2.fromJson(jsonDecode(jsonEncode(t.toJson())), me);

    test('create, add, remove: a new key for everyone left, none for the removed phone', () async {
      final (a, _, _) = await founder();
      expect(a.amAdmin, isTrue); expect(a.teamKey, isNotNull);
      final (bd, bc) = await dev('Bob'); final (cd, cc) = await dev('Cat');
      await a.add(bc); await a.add(cc);
      final b = await copy(a, bd), c = await copy(a, cd);
      expect(b.joined, isTrue); expect(b.teamKey, a.teamKey); expect(c.teamKey, a.teamKey);
      expect(b.amAdmin, isFalse);
      final old = a.teamKey!;
      await a.remove(bd.id);
      expect(a.teamKey, isNot(old));
      await c.addEntries(a.entries.values); await b.addEntries(a.entries.values);
      expect(c.teamKey, a.teamKey, reason: 'Cat gets the new key from the log, no rescan');
      expect(b.joined, isFalse); expect(b.teamKey, isNull, reason: 'Bob can\'t open the new key');
      expect(b.keys.containsKey(a.epoch), isFalse);
    });

    test('leave: an admin rotates automatically; last admin hands over', () async {
      final (a, _, _) = await founder();
      final (bd, bc) = await dev('Bob');
      await a.add(bc);
      final b = await copy(a, bd);
      final k = a.teamKey;
      await b.leave();
      await a.addEntries(b.entries.values);
      expect(a.members.containsKey(bd.id), isFalse);
      expect(a.needsRotation, isTrue);
      await a.rotateIfNeeded();
      expect(a.teamKey, isNot(k)); expect(a.needsRotation, isFalse);
      // last admin leaving names the next one
      final (cd, cc) = await dev('Cat'); await a.add(cc);
      await a.leave();
      final c = await copy(a, cd);
      expect(c.amAdmin, isTrue);
    });

    test('forged, unauthorised and backdated entries are ignored', () async {
      final (a, ad, _) = await founder();
      final (bd, bc) = await dev('Bob'); final (xd, xc) = await dev('Eve');
      await a.add(bc, admin: true);
      final b = await copy(a, bd);
      // a non-member's entry
      final eve = Team2('T9', xd)..root = a.root;
      await eve.addEntries(a.entries.values);
      expect(() => eve.add(xc), throwsA(anything));
      // tampered body: signature no longer matches
      final e = a.ordered.last;
      final bad = Entry(e.raw.replaceFirst('"admin":true', '"admin":false'), e.sig);
      final n = await (await copy(a, ad)).addEntries([bad]);
      expect(n, 0);
      // Bob (admin) is removed; later he signs an "add Eve" with an old Lamport count: ignored
      await a.remove(bd.id);
      final forged = jsonEncode({'v': 2, 'team': 'T9', 'op': 'add', 'by': bd.id, 'ed': b64(bd.ed.pub), 'at': 1, 'lc': 2, 'nn': 'x', 'member': xc.toJson(), 'admin': true, 'key': {'ep': b.epoch, 'w': {}}});
      await a.addEntries([Entry(forged, await sign(bd.ed, utf8.encode(forged)))]);
      expect(a.members.containsKey(xd.id), isFalse);
      expect(a.members.length, 1);
    });

    test('invite: no team key in the QR, short-lived, one-time, bound to the link', () async {
      final (a, _, _) = await founder();
      final code = await a.newInvite();
      final raw = utf8.decode(unb64(code.substring(7)));
      expect(raw.contains(b64(a.teamKey!)), isFalse);
      final inv = Invite.parse(code);
      final h = rnd(32);
      expect(a.checkJoin(inv.id, inv.proof(h), h), isNull);
      expect(a.checkJoin(inv.id, inv.proof(rnd(32)), h), isNotNull, reason: 'proof from another link');
      expect(a.checkJoin(inv.id, inv.proof(h), h, now: DateTime.now().add(const Duration(minutes: 16))), contains('run out'));
      a.useInvite(inv.id);
      expect(a.checkJoin(inv.id, inv.proof(h), h), contains('already used'));
      expect(() => Invite.parse('BBINV2:abc'), throwsA(isA<String>()));
    });

    test('items: team or chosen people; vault only to chosen people, with a confirm; signed', () async {
      final (a, _, _) = await founder();
      final (bd, bc) = await dev('Bob'); final (cd, cc) = await dev('Cat');
      await a.add(bc); await a.add(cc);
      final b = await copy(a, bd), c = await copy(a, cd);
      final job = await SealedItem.make(a, kind: 'job', name: 'Job 42', data: Uint8List.fromList(utf8.encode('replace bearing')));
      expect(utf8.decode(await job.openWith(b)), 'replace bearing');
      await expectLater(SealedItem.make(a, kind: 'vault', name: 'Login', data: Uint8List(3)), throwsA(contains('only go to people you pick')));
      await expectLater(SealedItem.make(a, kind: 'vault', name: 'Login', data: Uint8List(3), to: [bc], confirm: (_) async => false), throwsA('Not sent'));
      final v = await SealedItem.make(a, kind: 'vault', name: 'Login', data: Uint8List.fromList(utf8.encode('pw')), to: [bc], confirm: (to) async => to.single.dev == bd.id);
      expect(utf8.decode(await v.openWith(b)), 'pw');
      await expectLater(v.openWith(c), throwsA(contains('Not addressed')));
      expect(jsonEncode(v.toJson()).contains('pw'), isFalse);
      final moved = SealedItem.fromJson(jsonDecode(jsonEncode(job.toJson()))..['h']['name'] = 'Other');
      await expectLater(moved.openWith(b), throwsA(contains('Signature')));
    });
  });

  group('links', () {
    test('join by invite: admin approves, joiner gets the team; members then link with no code', () async {
      final r = Rig();
      final a = await phone('Ann', team: 'TA'), b = await phone('Bob', team: 'TB');
      await a.createTeam('Line 3');
      expect(a.legacyKey, isFalse);
      final code = await a.newInvite();
      b.startJoin(code);
      final la = await r.hub(a, 'a'), lb = await r.hub(b, 'b');
      final s = await r.link(b, a);
      expect(s.state, SessionState.open, reason: s.error);
      expect(r.codes['a'], r.codes['b'], reason: 'both phones show the same 4 digits');
      expect(b.upgraded, isTrue); expect(b.teamId, a.teamId); expect(b.teamName, 'Line 3');
      expect(a.team2!.members.length, 2);
      expect(b.team2!.teamKey, a.team2!.teamKey);
      expect(b.members.containsKey('MAnn'), isTrue, reason: 'sync ran on the new link');
      // nothing readable on the wire, no team key either
      final wire = r.transports[a]!.sent.map((f) => latin1.decode(f, allowInvalid: true)).join();
      expect(wire.contains('Line 3'), isFalse);
      // the invite is spent
      final c = await phone('Cat', team: 'TC'); c.startJoin(code);
      final lc = await r.hub(c, 'c');
      final s2 = await r.link(c, a);
      expect(s2.state, SessionState.closed); expect(s2.error ?? other(la)?.error ?? '', isNotEmpty);
      // members link again: no code asked
      await s.close(); await settle();
      r.codes.clear();
      final s3 = await r.link(a, b);
      expect(s3.state, SessionState.open); expect(s3.mode, LinkMode.member);
      expect(r.codes, isEmpty);
      await lc.stop(); await la.stop(); await lb.stop();
    });

    test('v2.35.1: a joiner who already made their own team can still join by invite (used to be refused)', () async {
      final r = Rig();
      final a = await phone('Ann', team: 'TA'), b = await phone('Bob', team: 'TB');
      await a.createTeam('Line 3');
      await b.createTeam('Bob solo');
      expect(b.team2!.joined, isTrue);
      b.startJoin(await a.newInvite());
      final la = await r.hub(a, 'a'), lb = await r.hub(b, 'b');
      final s = await r.link(b, a);
      expect(s.state, SessionState.open, reason: '${s.error} / ${other(la)?.error} / ${la.log.map((e) => e.text).join(' | ')}');
      expect(b.teamId, a.teamId); expect(b.teamName, 'Line 3');
      expect(la.log.any((e) => e.kind == 'secured'), isTrue);
      await la.stop(); await lb.stop();
    });

    test('removal: the removed phone is cut off, the others get a new key, no rescans', () async {
      final r = Rig();
      final a = await phone('Ann', team: 'TA'), b = await phone('Bob', team: 'TB'), c = await phone('Cat', team: 'TC');
      await a.createTeam('Team');
      final la = await r.hub(a, 'a');
      b.startJoin(await a.newInvite()); await r.hub(b, 'b'); final sb = await r.link(b, a);
      c.startJoin(await a.newInvite()); await r.hub(c, 'c'); final sc = await r.link(c, a);
      expect(sb.state, SessionState.open); expect(sc.state, SessionState.open);
      final old = a.team2!.teamKey;
      a.removeMember('MBob');
      await settle(600);
      expect(a.team2!.members.length, 2);
      expect(a.team2!.teamKey, isNot(old));
      expect(c.team2!.teamKey, a.team2!.teamKey, reason: 'Cat got the new key over the open link');
      expect(b.upgraded, isFalse, reason: 'Bob\'s phone saw it was removed');
      expect(r.hubs[b]!.sessions.where((s) => s.state == SessionState.open), isEmpty);
      await la.stop(); await r.stop();
    });

    test('migration: one tap upgrades a v2.20 team; teammates move over on their next link; old-app phones still link', () async {
      final r = Rig();
      final a = await phone('Ann'), b = await phone('Bob'), old = await phone('Old', keys: false);
      await a.upgrade();
      expect(a.upgraded, isTrue); expect(a.teamId, 'T1'); expect(a.legacyKey, isTrue);
      await r.hub(a, 'a'); await r.hub(b, 'b'); await r.hub(old, 'o');
      final s = await r.link(b, a);
      expect(s.state, SessionState.open); expect(s.mode, isIn([LinkMode.legacy, LinkMode.member]));
      expect(r.codes['a'], r.codes['b']);
      await settle(400);
      expect(b.upgraded, isTrue, reason: 'Bob was added to the new team automatically');
      expect(a.team2!.members.length, 2);
      final s2 = await r.link(old, a);
      expect(s2.state, SessionState.open, reason: 'an old app on the same team still links (v2.20 way)');
      expect(s2.mode, LinkMode.v1);
      await r.stop();
    });
  });

  group('files', () {
    Future<(FileShare, FileShare, LinkSession, Directory, Rig, TeamStore)> pair({int bulk = 1 << 21}) async {
      final r = Rig();
      final a = await phone('Ann', team: 'TA'), b = await phone('Bob', team: 'TB');
      await a.createTeam('Team');
      b.startJoin(await a.newInvite());
      final la = await r.hub(a, 'a', frame: 30000, bulk: bulk), lb = await r.hub(b, 'b', frame: 30000, bulk: bulk);
      final tmp = await Directory.systemTemp.createTemp('bb232');
      final fa = FileShare()..useHub(la)..partDir = () async => Directory('${tmp.path}/a');
      final fb = FileShare()..useHub(lb)..partDir = (() async => Directory('${tmp.path}/b'))..freeBytes = ((_) async => 1 << 40)..canMove = ((_) async => true);
      fb.saveHook = (p, n) async { final d = Directory('${tmp.path}/Received')..createSync(); await p.rename('${d.path}/$n'); return 'BlackBook/Received/$n'; };
      final s = await r.link(a, b);
      expect(s.state, SessionState.open, reason: s.error);
      return (fa, fb, s, tmp, r, b);
    }
    Uint8List data(int n) => Uint8List.fromList(List.generate(n, (i) => (i * 7 + 3) & 255));

    test('v2: end-to-end encrypted chunks, binary, resumable, no 4 GB cap, receiver space check', () async {
      final (fa, fb, s, tmp, r, _) = await pair();
      final bytes = data(3 * (1 << 20) + 12345);
      final t = await fa.offer(s, kind: 'file', name: 'manual.pdf', src: BytesSource(bytes));
      await settle();
      final inc = fb.transfers.values.single;
      expect(inc.v2, isTrue); expect(inc.ck, t.ck);
      await fb.accept(inc);
      for (var i = 0; i < 200 && inc.state != TState.done; i++) { await Future<void>.delayed(const Duration(milliseconds: 20)); }
      expect(inc.state, TState.done); expect(t.state, TState.done);
      expect(File('${tmp.path}/Received/manual.pdf').readAsBytesSync(), bytes);
      final wire = r.transports.values.first.sent;
      expect(wire.any((f) => String.fromCharCodes(f).contains('manual.pdf')), isFalse, reason: 'name is inside the encrypted offer');
      final plainRun = Uint8List.sublistView(bytes, 5000, 5032);
      expect(wire.any((f) => _has(f, plainRun)), isFalse, reason: 'no file bytes in the clear');
      // over 4 GB is allowed to a v2 phone (size only; nothing sent here)
      final big = await fa.offer(s, kind: 'file', name: 'disc image backup.bin', src: _Fake(6 << 30));
      await settle();
      final bi = fb.transfers[big.id]!;
      fb.freeBytes = (_) async => 1 << 30;
      await fb.accept(bi);
      await settle();
      expect(bi.state, TState.failed); expect(bi.note, contains('Not enough space'));
      expect(big.state, TState.failed);
      await r.stop();
    });

    test('v2: a dropped link resumes from the last whole chunk', () async {
      final (fa, fb, s, tmp, r, b) = await pair();
      final bytes = data(12 * (1 << 20));
      final t = await fa.offer(s, kind: 'file', name: 'video.mp4', src: BytesSource(bytes));
      await settle();
      final inc = fb.transfers.values.single;
      var cut = false;
      fb.addListener(() { if (!cut && inc.done >= 2 << 20) { cut = true; s.close(); } });
      await fb.accept(inc);
      for (var i = 0; i < 400 && !cut; i++) { await Future<void>.delayed(const Duration(milliseconds: 5)); }
      await settle();
      expect(inc.done, lessThan(bytes.length));
      expect(t.state, isNot(TState.done));
      final s2 = await r.link(r.hubs.keys.first, b);
      expect(s2.state, SessionState.open);
      await fa.offer(s2, kind: 'file', name: 'video.mp4', src: BytesSource(bytes));
      for (var i = 0; i < 400 && inc.state != TState.done; i++) { await Future<void>.delayed(const Duration(milliseconds: 20)); }
      expect(inc.state, TState.done);
      expect(File('${tmp.path}/Received/video.mp4').readAsBytesSync(), bytes);
      await r.stop();
    });
  });
}

bool _has(Uint8List h, Uint8List n) { outer: for (var i = 0; i + n.length <= h.length; i++) { for (var j = 0; j < n.length; j++) { if (h[i + j] != n[j]) continue outer; } return true; } return false; }

class _Fake implements FileSource {
  @override final int size; _Fake(this.size);
  @override Future<Uint8List> read(int off, int len) async => Uint8List(len);
}
