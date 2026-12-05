import 'package:fix_it/blackbook.dart';
import 'package:fix_it/ext_emu.dart';
import 'package:fix_it/presets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('iniSet turns the Dolphin overlay off and keeps everything else', () {
    const ini = '[General]\nISOPaths = 1\n\n[Android]\nShowInputOverlay = True\nIRMode = 1\n\n[Core]\nCPUThread = True\n';
    final out = dolphinOverlayOff(ini);
    expect(iniGet(out, 'Android', 'ShowInputOverlay'), 'False');
    expect(iniGet(out, 'Android', 'IRMode'), '1');
    expect(iniGet(out, 'Core', 'CPUThread'), 'True');
    expect(iniGet(out, 'General', 'ISOPaths'), '1');
    expect('ShowInputOverlay'.allMatches(out).length, 1);
    // no [Android] section yet, and an empty file
    expect(iniGet(dolphinOverlayOff('[Core]\nA = 1\n'), 'Android', 'ShowInputOverlay'), 'False');
    expect(iniGet(dolphinOverlayOff(''), 'Android', 'ShowInputOverlay'), 'False');
    // section exists without the key: added inside it, not at the end
    final o2 = dolphinOverlayOff('[Android]\nIRMode = 1\n\n[Core]\nA = 1\n');
    expect(o2.indexOf('ShowInputOverlay') < o2.indexOf('[Core]'), true);
    // CRLF kept
    expect(dolphinOverlayOff('[Android]\r\nShowInputOverlay = True\r\n').contains('\r\nShowInputOverlay = False'), true);
  });

  test('presets: kind guess, file checks and where Dolphin reads them', () {
    expect(guessPreset('[Profile]\nButtons/A = `Button A`\nMain Stick/Up = `Axis 1-`', 'Pad.ini'), ('dolphin', 'gcpad'));
    expect(guessPreset('[Profile]\nIR/Up = `Axis 3-`\nExtension = Nunchuk', 'x.ini'), ('dolphin', 'wiimote'));
    expect(guessPreset('[Pad1]\nType = DualShock2\n[Hotkeys]\n', 'ps2.ini').$1, 'nethersx2');
    expect(presetProblem('a.txt', 10, 'x'), isNotNull);
    expect(presetProblem('a.ini', kPresetMax + 1, 'x'), isNotNull);
    expect(presetProblem('a.ini', 10, 'a\u0000b'), isNotNull);
    expect(presetProblem('a.ini', 10, '[Profile]'), isNull);
    const g = PadPreset(id: '1', name: 'My/Pad', emu: 'dolphin', kind: 'gcpad', text: '');
    expect(g.dolphinPath, 'Config/Profiles/GCPad/My_Pad.ini');
    expect(const PadPreset(id: '1', name: 'W', emu: 'dolphin', kind: 'wiimote', text: '').dolphinPath, 'Config/Profiles/Wiimote/W.ini');
    expect(const PadPreset(id: '1', name: 'W', emu: 'nethersx2', kind: 'aether', text: '').dolphinPath, isNull);
    expect(dolphinUserRoot('org.dolphinemu.dolphinemu'), 'content://org.dolphinemu.dolphinemu.user/document/root');
    expect(safePresetName('Pad.INI'), 'Pad');
  });

  test('PresetStore keeps presets on the phone and replaces a same-name one', () async {
    SharedPreferences.setMockInitialValues({});
    final s = PresetStore();
    await s.load();
    await s.add('Pad.ini', '[Profile]\nButtons/A = 1');
    await s.add('Pad.ini', '[Profile]\nButtons/A = 2');
    expect(s.presets.length, 1);
    expect(s.presets.single.text.endsWith('2'), true);
    final p = await SharedPreferences.getInstance();
    expect(p.getString('bb_presets_v2315')!.contains('Pad'), true);
  });

  testWidgets('header: the full tagline shows in a narrow bar and the mark keeps its size', (t) async {
    for (final w in [150.0, 120.0, 400.0]) {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Align(alignment: Alignment.topLeft, child: SizedBox(width: w, child: const BrandLockup())))));
      expect(t.takeException(), isNull);
      expect(find.text('MAINTENANCE ENGINEERS'), findsOneWidget);
      final txt = t.widget<Text>(find.text('MAINTENANCE ENGINEERS'));
      expect(txt.overflow, isNull); // never cut off or faded
      expect(t.getSize(find.byKey(const Key('brand_mark'))), const Size(34, 34));
      // the whole tagline is inside the lockup's box
      final box = t.getRect(find.byType(BrandLockup));
      final tag = t.getRect(find.text('MAINTENANCE ENGINEERS'));
      expect(tag.right <= box.right + 0.5, true, reason: 'width $w');
    }
  });

  testWidgets('Controller presets panel lists presets with Put / Send / Remove', (t) async {
    t.view.physicalSize = const Size(412 * 3, 2400 * 3); t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    await PresetStore.i.load();
    PresetStore.i.presets..clear()..add(const PadPreset(id: 'a', name: '8BitDo', emu: 'dolphin', kind: 'gcpad', text: '[Profile]'));
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => presetsPanel(c, extApp('dolphin'), demo: true), child: const Text('go'))))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('presets_panel')), findsOneWidget);
    expect(find.byKey(const Key('preset_put_8BitDo')), findsOneWidget);
    expect(find.text('Send'), findsOneWidget);
    expect(find.byKey(const Key('preset_from_dolphin')), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('preset_del_8BitDo')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('preset_del_8BitDo')));
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(find.text('No presets yet.'), findsOneWidget);
  });
}
