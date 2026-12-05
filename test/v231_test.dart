import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/controllers.dart';
import 'package:fix_it/players.dart';
import 'package:fix_it/team.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Players.i = Players()..persist = false..loaded = true;
    Controllers.i = Controllers()..persist = false..loaded = true;
  });

  test('known controllers by USB id and name', () {
    expect(identify(0x0810, 0x0001, 'Twin USB Joystick').kind, 'ps2usb');
    expect(identify(0x0079, 0x0006, 'Generic').kind, 'ps2usb');
    expect(identify(0x0e8f, 0x0003, 'x').players, 2);
    final ds3 = identify(0x054c, 0x0268, 'Sony PLAYSTATION(R)3 Controller');
    expect((ds3.kind, ds3.wireless, ds3.note!.contains('Bluetooth')), ('ds3', false, true));
    expect(identify(0x054c, 0x09cc, 'Wireless Controller').kind, 'ds4');
    expect(identify(0x054c, 0x0ce6, 'DualSense Wireless Controller').kind, 'ds5');
    expect(identify(0x045e, 0x0b13, 'Xbox Wireless Controller').kind, 'xbox');
    expect(identify(0x2dc8, 0x6003, '8BitDo Pro 2').kind, '8bitdo');
    expect(identify(0x057e, 0x2009, 'Pro Controller').kind, 'switchpro');
    expect(identify(0, 0, 'Some Gamepad').kind, 'generic');
  });

  test('PS2 adapter layout uses BUTTON_1..12; the standard layout goes by position', () {
    expect(ps2AdapterKeys[KC.button(3)], RB.b, reason: 'cross is the bottom button');
    expect(ps2AdapterKeys[KC.button(1)], RB.x);
    expect(ps2AdapterKeys[KC.button(10)], RB.start);
    expect(ps2AdapterKeys.length, 12);
    expect((standardKeys[KC.a], standardKeys[KC.b], standardKeys[KC.x], standardKeys[KC.y]), (RB.b, RB.a, RB.y, RB.x));
  });

  test('profiles: per pad, per console, saved and restored', () async {
    final c = Controllers.i..persist = true;
    c.seen['pad'] = (vendor: 0x0810, product: 1, name: 'USB', bus: 'usb');
    expect(c.profileFor('pad').keys[KC.button(3)], RB.b, reason: 'built-in layout for its kind');
    c.setProfile('pad', PadProfile(dead: .3, invLY: true));
    c.setProfile('pad', PadProfile(keys: {KC.a: RB.a}), console: 'snes');
    expect(c.profileFor('pad', 'snes').keys, {KC.a: RB.a});
    expect(c.profileFor('pad', 'gba').dead, .3);
    expect(c.hasRemap('pad', 'snes'), true);
    c.kbPlayer = 1; c.touchPlayer = -1;
    await c.save();
    final d = Controllers();
    await d.load();
    expect((d.profileFor('pad', 'gba').dead, d.profileFor('pad', 'gba').invLY, d.profileFor('pad', 'snes').keys[KC.a], d.kbPlayer, d.touchPlayer), (.3, true, RB.a, 1, -1));
    d.clearConsole('pad', 'snes');
    expect(d.profileFor('pad', 'snes').dead, .3);
  });

  test('mapping wizard records each button, moves a re-used key, can skip', () {
    final w = MapWizard();
    expect(w.asking, RB.up);
    w.feed(19); w.feed(20); w.feed(21); w.feed(22); w.feed(96);
    w.feed(96); // pressed again for A: moves
    expect(w.keys[96], RB.a);
    expect(w.keys.containsValue(RB.b), false);
    while (!w.done) { w.skip(); }
    expect(w.feed(1), false);
  });

  test('in a game: disconnect pauses, reconnect gets the same slot, join takes a free one, full, menu', () {
    final pl = Players.i..connected = [const PadInfo('a', 'Pad A'), const PadInfo('b', 'Pad B')];
    pl.set('a', player: 0); pl.set('b', player: 1);
    Controllers.i.touchPlayer = -1;
    final s = PadSession(3);
    expect(s.on('padsChanged', {'event': 'removed', 'id': 'b'}), ('pause', 'Pad B', 1));
    pl.set('b', player: 0); // something else touched the slot meanwhile
    expect(s.on('padsChanged', {'event': 'added', 'id': 'b', 'name': 'Pad B'}), ('back', 'Pad B', 1));
    expect(pl.playerOf('b'), 1);
    expect(s.on('padJoin', {'id': 'c', 'name': 'Pad C'}), ('join', 'Pad C', 2));
    expect(s.on('padJoin', {'id': 'd', 'name': 'Pad D'}), ('full', 'Pad D', -1));
    expect(s.on('padMenu', {}), ('menu', '', -1));
    expect(s.on('padsChanged', {'event': 'removed', 'id': 'unknown'}), isNull);
  });

  test('keyboard and touch take player slots; Nobody frees them', () {
    Players.i.connected = [const PadInfo('a', 'A')];
    Players.i.set('a', player: 0);
    Controllers.i..touchPlayer = -1..kbPlayer = 1;
    expect(Controllers.i.freeSlot(4), 2);
    Players.i.set('a', player: -1);
    expect(Controllers.i.freeSlot(4), 0);
  });

  test('low battery warns once per controller', () {
    Players.i.saved['a'] = (player: 0, member: '', name: 'Pad A');
    final s = PadSession(2);
    expect(s.lowOnes([{'id': 'a', 'level': .1, 'charging': false}, {'id': 'b', 'level': .1, 'charging': true}, {'id': 'c', 'level': .5}]), ['Pad A']);
    expect(s.lowOnes([{'id': 'a', 'level': .05}]), isEmpty);
  });

  testWidgets('players panel: pairing, touch / keyboard / join, per-pad tools', (t) async {
    Players.i.demo = const [PadInfo('p1', '8BitDo Pro 2')];
    TeamStore.i.persist = false;
    t.view.physicalSize = const Size(1200, 5000); t.view.devicePixelRatio = 1; addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => showPlayersPanel(c), child: const Text('go'))))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    for (final k in ['pads_pair', 'who_touch', 'who_kb', 'pads_join', 'pad_test_p1', 'pad_map_p1', 'pad_sticks_p1', 'pad_none_p1']) {
      expect(find.byKey(Key(k)), findsOneWidget, reason: k);
    }
    await t.tap(find.byKey(const Key('pads_pair')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('pair_panel')), findsOneWidget);
    expect(find.textContaining('DualShock 3'), findsWidgets);
  });
}
