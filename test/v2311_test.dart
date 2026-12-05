import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/controllers.dart';
import 'package:fix_it/emu_store.dart';
import 'package:fix_it/players.dart';
import 'package:fix_it/emu_screen.dart';
import 'package:fix_it/library.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Players.i = Players()..persist = false..loaded = true;
    Controllers.i = Controllers()..persist = false..loaded = true;
  });

  test('hat D-pad: 0.5 threshold, diagonals', () {
    expect(hatDirs(0, 0), isEmpty);
    expect(hatDirs(.49, -.49), isEmpty);
    expect(hatDirs(0, -1), {RB.up});
    expect(hatDirs(-1, 1), {RB.left, RB.down});
    expect(hatDirs(.5, 0), {RB.right});
  });

  test('DualSense layout: D-pad, Create/Options, L3/R3, touch pad click', () {
    final k = identify(0x054c, 0x0ce6, 'DualSense Wireless Controller').keys;
    expect([k[19], k[20], k[21], k[22]], [RB.up, RB.down, RB.left, RB.right]);
    expect((k[KC.select], k[KC.start], k[KC.thumbL], k[KC.thumbR], k[203]), (RB.select, RB.start, RB.l3, RB.r3, RB.select));
    expect(k.containsKey(110), false, reason: 'PS button (BUTTON_MODE) stays the pause menu');
    expect(identify(0x054c, 0x09cc, 'Wireless Controller').keys[203], RB.select);
  });

  test('mapping wizard captures hat directions (sent as D-pad key codes)', () {
    final w = MapWizard()..feed(19)..feed(20)..feed(21)..feed(22);
    expect(w.keys, {19: RB.up, 20: RB.down, 21: RB.left, 22: RB.right});
  });

  test('wizard Back redoes the previous button', () {
    final w = MapWizard()..feed(19)..feed(20);
    expect(w.back(), true);
    expect(w.asking, RB.down); expect(w.keys, {19: RB.up});
    w.feed(33);
    expect(w.keys, {19: RB.up, 33: RB.down});
    w..back()..back();
    expect(w.at, 0); expect(w.keys, isEmpty); expect(w.back(), false);
  });

  testWidgets('wizard: Back, Skip, Cancel (nothing saved), system back steps back', (t) async {
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(EmuHost.channel, (_) async => null);
    t.view.physicalSize = const Size(1200, 3000); t.view.devicePixelRatio = 1; addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => mapWizardPanel(c, 'p', 'Pad'), child: const Text('go'))))));
    Future<void> send(int code) async { await t.runAsync(() async { EmuHost.padEvents.add(('padRawKey', {'id': 'p', 'code': code, 'down': true})); await Future<void>.delayed(const Duration(milliseconds: 5)); }); await t.pump(); }
    String ask() => (t.widget<Text>(find.byKey(const Key('wizard_ask')))).data!;
    await t.tap(find.text('go')); await t.pumpAndSettle();
    expect(t.widget<TextButton>(find.byKey(const Key('wizard_back'))).onPressed, isNull);
    await send(19); expect(ask(), contains('Down'));
    await t.tap(find.byKey(const Key('wizard_skip'))); await t.pump(); expect(ask(), contains('Left'));
    await t.tap(find.byKey(const Key('wizard_back'))); await t.pump(); expect(ask(), contains('Down'));
    await t.binding.handlePopRoute(); await t.pumpAndSettle();
    expect(ask(), contains('Up'), reason: 'system back steps back, panel stays');
    await t.binding.handlePopRoute(); await t.pumpAndSettle();
    expect(find.byKey(const Key('wizard')), findsNothing, reason: 'back on the first step leaves');
    await t.tap(find.text('go')); await t.pumpAndSettle();
    await send(19);
    await t.tap(find.byKey(const Key('wizard_cancel'))); await t.pumpAndSettle();
    expect(find.byKey(const Key('wizard')), findsNothing);
    expect(Controllers.i.profiles, isEmpty, reason: 'Cancel saves nothing');
    expect(find.descendant(of: find.byType(ExcludeFocus), matching: find.byKey(const Key('wizard_cancel'))).evaluate().isEmpty, true, reason: 'panel closed');
  });

  testWidgets('Test input lights the D-pad from hat axes and from D-pad keys', (t) async {
    Controllers.i.seen['ds'] = (vendor: 0x054c, product: 0x0ce6, name: 'DualSense Wireless Controller', bus: 'bluetooth');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(EmuHost.channel, (_) async => null);
    t.view.physicalSize = const Size(1200, 3000); t.view.devicePixelRatio = 1; addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => testInputPanel(c, 'ds', 'DualSense'), child: const Text('go'))))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    Future<void> send((String, Map) e) async { await t.runAsync(() async { EmuHost.padEvents.add(e); await Future<void>.delayed(const Duration(milliseconds: 5)); }); await t.pump(); }
    Color lit(int id) => ((t.widget<Container>(find.byKey(Key('ti_dpad_$id'))).decoration as BoxDecoration).color)!;
    final off = lit(RB.up);
    await send(('padRawAxes', {'id': 'ds', 'axes': {'HAT_X': 1.0, 'HAT_Y': -1.0}}));
    expect(lit(RB.up) != off && lit(RB.right) != off, true);
    expect(lit(RB.down), off);
    await send(('padRawAxes', {'id': 'ds', 'axes': {'HAT_X': 0.0, 'HAT_Y': 0.0}}));
    await send(('padRawKey', {'id': 'ds', 'code': 20, 'down': true}));
    expect((lit(RB.down) != off, lit(RB.up)), (true, off));
    expect(find.textContaining('D-pad hat'), findsOneWidget);
  });

  test('native: generic motion is forwarded and the hat becomes D-pad keys', () {
    final main = File('android/app/src/main/kotlin/uk/demo/fix_it/MainActivity.kt').readAsStringSync();
    expect(main, contains('for (k in EmuHost.hatKeys(event)) dispatchKeyEvent(k)'));
    expect(main, contains('super.dispatchGenericMotionEvent(event)'));
    final host = File('android/app/src/main/kotlin/uk/demo/fix_it/EmuHost.kt').readAsStringSync();
    expect(host, contains('SOURCE_JOYSTICK'));
    expect(host, contains('!hat.key(e.deviceId, e.keyCode, down)'), reason: 'no double-firing for pads that send both');
    expect(File('android/app/src/main/kotlin/uk/demo/fix_it/HatDpad.kt').readAsStringSync(), contains('THRESHOLD = .5f'));
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('console cards all have the same shape at ${scale}x text', (t) async {
      t.view.physicalSize = const Size(412, 3000); t.view.devicePixelRatio = 1; addTearDown(t.view.reset);
      final ids = ['gb', 'snes', 'psx', 'gcwii', 'ps2', 'n64'];
      await t.pumpWidget(MaterialApp(home: MediaQuery(data: MediaQueryData(size: const Size(412, 3000), textScaler: TextScaler.linear(scale)), child: Scaffold(body: ListView(children: [
        for (final id in ids) Padding(padding: const EdgeInsets.all(8), child: PlatformTile(consoleById(id), 0, onAdd: () {}, onSettings: () {})),
      ])))));
      final hs = {for (final id in ids) t.getSize(find.byKey(Key('platform_$id'))).height};
      expect(hs.length, 1, reason: 'same height for every empty card: $hs');
      expect(t.takeException(), isNull, reason: 'no overflow');
      for (final id in ids) {
        final s = t.widget<Text>(find.byKey(Key('summary_$id')));
        expect((s.maxLines, s.softWrap, s.overflow), (1, false, TextOverflow.ellipsis));
        expect(find.byKey(Key('actions_$id')), findsOneWidget);
        expect(find.byKey(Key('console_settings_$id')), findsOneWidget);
      }
      expect(find.byKey(const Key('getapp_ps2')), findsOneWidget);
      expect(find.textContaining('Licence'), findsNothing);
      expect(PlatformTile.summary(consoleById('snes'), 1), startsWith('Built in · 1 game'));
      expect(PlatformTile.summary(consoleById('n64'), 0), 'Coming later');
    });
  }

  test('PS2 / GameCube settings offer Set up controls with the tip', () {
    final lib = File('lib/library.dart').readAsStringSync();
    // v2.31.12: now under Extra tools as "Controls in Dolphin / NetherSX2"
    expect(lib, contains("Controls in \${a.id == 'dolphin' ? 'Dolphin' : 'NetherSX2'}"));
    expect(lib, contains("Opens the app\\'s own controller settings"));
    final k = File('android/app/src/main/kotlin/uk/demo/fix_it/ExtEmu.kt').readAsStringSync();
    expect(k, contains('"openControls"'));
    expect(k, contains('it.exported && it.permission == null'), reason: 'only exported settings screens, else the main screen');
  });
}
