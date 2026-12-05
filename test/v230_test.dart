import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/dolphin_netplay.dart';
import 'package:fix_it/emu_screen.dart' show PlatformTile;
import 'package:fix_it/ext_emu.dart';
import 'package:fix_it/library.dart';
import 'package:fix_it/team.dart';

Future<void> settle([int n = 120]) async { for (var i = 0; i < n; i++) { await Future<void>.delayed(Duration.zero); } }
TeamStore phone(String name, [List<String> others = const []]) {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': 'M$name', 'team': 'T1', 'name': 'Team', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)),
    'members': [Member(id: 'M$name', name: name, updated: 1).toJson(), for (final o in others) Member(id: 'M$o', name: o, updated: 1).toJson()]}, restore: true);
  return s;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Dolphin version: 2609+ needed, mismatch warned', () {
    expect(dolphinBuild('2609'), 2609); expect(dolphinBuild('2609a'), 2609); expect(dolphinBuild('5.0-2609'), 2609); expect(dolphinBuild('2606a'), 2606); expect(dolphinBuild('5.0-21088'), isNull);
    expect(versionWarnings('2609', '2609', 'Alex'), isEmpty);
    expect(versionWarnings('2606a', '2609', 'Alex').join(), contains('needs 2609'));
    expect(versionWarnings('2609', '2603', 'Alex').join(), contains('Alex\'s Dolphin is 2603'));
    expect(versionWarnings('2609', '2609a', 'Alex').single, contains('Different Dolphin versions'));
    expect(versionWarnings(null, '2609', 'Alex').single, contains('couldn\'t be read'));
  });

  test('host IP: Wi-Fi / hotspot address, not mobile data; steps carry IP and port', () {
    expect(pickLocalIp(['100.64.3.2', '192.168.1.40']), '192.168.1.40');
    expect(pickLocalIp(['172.20.10.2']), '172.20.10.2');
    expect(pickLocalIp(['100.64.3.2']), isNull);
    expect(joinSteps('192.168.1.40', 2626).join(), allOf(contains('192.168.1.40'), contains('2626'), contains('Connect')));
    expect(hostSteps('Melee', '192.168.1.40', 2626).join(), allOf(contains('Host'), contains('Melee')));
  });

  test('invite over Team Link: hash compared (file never sent), answer returns with the guest\'s version', () async {
    final a = phone('Ann', ['Bob']), b = phone('Bob', ['Ann']);
    final net = MemoryNetwork();
    final la = CrewLinkService.build(transports: [MemoryTransport(net, 'a', maxFrame: 600)], store: a, confirm: (s, c) async => true);
    final lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b', maxFrame: 600)], store: b, confirm: (s, c) async => true);
    final da = DolphinNetplay()..useHub(la)..version = ((_) async => '2609')..hash = ((u) async => 'sha-$u')..ip = (() async => '192.168.1.40');
    final db = DolphinNetplay()..useHub(lb)..version = ((_) async => '2609')..hash = ((u) async => 'sha-$u');
    await la.start(); await lb.start(); await settle();
    final s = await la.connect(la.peers.values.single); await s.opened; await settle();
    final g = ExtGame(id: 'X1', app: 'dolphin', name: 'Melee (USA).iso', uri: 'melee', size: 1459978240);
    final f = da.invite(s, g, 'org.dolphinemu.dolphinemu');
    await settle();
    final v = db.invites.single;
    expect(v.game, 'Melee'); expect(v.sha, 'sha-melee'); expect(v.ip, '192.168.1.40'); expect(v.port, kDolphinPort); expect(v.ver, '2609');
    final mineGames = [ExtGame(id: 'Y', app: 'dolphin', name: 'Other.iso', uri: 'other'), ExtGame(id: 'Z', app: 'dolphin', name: 'Melee.iso', uri: 'melee')];
    expect((await db.mine(v.sha, games: mineGames))!.id, 'Z');
    expect(await db.mine('sha-nope', games: mineGames), isNull);
    await db.answer(v, true, ver: '2609');
    await settle();
    final r = await f;
    expect(r['ok'], true); expect(r['v'], '2609');
    expect(g.sha, 'sha-melee', reason: 'hash worked out once and kept');
    await la.stop(); await lb.stop();
  });

  testWidgets('GameCube / Wii tile shows the Netplay badge and hint', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: PlatformTile(consoleById('gcwii'), 0, onAdd: () {}, onSettings: () {}))));
    expect(find.textContaining('Netplay'), findsOneWidget);
    // v2.31.1: the netplay hint moved into the ⚙ panel (PlatformTile.about)
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) => PlatformTile.about(c, consoleById('gcwii'))))));
    expect(find.byKey(const Key('netplay_hint')), findsOneWidget);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: PlatformTile(consoleById('ps2'), 0, onAdd: () {}, onSettings: () {}))));
    expect(find.byKey(const Key('netplay_hint')), findsNothing);
  });
}
