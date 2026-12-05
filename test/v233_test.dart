// v2.33 Crew redesign: Send to crew (per-item end-to-end), teams (leave → solo admin, start a new team), light
// WhatsApp, Dolphin netplay settings and invites, game night, tournament scores with proof, Crew page and Home card.
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crew.dart' show CrewScreen, CrewStore, HomeCrewCard, TeamBadge;
import 'package:fix_it/crew_drop.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/crewsec/team2.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/game_night.dart';
import 'package:fix_it/main.dart';
import 'package:fix_it/netplay_ini.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/shift.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/tree.dart';
import 'package:fix_it/whatsapp.dart';

Future<void> settle([int n = 300]) async { for (var i = 0; i < n; i++) { await Future<void>.delayed(Duration.zero); } }

Future<TeamStore> phone(String name, {String team = 'T1'}) async {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': 'M$name', 'team': team, 'name': 'Team', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)), 'members': [Member(id: 'M$name', name: name, updated: 1).toJson()]}, restore: true);
  await s.initSec(store: MemorySecrets());
  return s;
}

class Rig {
  final net = MemoryNetwork();
  final hubs = <TeamStore, CrewLink>{};
  Future<CrewLink> hub(TeamStore s, String id) async {
    final l = CrewLinkService.build(transports: [MemoryTransport(net, id, maxFrame: 30000, bulkFrame: 30000)], store: s, confirm: (sess, c) async => true);
    hubs[s] = l;
    await l.start();
    return l;
  }
  Future<LinkSession> link(TeamStore a, TeamStore b) async {
    await settle();
    final p = hubs[a]!.peers.values.firstWhere((p) => p.name == b.me.name);
    final s = await hubs[a]!.connect(p);
    try { await s.opened; } catch (_) {}
    await settle(600);
    return s;
  }
  Future<void> stop() async { for (final h in hubs.values) { await h.stop(); } }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Send to team (per-item end to end)', () {
    Future<(Rig, TeamStore, TeamStore, CrewDrop, CrewDrop)> team() async {
      final r = Rig();
      final a = await phone('Ann', team: 'TA'), b = await phone('Bob', team: 'TB');
      await a.createTeam('Line 3');
      b.startJoin(await a.newInvite());
      final da = CrewDrop()..team = (() => a.team2)..dir = (() async => null);
      final db = CrewDrop()..team = (() => b.team2)..dir = (() async => null);
      da.useHub(await r.hub(a, 'a')); db.useHub(await r.hub(b, 'b'));
      final s = await r.link(a, b);
      expect(s.state, SessionState.open, reason: s.error);
      expect(b.upgraded, isTrue, reason: 'Bob joined the team');
      return (r, a, b, da, db);
    }

    test('whole team: arrives sealed, waits for Accept, then lands by kind', () async {
      final (r, a, _, da, db) = await team();
      final it = await SealedItem.make(a.team2!, kind: 'bundle', name: 'SOP: Change belt', data: Uint8List.fromList(utf8.encode('zip bytes')));
      expect(await da.send(it), 1);
      await settle(400);
      expect(db.pending, hasLength(1));
      expect(db.pending.single.name, 'SOP: Change belt');
      String? got;
      db.landers['bundle'] = (c, x) async { got = utf8.decode(x.data); return 'SOPs'; };
      expect(got, isNull, reason: 'nothing lands before Accept');
      expect(await db.accept(db.pending.single), 'SOPs');
      expect(got, 'zip bytes');
      expect(db.received.first.$2, 'SOPs');
      await r.stop();
    });

    test('vault: never to the whole team; to chosen people only after a confirm', () async {
      final (r, a, _, da, db) = await team();
      await expectLater(SealedItem.make(a.team2!, kind: 'vault', name: 'Login', data: Uint8List(4)), throwsA(contains('only go to people you pick')));
      final bob = da.people().single;
      var asked = 0;
      final it = await SealedItem.make(a.team2!, kind: 'vault', name: 'PLC login', data: Uint8List.fromList(utf8.encode('pw')), to: [bob], confirm: (to) async { asked++; return true; });
      expect(asked, 1);
      await da.send(it, to: {bob.dev});
      await settle(400);
      expect(db.pending.single.kind, 'vault');
      expect(utf8.decode(db.pending.single.data), 'pw');
      await r.stop();
    });

    test('someone not linked yet gets it next time they link (outbox)', () async {
      final r = Rig();
      final a = await phone('Ann', team: 'TA'), b = await phone('Bob', team: 'TB');
      await a.createTeam('Line 3');
      b.startJoin(await a.newInvite());
      final da = CrewDrop()..team = (() => a.team2)..dir = (() async => null);
      final db = CrewDrop()..team = (() => b.team2)..dir = (() async => null);
      final ha = await r.hub(a, 'a'), hb = await r.hub(b, 'b');
      da.useHub(ha); db.useHub(hb);
      var s = await r.link(a, b); // Bob joins
      await s.close(); await settle();
      final it = await SealedItem.make(a.team2!, kind: 'photo', name: 'Leak', data: Uint8List.fromList([1, 2, 3]));
      expect(await da.send(it), 0);
      expect(da.waiting, 1);
      s = await r.link(a, b);
      expect(db.pending.map((x) => x.name), ['Leak']);
      expect(da.waiting, 0);
      await r.stop();
    });

