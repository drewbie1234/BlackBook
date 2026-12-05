import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crew_join.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/crewsec/team2.dart';
import 'package:fix_it/emu_link.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/team_link.dart';

Future<void> initPhone(TeamStore s, String name) async {
  s.persist = false;
  s.fromJson({'self': 'M$name', 'team': 'T$name', 'name': 'Team $name', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)), 'members': [Member(id: 'M$name', name: name, updated: 1).toJson()]}, restore: true);
  await s.initSec(store: MemorySecrets());
}

Future<void> startInvite() async {
  await initPhone(TeamStore.i, 'Bob');
  final admin = TeamStore();
  await initPhone(admin, 'Ann');
  await admin.createTeam('Line 3');
  TeamStore.i.startJoin(await admin.newInvite());
}

class _KeepChannel extends LinkChannel {
  @override
  String get name => 'keep';
  @override
  Future<void> onMessage(LinkSession s, LinkMessage m) async {}
}

void main() {
  final originalCheck = crewPermCheck;
  final originalNearby = teamLinkNearbyTransport;
  final originalLogFile = TeamLinkLog.file;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TeamLinkLog.file = () async => null;
    CableLink.i.hub = null;
  });
  tearDown(() async {
    await CableLink.i.hub?.stop();
    CableLink.i.hub = null;
    crewPermCheck = originalCheck;
    teamLinkNearbyTransport = originalNearby;
    TeamLinkLog.file = originalLogFile;
    CrewLink.debugSink = null;
    TeamStore.i.cancelJoin();
  });

  testWidgets('a denied first start reports no usable transport; granting Nearby recovers the same hub', (t) async {
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) { ctx = c; return const SizedBox(); })));
    await t.runAsync(() async {
      await startInvite();
      crewPermCheck = ({bool ask = true}) async => const [PermLine('perm_bt_on', 'Bluetooth', '', false, '')];
      final h = (await ensureTeamLink(ctx))!;
      expect(h.transports.map((x) => x.name), ['wifi']);
      // v2.38.2: with Nearby left out, Wi-Fi is the only way left, so it runs even for a joiner (it used to be skipped: a dead end)
      expect(h.activeTransports, {'wifi'});
      expect(linkPhase(h).$1, JoinPhase.looking);

      var rechecks = 0;
      crewPermCheck = ({bool ask = true}) async { rechecks++; return const [PermLine('perm_bt_on', 'Bluetooth', '', true, '')]; };
      teamLinkNearbyTransport = () => MemoryTransport(MemoryNetwork(), 'bob', kind: 'nearby');
      final again = (await ensureTeamLink(ctx))!;
      expect(linkPhase(again).$1, JoinPhase.looking, reason: 'Successful recovery clears the earlier no-transport error immediately.');
      await again.retryNow();
      expect(again, same(h));
      expect(rechecks, 1);
      expect(again.running, isTrue);
      expect(again.failed, isEmpty);
      expect(again.activeTransports, {'wifi', 'nearby'}); // v2.38.2: Wi-Fi was started while Nearby was down and is left running
      expect(linkPhase(again).$1, JoinPhase.looking);
      expect(again.transports.where((x) => x.name == 'nearby'), hasLength(1));
    });
  });

  testWidgets('recovering Nearby preserves a live Wi-Fi session and registered channels', (t) async {
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) { ctx = c; return const SizedBox(); })));
    await t.runAsync(() async {
      final net = MemoryNetwork();
      CrewLink mk(String name) => CrewLink(transports: [MemoryTransport(net, name, kind: 'wifi')],
          identity: () => CrewIdentity(crewId: 'T1', key: Uint8List(32)..fillRange(0, 32, 7), me: name, myName: name), confirmCode: (_, _) async => true);
      final h = mk('Bob'), other = mk('Ann');
      try {
        final keep = _KeepChannel();
        h.register(keep);
        await h.start(); await other.start();
        for (var i = 0; i < 50 && h.peers.isEmpty; i++) { await Future<void>.delayed(Duration.zero); }
        final session = await h.connect(h.peers.values.first);
        await session.opened;
        CableLink.i.useHub(h);
        crewPermCheck = ({bool ask = true}) async => const [PermLine('perm_bt_on', 'Bluetooth', '', true, '')];
        teamLinkNearbyTransport = () => MemoryTransport(MemoryNetwork(), 'bob', kind: 'nearby');
        final again = await ensureTeamLink(ctx);
        expect(again, same(h));
        expect(h.channels['keep'], same(keep));
        expect(h.activeTransports, {'wifi', 'nearby'});
        expect(session.state, SessionState.open);
        expect(h.sessions, contains(session));
        expect(other.sessions.single.state, SessionState.open);
      } finally {
        await h.stop(); await other.stop();
      }
    });
  });

  testWidgets('concurrent setup requests share one permission prompt and one hub', (t) async {
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) { ctx = c; return const SizedBox(); })));
    await t.runAsync(() async {
      await startInvite();
      final permission = Completer<List<PermLine>>();
      var asks = 0, built = 0;
      crewPermCheck = ({bool ask = true}) { asks++; return permission.future; };
      teamLinkNearbyTransport = () { built++; return MemoryTransport(MemoryNetwork(), 'bob', kind: 'nearby'); };
      final first = ensureTeamLink(ctx), second = ensureTeamLink(ctx);
      permission.complete(const [PermLine('perm_bt_on', 'Bluetooth', '', true, '')]);
      final hubs = await Future.wait([first, second]);
      expect(asks, 1);
      expect(built, 1);
      expect(hubs.first, same(hubs.last));
      expect(hubs.first!.activeTransports, {'nearby'});
    });
  });
}
