import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crewsec/sec.dart' as sec;
import 'package:fix_it/crewsec/team2.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/team.dart';

Future<(DeviceKeys, KeyCard)> device(String name) async {
  final d = await DeviceKeys.make();
  return (d, await d.card('M$name', name));
}

Future<Entry> signed(Team2 t, String op, Map<String, dynamic> fields, {int? lc}) async {
  final raw = jsonEncode({
    'v': 2, 'team': t.teamId, 'op': op, 'by': t.me.id,
    'ed': sec.b64(t.me.ed.pub), 'at': 1,
    'lc': lc ?? t.ordered.last.lc + 1, 'nn': sec.b64(sec.rnd(6)), ...fields,
  });
  return Entry(raw, await sec.sign(t.me.ed, utf8.encode(raw)));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('signed leave permits explicit readmission and valid new-generation actions after reload', () async {
    final (ad, ac) = await device('Admin');
    final (bd, bc) = await device('Bob');
    final a = await Team2.create('T-readmit', 'Crew', ad, ac);
    await a.add(bc);
    final b = await Team2.fromJson(a.toJson(), bd);
    await b.leave();
    await a.addEntries(b.ordered);
    expect(a.isMember(bc), isFalse);
    final absentEpoch = (await a.rotateIfNeeded())!.body['key']['ep'];
    final approval = await a.add(bc);
    expect(approval.body['after'], isA<String>());
    expect(a.isMember(bc), isTrue);
    expect(a.removed, isNot(contains(bd.id)));
    expect(a.hasRevocations, isTrue);

    final returning = await Team2.fromJson(a.toJson(), bd);
    expect(returning.joined, isTrue);
    expect(returning.teamKey, orderedEquals(a.teamKey!));
    expect(returning.keys.containsKey(absentEpoch), isFalse,
        reason: 'Readmission does not reveal keys from the period away');
    final leaveAgain = await returning.leave();
    expect(leaveAgain.body['gen'], approval.hash);
    await a.addEntries(returning.ordered);
    expect(a.isMember(bc), isFalse, reason: 'A legitimate action in the new generation remains effective');
  });

  test('readmission rotates to a fresh key shared only with current members', () async {
    final (ad, ac) = await device('Admin');
    final (bd, bc) = await device('Bob');
    final (cd, cc) = await device('Carol');
    final a = await Team2.create('T-keys', 'Crew', ad, ac);
    await a.add(bc); await a.add(cc);
    await a.remove(bd.id); await a.remove(cd.id);
    final gapEpoch = a.epoch;
    final gapKey = Uint8List.fromList(a.teamKey!);
    await a.add(bc);
    expect(a.epoch, isNot(gapEpoch));
    expect(a.teamKey, isNot(orderedEquals(gapKey)));
    final b = await Team2.fromJson(a.toJson(), bd), c = await Team2.fromJson(a.toJson(), cd);
    expect(b.teamKey, orderedEquals(a.teamKey!));
    expect(b.keys.containsKey(gapEpoch), isFalse);
    expect(c.keys.containsKey(a.epoch), isFalse);
    expect(c.joined, isFalse);
  });

  test('old-generation privileged actions stay rejected after an admin is readmitted', () async {
    final (ad, ac) = await device('Admin');
    final (bd, bc) = await device('Bob');
    final (_, ec) = await device('Eve');
    final a = await Team2.create('T-stale', 'Crew', ad, ac);
    await a.add(bc, admin: true);
    final oldBob = await Team2.fromJson(a.toJson(), bd);
    final unknownOldRename = await oldBob.rename('Hidden old rename');
    await a.remove(bd.id);
    await a.add(bc, admin: true);
    final epoch = a.epoch, key = Uint8List.fromList(a.teamKey!);
    var lc = a.ordered.last.lc + 100;
    final stale = [
      unknownOldRename,
      await signed(oldBob, 'rename', {'name': 'Forged name'}, lc: lc++),
      await signed(oldBob, 'admin', {'dev': ad.id, 'on': false}, lc: lc++),
      await signed(oldBob, 'leave', {'dev': bd.id}, lc: lc++),
      await signed(oldBob, 'rotate', {'keep': {}, 'key': {'ep': 'forged-epoch', 'w': {}}}, lc: lc++),
      await signed(oldBob, 'add', {'member': ec.toJson(), 'key': {'ep': epoch, 'w': {
        ec.dev: sec.b64(await sec.sealTo(ec.x, key, ctx: 'BBTEAMKEY2|${a.teamId}')),
      }}}, lc: lc++),
    ];
    await a.addEntries(stale);
    expect(a.name, 'Crew'); expect(a.epoch, epoch);
    expect(a.members[ad.id]!.admin, isTrue);
    expect(a.isMember(bc), isTrue); expect(a.isMember(ec), isFalse);
    final currentBob = await Team2.fromJson(a.toJson(), bd);
    final valid = await currentBob.rename('Approved new name');
    expect(valid.body['gen'], isNotEmpty);
    await a.addEntries([valid]);
    expect(a.name, 'Approved new name');
  });

  test('old approvals and removed-generation replay cannot undo a second removal', () async {
    final (ad, ac) = await device('Admin');
    final (bd, bc) = await device('Bob');
    final a = await Team2.create('T-twice', 'Crew', ad, ac);
    await a.add(bc); await a.remove(bd.id);
    final oldApproval = await a.add(bc);
    final previouslyJoined = await Team2.fromJson(a.toJson(), bd);
    await a.remove(bd.id);
    final secondEpoch = a.epoch;
    final staleApproval = await signed(a, 'add', {
      'member': bc.toJson(), 'after': oldApproval.body['after'],
      'keep': oldApproval.body['keep'],
      'key': oldApproval.body['key'],
    });
    await a.addEntries([oldApproval, staleApproval, ...previouslyJoined.ordered]);
    expect(a.isMember(bc), isFalse); expect(a.epoch, secondEpoch);
    final newest = await a.add(bc);
    expect(newest.body['after'], isNot(oldApproval.body['after']));
    expect(a.isMember(bc), isTrue);
  });

  test('readmission freezes old actions even when leave has not been followed by rotation', () async {
    final (ad, ac) = await device('Admin');
    final (bd, bc) = await device('Bob');
    final a = await Team2.create('T-leave-cutoff', 'Crew', ad, ac);
    await a.add(bc, admin: true);
    final oldBob = await Team2.fromJson(a.toJson(), bd);
    final hidden = await oldBob.rename('Stale old name');
    final departure = await oldBob.leave();
    await a.addEntries([departure]);
    await a.add(bc, admin: true); // Deliberately no intervening rotateIfNeeded.
    await a.addEntries([hidden]);
    expect(a.name, 'Crew');
    expect(a.isMember(bc), isTrue);
    final current = await Team2.fromJson(a.toJson(), bd);
    await a.addEntries([await current.rename('Current approved name')]);
    expect(a.name, 'Current approved name');
  });

  test('concurrent admin readmissions converge on one generation and key', () async {
    final (ad, ac) = await device('Admin');
    final (bd, bc) = await device('Bob');
    final (cd, cc) = await device('Carol');
    final a = await Team2.create('T-concurrent', 'Crew', ad, ac);
    await a.add(cc, admin: true); await a.add(bc); await a.remove(bd.id);
    final c = await Team2.fromJson(a.toJson(), cd);
    final approvals = await Future.wait([a.add(bc), c.add(bc)]);
    await a.addEntries(c.ordered); await c.addEntries(a.ordered);
    expect(a.epoch, c.epoch); expect(a.teamKey, orderedEquals(c.teamKey!));
    expect(a.isMember(bc), isTrue); expect(c.isMember(bc), isTrue);
    final b = await Team2.fromJson(a.toJson(), bd);
    final action = await b.leave();
    expect(approvals.map((e) => e.hash), contains(action.body['gen']));
    await a.addEntries([action]); await c.addEntries([action]);
    expect(a.isMember(bc), isFalse); expect(c.isMember(bc), isFalse);
  });

  test('merging a removal and readmission together never restores the legacy shared key', () async {
    final store = TeamStore()..persist = false;
    store.fromJson({
      'self': 'MAdmin', 'team': 'T-legacy', 'name': 'Crew',
      'key': base64Encode(Uint8List(32)..fillRange(0, 32, 7)),
      'members': [Member(id: 'MAdmin', name: 'Admin', updated: 1).toJson()],
    }, restore: true);
    await store.initSec(store: MemorySecrets());
    await store.upgrade();
    expect(store.legacyKey, isTrue);
    final (_, bc) = await device('Bob');
    await store.team2!.add(bc); await store.team2!.remove(bc.dev); await store.team2!.add(bc);
    expect(store.team2!.removed, isEmpty); expect(store.team2!.hasRevocations, isTrue);
    await store.saveSecPublic();
    expect(store.legacyKey, isFalse);
  });

  test('a phone can leave and join again with a fresh invite over the live link', () async {
    Future<TeamStore> phone(String name) async {
      final s = TeamStore()..persist = false;
      s.fromJson({
        'self': 'M$name', 'team': 'T$name', 'name': 'Crew', 'key': base64Encode(Uint8List(32)),
        'members': [Member(id: 'M$name', name: name, updated: 1).toJson()],
      }, restore: true);
      await s.initSec(store: MemorySecrets());
      return s;
    }
    Future<void> until(bool Function() ready) async {
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (!ready()) {
        if (DateTime.now().isAfter(deadline)) fail('Live team transition did not complete');
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }
    final a = await phone('Admin'), b = await phone('Bob');
    await a.createTeam('Crew');
    final net = MemoryNetwork();
    final la = CrewLinkService.build(transports: [MemoryTransport(net, 'a', kind: 'nearby')], store: a, confirm: (_, _) async => true)..autoConnect = true;
    final lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b', kind: 'nearby')], store: b, confirm: (_, _) async => true)..autoConnect = true;
    try {
      await la.start();
      b.startJoin(await a.newInvite());
      await lb.start();
      await until(() => b.joining == null && b.teamId == a.teamId && lb.sessions.any((s) => s.state == SessionState.open));
      await b.leaveTeam();
      await until(() => !a.team2!.isMember(b.sec!.card));
      b.startJoin(await a.newInvite());
      await lb.retryNow();
      await until(() => b.joining == null && b.teamId == a.teamId && lb.sessions.any((s) => s.state == SessionState.open));
      expect(a.team2!.isMember(b.sec!.card), isTrue);
      expect(b.team2!.teamKey, orderedEquals(a.team2!.teamKey!));
    } finally {
      await la.stop(); await lb.stop();
    }
  });
}