    test('a forged or tampered item is dropped', () async {
      final (r, a, b, da, db) = await team();
      final it = await SealedItem.make(a.team2!, kind: 'bundle', name: 'Job', data: Uint8List.fromList([9]));
      final j = jsonDecode(jsonEncode(it.toJson())) as Map; j['h']['name'] = 'Something else';
      final s = r.hubs[a]!.sessions.firstWhere((s) => s.state == SessionState.open);
      await s.send('drop', 'item', Map<String, dynamic>.from(j));
      await settle(400);
      expect(db.pending, isEmpty);
      await r.stop();
    });
  });

  group('teams', () {
    test('v2.35.1: leaving leaves you in no team; Start a new team makes you admin of a fresh one', () async {
      final a = await phone('Ann');
      a.addMember('Bob');
      await a.upgrade();
      final oldId = a.teamId;
      await a.leaveTeam();
      expect(a.noTeam, isTrue); expect(a.inTeam, isFalse);
      expect(a.teamName, 'No team');
      await a.startNewTeam('Line 3 nights');
      expect(a.noTeam, isFalse);
      expect(a.teamName, 'Line 3 nights'); expect(a.isAdmin, isTrue); expect(a.teamId, isNot(oldId));
      expect(a.canManage, isTrue);
    });
    test('phone number cleaned for wa.me and kept in the profile', () {
      expect(cleanPhone('+44 7700 900-123'), '447700900123');
      expect(cleanPhone('0044 7700'), '447700');
      final m = Member.fromJson(Member(id: 'M1', name: 'X', updated: 1, phone: '447700900123').toJson());
      expect(m.phone, '447700900123');
    });
  });

  group('WhatsApp (prefill only)', () {
    test('wa.me links, group links, shift-end prompt, brag image', () {
      expect(waUri('Tea break?', phone: '+44 7700 900123').toString(), 'https://wa.me/447700900123?text=Tea%20break%3F');
      expect(waUri('Hi').toString(), 'https://wa.me/?text=Hi');
      expect(validGroupLink('https://chat.whatsapp.com/AbCdEf123456'), isTrue);
      expect(validGroupLink('https://evil.example/AbCdEf123456'), isFalse);
      final end = DateTime(2026, 10, 14, 19);
      expect(shiftEndPrompt(DateTime(2026, 10, 14, 18, 59), end), isNull);
      expect(shiftEndPrompt(DateTime(2026, 10, 14, 19, 20), end, name: 'Ann'), startsWith('Shift done (Ann)'));
      expect(shiftEndPrompt(DateTime(2026, 10, 14, 21), end), isNull);
      final png = bragImage('Points · this week', [('Ann', '42 pts'), ('Bob', '30 pts')]);
      final im = img.decodePng(png)!;
      expect(im.width, 720);
      expect(quickMsgs.map((q) => q.label), ['Tea break', 'Running late', 'Need a hand', 'Game invite']);
    });
    testWidgets('quick message panel: tap opens wa.me with the text; the sensitive-data note is shown', (t) async {
      Uri? opened;
      waLaunch = (u) async { opened = u; return true; };
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => quickMessagePanel(c), child: const Text('go'))))));
      await t.tap(find.text('go')); await t.pumpAndSettle();
      expect(find.byKey(const Key('wa_note')), findsOneWidget);
      await t.tap(find.byKey(const Key('wa_tea'))); await t.pumpAndSettle();
      expect(opened.toString(), startsWith('https://wa.me/?text=Tea%20break'));
    });
  });

  group('Dolphin netplay', () {
    const ini = '[General]\nISOPath0 = /x\n[Analytics]\nID = abc123\nEnabled = False\n[Core]\nCPUThread = True\n';
    test('host settings: only [NetPlay] keys; analytics ID untouched; Dual Core read', () {
      final out = netplayHostIni(ini, const NetplaySetup(nick: 'Ann [x]=', traversal: 'traversal'));
      for (final k in ['Nickname = Ann x', 'NetworkMode = fixeddelay', 'BufferSize = 5', 'SyncSaves = True', 'SyncCodes = True', 'TraversalChoice = traversal', 'HostPort = 2626']) { expect(out, contains(k)); }
      expect(out, contains('ID = abc123'), reason: 'left as it was, never copied anywhere');
      expect(out.split('ID = ').length, 2);
      expect(dualCoreOn(ini), isTrue);
      expect(dualCoreOn(ini.replaceAll('CPUThread = True', 'CPUThread = False')), isFalse);
    });
    test('guest settings: address + port (same Wi-Fi) or host code (internet)', () {
      final d = netplayGuestIni(ini, 'Bob', address: '192.168.1.40', port: 2626);
      expect(d, contains('TraversalChoice = direct')); expect(d, contains('Address = 192.168.1.40')); expect(d, contains('ConnectPort = 2626'));
      final h = netplayGuestIni(ini, 'Bob', hostCode: 'a1b2-c3d4');
      expect(h, contains('TraversalChoice = traversal')); expect(h, contains('HostCode = a1b2c3d4'));
    });
    test('WhatsApp invite code round-trips; pre-flight flags hash, version and Dual Core', () {
      const c = NetplayCode(game: 'Melee', sha: 'abc', ver: '2609', hostCode: 'ff00aa11');
      final back = NetplayCode.parse('Some text ${c.message()} more')!;
      expect(back.game, 'Melee'); expect(back.hostCode, 'ff00aa11'); expect(back.ver, '2609');
      expect(NetplayCode.parse('nothing here'), isNull);
      expect(preflight(mySha: 'abc', theirSha: 'abc', myVer: '2609', theirVer: '2609', myDualCore: false), isEmpty);
      final w = preflight(mySha: 'abd', theirSha: 'abc', myVer: '2609', theirVer: '2610', myDualCore: true, theirDualCore: true);
      expect(w, hasLength(3)); expect(w.last, contains('both phones'));
      expect(preflight(mySha: null, theirSha: 'abc', myVer: null, theirVer: '', myDualCore: false).single, contains('don\'t have'));
    });
  });

  group('game night', () {
    test('start, join, ready; merging two phones keeps each person\'s newest answer', () async {
      final g = GameNight()..persist = false;
      TeamStore.i.persist = false;
      if (TeamStore.i.selfId.isEmpty) await TeamStore.i.load(myName: 'Me');
      await g.start('Mario Kart', DateTime.now().add(const Duration(hours: 2)));
      expect(g.current!.inNow, hasLength(1));
      await g.setReady(true);
      expect(g.current!.readyCount, 1);
      final other = Night.fromJson(jsonDecode(jsonEncode(g.current!.toJson())));
      other.players['Mbob'] = NightPlayer('Mbob', 'Bob', ready: false, u: TeamStore.now() + 5);
      g.merge(other);
      expect(g.current!.inNow.map((p) => p.name), containsAll(['Bob']));
      await g.leave();
      expect(g.iAmIn, isFalse);
      await g.end();
      expect(g.current, isNull);
    });
  });

  group('screens', () {
    setUp(() async {
      await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load()]);
      TeamStore.i.persist = false;
      if (TeamStore.i.selfId.isEmpty) await TeamStore.i.load(myName: 'Me');
      await CrewStore.i.load();
    });
    testWidgets('Team page: Your team hero (badge, name, nearby, Team), then Play, Fun and Share', (t) async {
      await t.binding.setSurfaceSize(const Size(412, 6000));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(const MaterialApp(home: Shell(initialTab: 0, initialPage: CrewScreen())));
      for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
      expect(find.byType(TeamBadge), findsOneWidget);
      expect(find.byKey(const Key('team_name')), findsOneWidget);
      expect(find.byKey(const Key('team_nearby')), findsOneWidget);
      for (final k in ['hq_team', 'hq_link', 'hq_join', 'hq_wa', 'h2h_tile', 'crew_send_tile', 'received_tile', 'crew_sync_tile', 'wa_note_crew']) { expect(find.byKey(Key(k)), findsWidgets, reason: k); }
      for (final k in ['hq_night', 'night_tile', 'tourney_tile', 'season_tile', 'lb_people', 'crew_team_tile', 'crew_join_tile']) { expect(find.byKey(Key(k)), findsNothing, reason: k); }
      for (final h in ['PLAY', 'FUN', 'SEND & RECEIVE']) { expect(find.text(h), findsOneWidget, reason: h); }
      await t.tap(find.byKey(const Key('hq_team')));
      for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
      expect(find.byKey(const Key('team_new'), skipOffstage: false), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
    testWidgets('Send to team asks for team security first when the team isn\'t upgraded', (t) async {
      final dr = CrewDrop.i..team = (() => null);
      addTearDown(() => dr.team = () => TeamStore.i.team2);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => sendToCrew(c, const CrewPayload(kind: 'photo', name: 'x')), child: const Text('go'))))));
      await t.tap(find.text('go')); await t.pumpAndSettle();
      expect(find.byKey(const Key('drop_upgrade')), findsOneWidget);
    });
    testWidgets('Home has the small Team card', (t) async {
      await t.binding.setSurfaceSize(const Size(412, 2400));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(const MaterialApp(home: Shell(initialTab: 0)));
      for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
      expect(find.byType(HomeCrewCard), findsOneWidget);
      expect(find.byKey(const Key('home_crew_line')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  });
}
