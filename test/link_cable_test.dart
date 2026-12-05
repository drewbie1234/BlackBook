import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/emu_link.dart';
import 'package:fix_it/emu_link_screen.dart';
import 'package:fix_it/emu_screen.dart';
import 'package:fix_it/emu_store.dart';
import 'package:fix_it/team.dart';

/// Stands in for the native core: records what the cable delivers, and can emit records like the core does.
class FakeNative extends CableNative {
  int role = -1, attaches = 0, detaches = 0;
  final got = BytesBuilder();
  bool net = false;
  @override
  Future<int> attach(int r, {bool netplay = false}) async { role = r; net = netplay; attaches++; return 0; }
  @override
  Future<void> detach() async { detaches++; }
  @override
  Future<void> rx(Uint8List b) async => got.add(b);
  @override
  Future<List<int>> stats() async => [25, 10, 0, 1, 40, 0];
  void emit(List<int> b) => onTx?.call(Uint8List.fromList(b));
}

TeamStore phone(String name) {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': 'M$name', 'team': 'T1', 'name': 'Team', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)), 'members': [Member(id: 'M$name', name: name, updated: 1).toJson()]}, restore: true);
  return s;
}

Future<void> settle() async { for (var i = 0; i < 80; i++) { await Future<void>.delayed(Duration.zero); } }

