// v2.39.4: Screen direction on the GameCube / Wii settings panel (Dolphin.ini [Android] EmulationOrientation).
import 'package:fix_it/ext_emu.dart';
import 'package:fix_it/library.dart';
import 'package:fix_it/presets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const tree = 'content://org.dolphinemu.dolphinemu.user/tree/root';
const base = '[Analytics]\nID = abc\n[General]\nISOPaths = 1\nWirelessMac = 11:22\n[Android]\nShowInputOverlay = False\nLastPlatformTab = 2\n[Core]\nCPUThread = True\n';

Future<void> big(WidgetTester t, double w, double h) async { t.view.physicalSize = Size(w * 2, h * 2); t.view.devicePixelRatio = 2; addTearDown(t.view.reset); }

void main() {
  late Map<String, String> files;
  late List<String> writes;
  late int closedAsked;
  Future<void> prep() async {
    SharedPreferences.setMockInitialValues({});
    await PresetStore.i.setDolphinTree(tree);
    files = {'Config/Dolphin.ini': base};
    writes = [];
    closedAsked = 0;
    checkDolphinTree = (_) async => 'ok';
    confirmDolphinClosed = (_) async { closedAsked++; return true; };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ExtHost.ch, (m) async {
      final a = (m.arguments as Map?) ?? {};
      if (m.method == 'readRel') return files[a['path']];
      if (m.method == 'writeRel') { files[a['path'] as String] = a['text'] as String; writes.add(a['path'] as String); return null; }
      if (m.method == 'installed') return ['org.dolphinemu.dolphinemu'];
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ExtHost.ch, null));
    ExtLauncher.have = {'org.dolphinemu.dolphinemu'};
    ExtLauncher.demo = true;
    addTearDown(() => ExtLauncher.demo = false);
  }

  Future<void> openSettings(WidgetTester t) async {
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => consoleSettings(c, consoleById('gcwii'), coreInfo: (_) => const SizedBox()), child: const Text('go'))))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
  }

  group('the values', () {
    test('four choices with Dolphin\'s own numbers', () {
      expect([for (final d in kDolphinDirections) d.$1], [0, 1, 8, -1]);
      expect(kDolphinDirections.map((d) => d.$2).toList(), ['Landscape', 'Portrait (turned 90°)', 'Reverse landscape', 'Auto']);
      expect(kDolphinDirections.last.$3, contains('how you hold'));
    });
    test('reading: the file\'s value, Landscape when missing / blank / odd', () {
      expect(dolphinDirectionOf(base), 0);
      for (final v in [0, 1, 8, -1]) { expect(dolphinDirectionOf(iniSet(base, 'Android', 'EmulationOrientation', '$v')), v); }
      expect(dolphinDirectionOf(iniSet(base, 'Android', 'EmulationOrientation', '')), 0);
      expect(dolphinDirectionOf(iniSet(base, 'Android', 'EmulationOrientation', '5')), 0);
    });
  });

  group('Set up Dolphin keeps his choice', () {
    test('a chosen direction survives; only a missing key gets 0; the other defaults are unchanged', () {
      for (final v in [1, 8, -1, 0]) {
        final o = mergeDolphinDefaults(iniSet(base, 'Android', 'EmulationOrientation', '$v'));
        expect(iniGet(o, 'Android', 'EmulationOrientation'), '$v');
        expect(iniGet(o, 'Analytics', 'Enabled'), 'False');
        expect(iniGet(o, 'DSP', 'DSPThread'), 'True');
        expect(iniGet(o, 'General', 'RecursiveISOPaths'), 'True');
        expect(iniGet(o, 'Android', 'ShowInputOverlay'), 'False');
      }
      expect(iniGet(mergeDolphinDefaults(base), 'Android', 'EmulationOrientation'), '0', reason: 'missing key: the default');
      expect(iniGet(mergeDolphinDefaults(''), 'Android', 'EmulationOrientation'), '0');
      expect(iniGet(mergeDolphinDefaults(iniSet(base, 'Android', 'EmulationOrientation', '')), 'Android', 'EmulationOrientation'), '0');
      // the list itself is unchanged
      expect(kDolphinDefaults.length, 6);
      expect(kDolphinDefaults.contains(('Android', 'EmulationOrientation', '0')), true);
    });

    testWidgets('the Set up Dolphin button path leaves his choice in the file', (t) async {
      await prep();
      files['Config/Dolphin.ini'] = iniSet(base, 'Android', 'EmulationOrientation', '1');
      late BuildContext ctx;
      await t.pumpWidget(MaterialApp(home: Builder(builder: (c) { ctx = c; return const Scaffold(); })));
      await t.runAsync(() async { final f = setupDolphin(ctx, 'org.dolphinemu.dolphinemu'); await Future<void>.delayed(const Duration(milliseconds: 300)); await t.pump(); await f.timeout(const Duration(seconds: 1), onTimeout: () {}); });
      await t.pump(const Duration(milliseconds: 500));
      expect(iniGet(files['Config/Dolphin.ini']!, 'Android', 'EmulationOrientation'), '1');
      expect(iniGet(files['Config/Dolphin.ini']!, 'DSP', 'DSPThread'), 'True');
      expect(files['Config/Dolphin.ini.blackbook-backup'], contains('EmulationOrientation = 1'));
      expect(closedAsked, 1);
    });
  });

  group('the row and the picker', () {
    for (final size in const [Size(360, 800), Size(690, 840)]) {
      testWidgets('${size.width.toInt()}x${size.height.toInt()}: row on the Dolphin panel, four choices, the note, pick writes one key after backup', (t) async {
        await prep();
        await big(t, size.width, size.height);
        files['Config/Dolphin.ini'] = iniSet(base, 'Android', 'EmulationOrientation', '8');
        await openSettings(t);
        final row = find.byKey(const Key('dolphin_direction'));
        await t.ensureVisible(row); await t.pump();
        expect(find.text('Screen direction'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.tap(row);
        await t.pump(); await t.pump(const Duration(seconds: 1));
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await t.pump(); await t.pump(const Duration(seconds: 1));
        expect(find.byKey(const Key('dolphin_directions')), findsOneWidget);
        for (final k in [0, 1, 8, -1]) { expect(find.byKey(Key('dir_$k')), findsOneWidget); }
        expect(find.text('Landscape'), findsOneWidget);
        expect(find.text('Portrait (turned 90°)'), findsOneWidget);
        expect(find.text('Reverse landscape'), findsOneWidget);
        expect(find.text('Auto'), findsOneWidget);
        expect(find.text('Follows how you hold the phone'), findsOneWidget);
        expect(t.widget<Icon>(find.descendant(of: find.byKey(const Key('dir_8')), matching: find.byType(Icon)).first).icon, Icons.radio_button_checked, reason: 'the current value is marked');
        expect(t.widget<Icon>(find.descendant(of: find.byKey(const Key('dir_0')), matching: find.byType(Icon)).first).icon, Icons.radio_button_off);
        expect(find.byKey(const Key('dir_note')), findsOneWidget);
        expect(t.widget<Text>(find.byKey(const Key('dir_note'))).data, allOf(contains('GameCube and Wii'), contains('fully close Dolphin')));
        expect(t.takeException(), isNull, reason: 'no overflow');
        expect(writes, isEmpty, reason: 'nothing is written by looking');
        await t.tap(find.byKey(const Key('dir_1')));
        await t.pump(); await t.pump(const Duration(seconds: 1));
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await t.pump(const Duration(milliseconds: 500));
        expect(closedAsked, 1, reason: 'asks to close Dolphin first');
        expect(writes, ['Config/Dolphin.ini.blackbook-backup', 'Config/Dolphin.ini'], reason: 'backup first, then the file');
        expect(iniGet(files['Config/Dolphin.ini.blackbook-backup']!, 'Android', 'EmulationOrientation'), '8');
        final now = files['Config/Dolphin.ini']!;
        expect(iniGet(now, 'Android', 'EmulationOrientation'), '1');
        // only that key changed
        expect(now, iniSet(iniSet(base, 'Android', 'EmulationOrientation', '8'), 'Android', 'EmulationOrientation', '1'));
        expect(find.textContaining('Fully close Dolphin and open it again'), findsOneWidget);
      });
    }

    testWidgets('each choice writes its own number; Not now writes nothing; Dolphin\'s other keys stay', (t) async {
      await prep();
      await big(t, 412, 874);
      for (final v in [0, 1, 8, -1]) {
        files['Config/Dolphin.ini'] = base; writes.clear();
        await openSettings(t);
        await t.ensureVisible(find.byKey(const Key('dolphin_direction'))); await t.pump();
        await t.tap(find.byKey(const Key('dolphin_direction')));
        await t.pump(); await t.pump(const Duration(seconds: 1));
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await t.pump(); await t.pump(const Duration(seconds: 1));
        expect(t.widget<Icon>(find.descendant(of: find.byKey(const Key('dir_0')), matching: find.byType(Icon)).first).icon, Icons.radio_button_checked, reason: 'a missing key reads as Landscape');
        await t.tap(find.byKey(Key('dir_$v')));
        await t.pump(); await t.pump(const Duration(seconds: 1));
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await t.pump(const Duration(milliseconds: 300));
        expect(iniGet(files['Config/Dolphin.ini']!, 'Android', 'EmulationOrientation'), '$v');
        expect(iniGet(files['Config/Dolphin.ini']!, 'Analytics', 'ID'), 'abc');
        expect(iniGet(files['Config/Dolphin.ini']!, 'Core', 'CPUThread'), 'True');
        expect(iniGet(files['Config/Dolphin.ini']!, 'Android', 'LastPlatformTab'), '2');
        await t.pumpAndSettle(const Duration(seconds: 6));
        await t.pumpWidget(const SizedBox());
      }
      // declining the "close Dolphin" step writes nothing
      confirmDolphinClosed = (_) async => false;
      files['Config/Dolphin.ini'] = base; writes.clear();
      await openSettings(t);
      await t.ensureVisible(find.byKey(const Key('dolphin_direction'))); await t.pump();
      await t.tap(find.byKey(const Key('dolphin_direction')));
      await t.pump(); await t.pump(const Duration(seconds: 1));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(); await t.pump(const Duration(seconds: 1));
      await t.tap(find.byKey(const Key('dir_-1')));
      await t.pump(); await t.pump(const Duration(seconds: 1));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 300));
      expect(writes, isEmpty);
      expect(files['Config/Dolphin.ini'], base);
    });

    testWidgets('only the Dolphin panel has the row (PS2 does not)', (t) async {
      await prep();
      await big(t, 412, 874);
      ExtLauncher.have = {'xyz.aethersx2.android'};
      await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => consoleSettings(c, consoleById('ps2'), coreInfo: (_) => const SizedBox()), child: const Text('go'))))));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('dolphin_direction')), findsNothing);
    });
  });
}
