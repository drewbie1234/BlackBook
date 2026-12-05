import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/emu_cores.dart';
import 'package:fix_it/emu_link.dart';
import 'package:fix_it/emu_store.dart';
import 'package:fix_it/ext_emu.dart';
import 'package:fix_it/library.dart';
import 'package:fix_it/players.dart';
import 'package:fix_it/controllers.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/versus.dart';
import 'link_cable_test.dart' show FakeNative;

TeamStore phone(String name, [List<String> others = const []]) {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': 'M$name', 'team': 'T1', 'name': 'Team', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)),
    'members': [Member(id: 'M$name', name: name, updated: 1).toJson(), for (final o in others) Member(id: 'M$o', name: o, updated: 1).toJson()]}, restore: true);
  return s;
}

Future<void> settle() async { for (var i = 0; i < 80; i++) { await Future<void>.delayed(Duration.zero); } }

void main() {
  test('Add game detects the console from the file (and asks when it could be two)', () {
    List<String> d(String n, int mb) => [for (final c in detectConsoles(n, mb << 20)) c.id];
    expect(d('Kart.gba', 16), ['gba']);
    expect(d('Kart.sfc', 2), ['snes']);
    expect(d('Brawl.md', 2), ['md']);
    expect(d('Racer.chd', 380), ['psx']);
    expect(d('Racer.chd', 2100), ['ps2']);
    expect(d('Kart.rvz', 900), ['gcwii']);
    expect(d('Party.wbfs', 4300), ['gcwii']);
    expect(d('Disc.iso', 600), ['psx', 'gcwii'], reason: 'v2.30.2: CD-sized iso can be a small or NKit GameCube disc; the header decides');
    expect(d('Disc.iso', 4300), unorderedEquals(['gcwii', 'ps2']), reason: 'big iso: GameCube/Wii or PS2, so ask');
    expect(d('Game.cso', 1000), ['ps2']);
    expect(d('notes.pdf', 1), isEmpty);
  });

  test('one library grouped by console in a fixed order; Continue is the last played', () {
    final now = DateTime(2026, 10, 13, 8);
    final games = [
      GameItem.rom(Rom(id: 'a', name: 'Kart', core: mgbaCore.id, system: 'gba', ext: 'gba', bytes: 1, added: now, played: now.subtract(const Duration(hours: 2)))),
      GameItem.ext(ExtGame(id: 'x', app: 'nethersx2', name: 'Football (PS2).chd', uri: 'content://x', played: now.subtract(const Duration(minutes: 5)))),
      GameItem.rom(Rom(id: 'b', name: 'Pong', core: bsnesCore.id, system: 'snes', ext: 'sfc', bytes: 1, added: now)),
      GameItem.ext(ExtGame(id: 'y', app: 'dolphin', name: 'Party.wbfs', uri: 'content://y')),
    ];
    expect([for (final (k, l) in library(games)) '${k.id}:${l.length}'], ['gba:1', 'snes:1', 'gcwii:1', 'ps2:1']);
    expect(lastPlayed(games)!.name, 'Football', reason: 'external games count for Continue too');
    expect(linkModeOf(games[0]), contains('Link cable'));
    expect(linkModeOf(games[2]), contains('Two players'));
    expect(linkModeOf(games[1]), contains('Local only'));
  });

  test('result status: pending and disputed never count; unconfirmed does', () {
    final s = phone('Ann', ['Bob']);
    s.putResult('R1', 'MAnn', 'link', note: 'x', status: 'pending');
    s.putResult('R2', 'MAnn', 'link', note: 'x', status: 'disputed');
    s.addScore('MAnn', 'duel', 1, status: 'unconfirmed');
    expect(s.board('link', Period.all, Grouping.people), isEmpty);
    expect(s.board('duel', Period.all, Grouping.people).single.value, 1);
    expect(seasonWins(s), 1);
    s.putResult('R1', 'MAnn', 'link', note: 'x', status: '');
    expect(s.board('link', Period.all, Grouping.people).single.value, 1);
    // status survives sync
    final b = phone('Bob', ['Ann'])..merge(s.shareable());
    expect(b.scores['R2']!.status, 'disputed');
    expect(b.scores['R1']!.status, '');
  });

  Future<(CableLink, CableLink, TeamStore, TeamStore, Future<void> Function())> pair() async {
    final a = phone('Ann', ['Bob']), b = phone('Bob', ['Ann']);
    final net = MemoryNetwork();
    final la = CrewLinkService.build(transports: [MemoryTransport(net, 'a', maxFrame: 600)], store: a, confirm: (s, c) async => true);
    final lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b', maxFrame: 600)], store: b, confirm: (s, c) async => true);
    final ca = CableLink(FakeNative())..useHub(la)..resultStore = () => a;
    final cb = CableLink(FakeNative())..useHub(lb)..resultStore = () => b;
    await la.start(); await lb.start(); await settle();
    final s = await la.connect(la.peers.values.single); await s.opened; await settle();
    ca.session = s;
    return (ca, cb, a, b, () async { await la.stop(); await lb.stop(); });
  }

  test('linked Who won?: both phones agree → one counted entry with the same id on both', () async {
    final (ca, cb, a, b, stop) = await pair();
    final f = ca.propose(iWon: true, game: 'Kart');
    await settle();
    expect(cb.claims.single.winner, a.selfId, reason: 'Bob is asked: Ann says she won');
    final id = cb.claims.single.id;
    expect(a.scores[id]!.status, 'pending');
    expect(a.board('link', Period.all, Grouping.people), isEmpty, reason: 'not counted until agreed');
    await cb.answer(cb.claims.single, true, game: 'Kart');
    expect(await f, isTrue);
    expect(a.scores[id]!.status, ''); expect(b.scores[id]!.status, '');
    expect(a.scores[id]!.member, 'MAnn'); expect(b.scores[id]!.member, 'MAnn');
    a.merge(b.shareable());
    expect(a.scores.values.where((e) => e.kind == 'link').length, 1, reason: 'same id: one entry after sync');
    await stop();
  });

  test('linked Who won?: disagree → disputed on both, not counted; no answer → pending', () async {
    final (ca, cb, a, b, stop) = await pair();
    final f = ca.propose(iWon: false);
    await settle();
    expect(cb.claims.single.winner, b.selfId);
    final id = cb.claims.single.id;
    await cb.answer(cb.claims.single, false);
    expect(await f, isFalse);
    expect(a.scores[id]!.status, 'disputed'); expect(b.scores[id]!.status, 'disputed');
    expect(b.board('link', Period.all, Grouping.people), isEmpty);
    final g = ca.propose(iWon: true, wait: const Duration(milliseconds: 50));
    expect(await g, isNull);
    expect(a.scores.values.where((e) => e.status == 'pending').length, 1);
    await stop();
  });

  test('players: pads remembered by id, first free player, capped by the core; multitap', () async {
    final p = Players()..persist = false..demo = const [PadInfo('p1', 'Pad A'), PadInfo('p2', 'Pad B'), PadInfo('p3', 'Pad C')];
    await p.refresh();
    expect([p.playerOf('p1'), p.playerOf('p2'), p.playerOf('p3')], [0, 1, 2]);
    p.set('p3', player: 3, member: 'MBob');
    expect(p.activePlayers(bsnesCore), 4);
    expect(p.activePlayers(clownCore), 2);
    expect(p.activePlayers(mgbaCore), 1);
    expect(p.startOptions(pcsxCore), {'pcsx_rearmed_multitap': 'port 1'});
    expect(p.startOptions(bsnesCore), isEmpty);
    expect(p.members(), ['MBob']);
    p.demo = const [PadInfo('p3', 'Pad C')];
    await p.refresh();
    expect(p.playerOf('p3'), 3, reason: 'remembered');
  });

  testWidgets('players panel lists pads with P1-P4, team member and test; TV tip', (t) async {
    Players.i = Players()..persist = false..demo = const [PadInfo('p1', '8BitDo Pro 2')];
    Controllers.i = Controllers()..persist = false;
    TeamStore.i.persist = false;
    t.view.physicalSize = const Size(1200, 5000); t.view.devicePixelRatio = 1; addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => showPlayersPanel(c, core: clownCore), child: const Text('open'))))));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('8BitDo Pro 2'), findsOneWidget);
    expect(find.byKey(const Key('pad_p2_p1')), findsOneWidget);
    expect(find.byKey(const Key('pad_member_p1')), findsOneWidget);
    expect(find.byKey(const Key('tv_tip')), findsOneWidget);
    expect(find.textContaining('up to 2 players'), findsOneWidget);
  });
}