void main() {
  test('family: GB and GBC games share a cable, GBA has its own', () {
    expect(linkFamily('gb'), 'gb'); expect(linkFamily('gbc'), 'gb'); expect(linkFamily('gba'), 'gba');
  });

  test('v2.22 netplay: SNES / Mega Drive invites use frame-input netplay, not the cable', () async {
    expect(linkFamily('snes'), 'snes'); expect(usesCable('snes'), isFalse); expect(usesCable('gb'), isTrue);
    final a = phone('Ann'), b = phone('Bob');
    final net = MemoryNetwork();
    final la = CrewLinkService.build(transports: [MemoryTransport(net, 'a', maxFrame: 600)], store: a, confirm: (s, c) async => true);
    final lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b', maxFrame: 600)], store: b, confirm: (s, c) async => true);
    final na = FakeNative(), nb = FakeNative();
    final ca = CableLink(na)..useHub(la), cb = CableLink(nb)..useHub(lb);
    await la.start(); await lb.start(); await settle();
    final s = await la.connect(la.peers.values.single); await s.opened; await settle();
    await ca.gameStarted(true);
    await ca.host(s, 'snes'); await settle();
    expect(cb.invite!.family, 'snes');
    expect(cb.status, contains('two-player Super Nintendo'));
    await cb.accept(); await cb.gameStarted(true); await settle();
    expect(ca.linked && cb.linked, isTrue);
    expect(na.net && nb.net, isTrue, reason: 'native attaches in netplay mode');
    expect(na.role, 0); expect(nb.role, 1, reason: 'host is player 1, guest player 2');
    await ca.unlink(); await settle();
    await la.stop(); await lb.stop();
  });

  test('host → invite → guest accepts → both games running → cable attaches; records flow both ways; unlink', () async {
    final a = phone('Ann'), b = phone('Bob');
    final net = MemoryNetwork();
    final ta = MemoryTransport(net, 'a', maxFrame: 600), tb = MemoryTransport(net, 'b', maxFrame: 600);
    final la = CrewLinkService.build(transports: [ta], store: a, confirm: (s, c) async => true);
    final lb = CrewLinkService.build(transports: [tb], store: b, confirm: (s, c) async => true);
    final na = FakeNative(), nb = FakeNative();
    final ca = CableLink(na)..useHub(la), cb = CableLink(nb)..useHub(lb);
    await la.start(); await lb.start(); await settle();
    final s = await la.connect(la.peers.values.single); await s.opened; await settle();

    await ca.gameStarted(true);           // host already playing (opened from the pause panel)
    await ca.host(s, 'gba'); await settle();
    expect(cb.state, CableState.invited);
    expect(cb.invite!.family, 'gba');
    expect(na.attaches, 0, reason: 'host waits for the guest\'s game');

    await cb.accept(); await settle();
    expect(ca.state, CableState.waiting);
    await cb.gameStarted(true); await settle();
    expect(nb.role, 1); expect(na.role, 0);
    expect(ca.linked && cb.linked, isTrue);

    final rec = List.generate(48, (i) => i); // three 16-byte records in one burst
    na.emit(rec.sublist(0, 16)); na.emit(rec.sublist(16, 48)); await settle();
    expect(nb.got.toBytes(), rec);
    nb.emit(List.filled(16, 9)); await settle();
    expect(na.got.toBytes(), List.filled(16, 9));
    expect(ca.sentRecords, 3); expect(cb.gotRecords, 3);

    await ca.poll();
    expect(ca.health(), 'Linked · Bob · 25 ms');
    expect(ca.logResult(a, iWon: true, game: 'My FireRed'), 'Win logged for you');
    expect(a.board('link', Period.all, Grouping.people).first.label, 'Ann');
    expect(cb.logResult(b, iWon: false), contains('Win logged for'));
    expect(b.scores.values.where((e) => e.kind == 'link').single.member, 'MAnn');

    await cb.unlink(); await settle();
    expect(nb.detaches, 1); expect(na.detaches, 1);
    expect(ca.state, CableState.ended); expect(ca.status, contains('unplugged'));
    await la.stop(); await lb.stop();
  });

  test('nothing about the game crosses: the invite carries only the family', () async {
    final a = phone('Ann'), b = phone('Bob');
    final net = MemoryNetwork();
    final ta = MemoryTransport(net, 'a'), tb = MemoryTransport(net, 'b');
    final la = CrewLinkService.build(transports: [ta], store: a, confirm: (s, c) async => true);
    final lb = CrewLinkService.build(transports: [tb], store: b, confirm: (s, c) async => true);
    final msgs = <LinkMessage>[];
    final cb = CableLink(FakeNative());
    lb.register(_Spy(cb, msgs)); cb.hub = lb;
    final ca = CableLink(FakeNative())..useHub(la);
    await la.start(); await lb.start(); await settle();
    final s = await la.connect(la.peers.values.single); await s.opened; await settle();
    await ca.host(s, 'gb'); await settle();
    expect(msgs.single.type, 'invite');
    expect(msgs.single.body.keys.toSet(), {'v', 'fam'});
    expect(cb.invite!.family, 'gb');
    await cb.decline(); await settle();
    expect(ca.state, CableState.ended); expect(ca.status, contains('no thanks'));
    await la.stop(); await lb.stop();
  });

  test('a second invite while busy is declined automatically', () async {
    final a = phone('Ann'), b = phone('Bob');
    final net = MemoryNetwork();
    final la = CrewLinkService.build(transports: [MemoryTransport(net, 'a')], store: a, confirm: (s, c) async => true);
    final lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b')], store: b, confirm: (s, c) async => true);
    final ca = CableLink(FakeNative())..useHub(la), cb = CableLink(FakeNative())..useHub(lb);
    await la.start(); await lb.start(); await settle();
    final s = await la.connect(la.peers.values.single); await s.opened; await settle();
    cb.state = CableState.waiting; // already in another link
    await ca.host(s, 'gba'); await settle();
    expect(ca.state, CableState.ended); expect(ca.status, contains('busy'));
    await la.stop(); await lb.stop();
  });

  testWidgets('Arcade has a Link cable card; host and join panels; linked game chip and pause panel', (t) async {
    t.view.physicalSize = const Size(1080, 2340); t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: LinkCableScreen(demo: 'host')));
    await t.pump();
    expect(find.text('Connected to Alex Reed'), findsOneWidget);
    expect(find.text('HOST A GAME'), findsOneWidget);
    expect(find.text('My FireRed'), findsOneWidget);
    expect(find.byKey(const Key('cable_note')), findsOneWidget);
    await t.pumpWidget(const MaterialApp(home: LinkCableScreen(demo: 'join', key: ValueKey('j'))));
    await t.pump();
    expect(find.textContaining('Pick your own Game Boy Advance game'), findsOneWidget);
    expect(find.text('Crystal'), findsNothing, reason: 'only games of the same family');
    final rom = Rom(id: 'x', name: 'My FireRed', core: 'mgba_libretro', system: 'gba', ext: 'gba', bytes: 1, added: DateTime(2026));
    await t.pumpWidget(MaterialApp(home: PlayScreen(rom: rom, demoFrame: MemoryImage(_png), demoLinked: 'Alex Reed')));
    await t.pump();
    expect(find.byKey(const Key('link_chip')), findsOneWidget);
    expect(find.byKey(const Key('emu_ff')), findsNothing);
    await t.tap(find.byKey(const Key('emu_menu')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('emu_linked')), findsOneWidget);
    expect(find.byKey(const Key('save_slot_1')), findsNothing);
    await t.tap(find.byKey(const Key('emu_log_result')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('result_me')));
    await t.pumpAndSettle();
    expect(find.text('Asked Alex Reed to agree'), findsOneWidget);
  });

  testWidgets('v2.22 Two players: netplay host/join lists only SNES / Mega Drive games; pause panel; local two players', (t) async {
    t.view.physicalSize = const Size(1080, 2340); t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: LinkCableScreen(demo: 'host', netplay: true)));
    await t.pump();
    expect(find.text('My Super Kart'), findsOneWidget);
    expect(find.text('Street brawler'), findsOneWidget);
    expect(find.text('My FireRed'), findsNothing);
    await t.scrollUntilVisible(find.byKey(const Key('cable_note')), 200, scrollable: find.descendant(of: find.byKey(const Key('cable_list')), matching: find.byType(Scrollable)));
    expect(find.textContaining('Only button presses travel'), findsOneWidget);
    await t.pumpWidget(const MaterialApp(home: LinkCableScreen(demo: 'join', netplay: true, key: ValueKey('j'))));
    await t.pump();
    expect(find.textContaining('Pick your own Super Nintendo game'), findsOneWidget);
    expect(find.text('Street brawler'), findsNothing, reason: 'same system only');
    final rom = Rom(id: 'k', name: 'My Super Kart', core: 'bsnes_libretro', system: 'snes', ext: 'sfc', bytes: 1, added: DateTime(2026));
    await t.pumpWidget(MaterialApp(home: PlayScreen(rom: rom, demoFrame: MemoryImage(_png), demoLinked: 'Alex Reed')));
    await t.pump();
    await t.tap(find.byKey(const Key('emu_menu')));
    await t.pumpAndSettle();
    expect(find.textContaining('Playing with Alex Reed · you are player'), findsOneWidget);
    expect(find.text('Reset game'), findsNothing);
    await t.tap(find.byKey(const Key('emu_resume')));
    await t.pumpAndSettle();
    await t.pumpWidget(MaterialApp(home: PlayScreen(key: const ValueKey('p2'), rom: rom, demoFrame: MemoryImage(_png))));
    await t.pump();
    await t.tap(find.byKey(const Key('emu_menu')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('pause_panel')), findsOneWidget);
    await t.dragUntilVisible(find.text('Play with team mate'), find.byKey(const Key('pause_panel')), const Offset(0, -100));
    await t.dragUntilVisible(find.byKey(const Key('emu_two_players')), find.byKey(const Key('pause_panel')), const Offset(0, -150));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('emu_two_players')));
    await t.pumpAndSettle();
    expect(t.widget<SwitchListTile>(find.byKey(const Key('emu_two_players'))).value, isTrue);
  });
}

final _png = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, 0, 0, 0, 1, 8, 2, 0, 0, 0, 144, 119, 83, 222, 0, 0, 0, 12, 73, 68, 65, 84, 120, 156, 99, 96, 96, 96, 0, 0, 0, 4, 0, 1, 246, 23, 56, 85, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130]);

class _Spy extends LinkChannel {
  final CableLink inner;
  final List<LinkMessage> seen;
  _Spy(this.inner, this.seen);
  @override
  String get name => 'cable';
  @override
  Future<void> onMessage(LinkSession s, LinkMessage m) { seen.add(m); return inner.onMessage(s, m); }
}
