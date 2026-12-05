import 'package:fix_it/ext_emu.dart';
import 'package:fix_it/presets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('GCPadNew.ini [GCPad1] gets the profile; other ports and files untouched', () {
    const prof = '[Profile]\nDevice = Android/1/Pad\nButtons/A = `Button A`\n';
    const old = '[GCPad1]\nDevice = Android/0/Touchscreen\nButtons/A = `Old`\nButtons/B = `Old B`\n[GCPad2]\nDevice = Android/2/X\n';
    final out = gcpadWithProfile(old, prof);
    expect(iniGet(out, 'GCPad1', 'Device'), 'Android/1/Pad');
    expect(iniGet(out, 'GCPad1', 'Buttons/A'), '`Button A`');
    expect(iniGet(out, 'GCPad1', 'Buttons/B'), isNull);
    expect(iniGet(out, 'GCPad2', 'Device'), 'Android/2/X');
    expect(iniGet(gcpadWithProfile('', prof), 'GCPad1', 'Buttons/A'), '`Button A`');
    expect(profileBody('; c\n[Profile]\nA = 1\n[Other]\nB = 2'), ['A = 1']);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  test('the bundled default profile is the real GCPad profile (v2.31.7)', () async {
    final s = await rootBundle.loadString(kDefaultGcpadAsset);
    expect(isPlaceholderProfile(s), false);
    expect(s.startsWith('[Profile]'), true);
    expect(guessPreset(s, 'x.ini'), ('dolphin', 'gcpad'));
    for (final k in ['Buttons/A', 'Main Stick/Up', 'C-Stick/Up', 'Triggers/L', 'D-Pad/Up', 'Device']) { expect(iniGet(s, 'Profile', k), isNotNull, reason: k); }
    expect(isPlaceholderProfile('; note\n[Profile]\nButtons/A = `Button A`\n'), false);
    expect(isPlaceholderProfile('; only = comments\n# x = y\n\n[Profile]\n'), true);
  });

  testWidgets('every preset card has the same five actions in the same order', (t) async {
    t.view.physicalSize = const Size(412 * 3, 2400 * 3); t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    await PresetStore.i.load();
    PresetStore.i.presets..clear()..addAll(const [PadPreset(id: 'a', name: 'PS5 Dual Sense 2', emu: 'dolphin', kind: 'gcpad', text: '[Profile]'), PadPreset(id: 'b', name: 'Wii', emu: 'dolphin', kind: 'wiimote', text: '[Profile]')]);
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => presetsPanel(c, extApp('dolphin'), demo: true), child: const Text('go'))))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    for (final n in ['PS5 Dual Sense 2', 'Wii_wii']) {
      final row = find.byKey(Key('preset_actions_$n'));
      final labels = t.widgetList<Text>(find.descendant(of: row, matching: find.byType(Text))).map((x) => x.data).toList();
      expect(labels, ['To Dolphin', 'Save', 'Share', 'Send', 'Remove']);
      final xs = [for (final k in ['put', 'save', 'share', 'send', 'del']) t.getRect(find.byKey(Key('preset_${k}_$n')))];
      for (var i = 1; i < xs.length; i++) { expect(xs[i].width, closeTo(xs[0].width, .5)); expect(xs[i].left > xs[i - 1].left, true); }
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('NetherSX2 cards use Steps in the first slot', (t) async {
    PresetStore.i.presets..clear()..add(const PadPreset(id: 'c', name: 'Pad', emu: 'nethersx2', kind: 'aether', text: '[Pad1]'));
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => presetsPanel(c, extApp('nethersx2'), demo: true), child: const Text('go'))))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('Steps'), findsOneWidget);
  });

  testWidgets('Dolphin settings file card has Copy / Save / Share / To Dolphin in uniform slots', (t) async {
    t.view.physicalSize = const Size(412 * 3, 2400 * 3); t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    PresetStore.i.presets.clear();
    PresetStore.i.dolphinIni = '[Android]\nShowInputOverlay = False\n';
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => dolphinIniPanel(c, 'org.dolphinemu.dolphinemu', demo: true), child: const Text('go'))))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    final row = find.byKey(const Key('dolphin_ini_actions'));
    expect(t.widgetList<Text>(find.descendant(of: row, matching: find.byType(Text))).map((x) => x.data).toList(), ['Copy', 'Save', 'Share', 'To Dolphin']);
    expect(find.descendant(of: find.byKey(const Key('dolphin_ini_card')), matching: find.textContaining('on-screen controls off')), findsOneWidget);
    await t.tap(find.byKey(const Key('ini_put')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('ini_put_ok')), findsOneWidget); // asks first, with the close-Dolphin warning
  });
}
