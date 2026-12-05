// v2.33.3 Edit team: name + photo, admin only, synced over Crew Link (signed team log).
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/crewsec/team2.dart' show MemorySecrets;
import 'package:fix_it/crew.dart';
import 'package:fix_it/team.dart';

Future<void> settle([int n = 300]) async { for (var i = 0; i < n; i++) { await Future<void>.delayed(Duration.zero); } }
Future<TeamStore> phone(String name, String team) async {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': 'M$name', 'team': team, 'name': 'Team', 'key': base64.encode(Uint8List(32)), 'members': [Member(id: 'M$name', name: name, updated: 1).toJson()]}, restore: true);
  await s.initSec(store: MemorySecrets());
  return s;
}
Uint8List jpg() => Uint8List.fromList(img.encodeJpg(img.Image(width: 640, height: 480)..clear(img.ColorRgb8(200, 80, 40))));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('team photo is shrunk to a small square JPEG', () {
    final b = teamPhotoB64(jpg());
    expect(b, isNotEmpty);
    expect(b.length, lessThan(40000));
    final im = img.decodeJpg(base64.decode(b))!;
    expect([im.width, im.height], [192, 192]);
  });

  test('admin renames and sets a photo; a member gets both over Team Link; a member cannot change it', () async {
    final net = MemoryNetwork();
    final a = await phone('Ann', 'TA'), b = await phone('Bob', 'TB');
    await a.createTeam('Line 3');
    b.startJoin(await a.newInvite());
    final la = CrewLinkService.build(transports: [MemoryTransport(net, 'a', maxFrame: 30000)], store: a, confirm: (s, c) async => true);
    final lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b', maxFrame: 30000)], store: b, confirm: (s, c) async => true);
    await la.start(); await lb.start(); await settle();
    var s = await lb.connect(lb.peers.values.firstWhere((p) => p.name == 'Ann'));
    try { await s.opened; } catch (_) {}
    await settle();
    expect(b.upgraded, isTrue);
    expect(await b.editTeam(name: 'Bob team'), isFalse, reason: 'members are not admins');
    final ph = teamPhotoB64(jpg());
    expect(await a.editTeam(name: 'Line 3 Nights', photo: ph), isTrue);
    expect(a.teamName, 'Line 3 Nights'); expect(a.teamPhoto, ph);
    await s.close(); await settle();
    s = await lb.connect(lb.peers.values.firstWhere((p) => p.name == 'Ann'));
    try { await s.opened; } catch (_) {}
    await settle(600);
    expect(b.teamName, 'Line 3 Nights');
    expect(b.teamPhoto, ph);
    await la.stop(); await lb.stop();
  });

  testWidgets('Edit team panel: admin picks a photo and renames in one place', (t) async {
    final s = TeamStore.i..persist = false;
    await t.runAsync(() async {
      s.fromJson({'self': 'MCat', 'team': 'TC', 'name': 'Team', 'key': base64.encode(Uint8List(32)), 'members': [Member(id: 'MCat', name: 'Cat', updated: 1).toJson()]}, restore: true);
      s.sec = null;
      await s.initSec(store: MemorySecrets());
      await s.createTeam('Ours');
    });
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => editTeamPanel(c), child: const Text('go'))))));
    await t.tap(find.text('go')); await t.pumpAndSettle();
    expect(find.byKey(const Key('team_edit_panel')), findsOneWidget, reason: 'creator is admin');
    pickTeamPhoto = (_) async => jpg();
    await t.tap(find.byKey(const Key('team_photo_gallery')));
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50))); await t.pumpAndSettle();
    expect(find.byKey(const Key('team_photo_remove')), findsOneWidget);
    await t.enterText(find.byKey(const Key('team_edit_name')), 'Ours 2');
    await t.ensureVisible(find.byKey(const Key('team_edit_save'))); await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('team_edit_save')));
    for (var i = 0; i < 20 && s.teamName != 'Ours 2'; i++) { await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100))); await t.pump(); }
    await t.pumpAndSettle();
    expect(s.teamName, 'Ours 2'); expect(s.teamPhoto, isNotEmpty);
  });
}
