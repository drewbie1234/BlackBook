import 'package:fix_it/ext_emu.dart';
import 'package:fix_it/presets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Dolphin profile folders (from Dolphin source): GCPad and Wiimote', () {
    expect(kindForProfileDir('GCPad'), 'gcpad');
    expect(kindForProfileDir('Wiimote'), 'wiimote');
    expect(kindForProfileDir('wiimotenew'), 'wiimote');
    expect(kindForProfileDir('GCKey'), isNull);
    expect(const PadPreset(id: '1', name: 'Nunchuk', emu: 'dolphin', kind: 'wiimote', text: '').dolphinPath, 'Config/Profiles/Wiimote/Nunchuk.ini');
    expect(kPresetKinds['wiimote'], 'Wii Remote');
    expect(kPresetKinds['gcpad'], 'GameCube controller');
  });

  test('WiimoteNew.ini [Wiimote1] gets the whole profile (extensions too) and Source = 1', () {
    const prof = '[Profile]\nDevice = Android/1/Pad\nButtons/A = `Button A`\nExtension = Nunchuk\nNunchuk/Buttons/C = `Button L1`\nClassic/Buttons/a = `Button A`\nSource = 2\n';
    const old = '[Wiimote1]\nSource = 2\nDevice = Android/0/Touchscreen\n[Wiimote2]\nSource = 0\n[BalanceBoard]\nSource = 0\n';
    final o = wiimoteWithProfile(old, prof);
    expect(iniGet(o, 'Wiimote1', 'Source'), '1');
    expect(iniGet(o, 'Wiimote1', 'Extension'), 'Nunchuk');
    expect(iniGet(o, 'Wiimote1', 'Nunchuk/Buttons/C'), '`Button L1`');
    expect(iniGet(o, 'Wiimote1', 'Classic/Buttons/a'), '`Button A`');
    expect(iniGet(o, 'Wiimote1', 'Device'), 'Android/1/Pad');
    expect('Source'.allMatches(o.split('[Wiimote2]').first).length, 1);
    expect(iniGet(o, 'Wiimote2', 'Source'), '0');
    expect(iniGet(o, 'BalanceBoard', 'Source'), '0');
  });

  test('the bundled Wii default is the real Wii Remote profile (v2.31.10)', () async {
    final s = await rootBundle.loadString(kDefaultWiiAsset);
    expect(isPlaceholderProfile(s), false);
    expect(s.startsWith('[Profile]'), true);
    expect(guessPreset(s, 'x.ini'), ('dolphin', 'wiimote'));
    for (final k in ['Device', 'Buttons/A', 'Buttons/Home', 'D-Pad/Up', 'Extension']) { expect(iniGet(s, 'Profile', k), isNotNull, reason: k); }
    final w = wiimoteWithProfile('[Wiimote1]\nSource = 2\n', s);
    expect(iniGet(w, 'Wiimote1', 'Source'), '1');
    expect(iniGet(w, 'Wiimote1', 'Buttons/Home'), 'Mode');
    expect(RegExp(r'([0-9a-f]{2}:){5}[0-9a-f]{2}', caseSensitive: false).hasMatch(s), false); // no MAC address
  });

  testWidgets('cards grouped under GameCube and Wii, same-name profiles both shown', (t) async {
    t.view.physicalSize = const Size(412 * 3, 2400 * 3); t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    await PresetStore.i.load();
    PresetStore.i.dolphinIni = null;
    PresetStore.i.presets..clear()..addAll(const [PadPreset(id: 'a', name: 'PS5 Dual Sense 2', emu: 'dolphin', kind: 'gcpad', text: '[Profile]'), PadPreset(id: 'b', name: 'PS5 Dual Sense 2', emu: 'dolphin', kind: 'wiimote', text: '[Profile]')]);
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => presetsPanel(c, extApp('dolphin'), demo: true), child: const Text('go'))))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    final gc = t.getRect(find.byKey(const Key('preset_head_GameCube'))), wii = t.getRect(find.byKey(const Key('preset_head_Wii')));
    final c1 = t.getRect(find.byKey(const Key('preset_PS5 Dual Sense 2'))), c2 = t.getRect(find.byKey(const Key('preset_PS5 Dual Sense 2_wii')));
    expect(gc.top < c1.top && c1.top < wii.top && wii.top < c2.top, true);
    expect(find.textContaining('Wii Remote ·'), findsOneWidget);
    expect(find.textContaining('GameCube controller ·'), findsOneWidget);
    expect(find.byKey(const Key('preset_save_PS5 Dual Sense 2_wii')), findsOneWidget);
    expect(find.byKey(const Key('preset_share_PS5 Dual Sense 2_wii')), findsOneWidget);
  });
}
