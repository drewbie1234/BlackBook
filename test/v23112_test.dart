import 'package:fix_it/ext_emu.dart';
import 'package:fix_it/library.dart';
import 'package:fix_it/setup_flow.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> big(WidgetTester t) async { t.view.physicalSize = const Size(412 * 3, 2600 * 3); t.view.devicePixelRatio = 3; addTearDown(t.view.reset); }
Future<void> go(WidgetTester t, Future<void> Function(BuildContext) f) async {
  await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => f(c), child: const Text('go'))))));
  await t.tap(find.text('go'));
  await t.pumpAndSettle();
}
String primary(WidgetTester t) => (t.widget<Text>(find.descendant(of: find.byKey(const Key('dolphin_next')), matching: find.byType(Text)))).data!;

void main() {
  test('Dolphin flow: five steps in the asked order, done count', () {
    expect(const DolphinState(installed: false, tree: 'none').next, 'install');
    const s = DolphinState(installed: true, tree: 'ok', ini: '[General]\nISOPaths = 0\n', setup: null);
    expect(s.next, 'folders');
    expect(s.doneCount, 3); // installed, opened, connected
  });

  testWidgets('Set up Dolphin panel: heading, 5 numbered steps, Get Dolphin first', (t) async {
    await big(t);
    await go(t, (c) => setupFlowPanel(c, extApp('dolphin'), demoDolphin: const DolphinState(installed: false, tree: 'none')));
    expect(find.text('Set up Dolphin'), findsOneWidget);
    final keys = ['install', 'open', 'folders', 'connect', 'setup'];
    final tops = [for (final k in keys) t.getRect(find.byKey(Key('dstep_$k'))).top];
    for (var i = 1; i < tops.length; i++) { expect(tops[i] > tops[i - 1], true); }
    expect(primary(t), 'Get Dolphin');
    expect(find.text('Install Dolphin'), findsOneWidget);
    expect(find.text('Apply settings and controls'), findsOneWidget);
  });

  testWidgets('PS2 flow: install ticked by Black Book, manual steps explained', (t) async {
    await big(t);
    await go(t, (c) => setupFlowPanel(c, extApp('nethersx2'), demoPs2: const Ps2State(installed: true)));
    expect(find.text('Set up NetherSX2'), findsOneWidget);
    expect(find.byKey(const Key('dtick_install')), findsOneWidget);
    expect(primary(t), 'Open NetherSX2');
    expect(find.textContaining('can\'t look inside NetherSX2'), findsOneWidget);
    expect(const Ps2State(installed: true, opened: true, controls: true).next, 'done');
  });

  testWidgets('settings: all set row, normal settings, then Extra tools', (t) async {
    await big(t);
    SharedPreferences.setMockInitialValues({});
    ExtLauncher.have = {'org.dolphinemu.dolphinemu'};
    ExtLauncher.demo = true;
    addTearDown(() => ExtLauncher.demo = false);
    await SetupMarks.i.load();
    SetupMarks.i.done.add('dolphin');
    await go(t, (c) => consoleSettings(c, consoleById('gcwii'), coreInfo: (_) => const SizedBox()));
    expect(find.text('Dolphin: all set ✓'), findsOneWidget);
    final row = t.getRect(find.byKey(const Key('setup_row_done'))).top, method = t.getRect(find.byKey(const Key('dolphin_method'))).top, extra = t.getRect(find.byKey(const Key('extra_tools'))).top;
    expect(row < method && method < extra, true);
    for (final k in ['ext_presets', 'ext_dolphin_ini', 'ext_controls', 'dolphin_log']) { expect(t.getRect(find.byKey(Key(k))).top > extra, true, reason: k); }
    await t.tap(find.byKey(const Key('setup_row_done')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('setup_flow')), findsOneWidget);
  });

  testWidgets('not finished: the row asks to carry on', (t) async {
    await big(t);
    SetupMarks.i.done.remove('dolphin');
    ExtLauncher.demo = true;
    addTearDown(() => ExtLauncher.demo = false);
    await go(t, (c) => consoleSettings(c, consoleById('gcwii'), coreInfo: (_) => const SizedBox()));
    expect(find.byKey(const Key('setup_row_todo')), findsOneWidget);
    expect(find.text('Set up Dolphin'), findsOneWidget);
  });

  testWidgets('auto-open happens once per reason, and never when already done', (t) async {
    SharedPreferences.setMockInitialValues({});
    isAppInstalled = (_) async => false;
    SetupMarks.i.done.clear();
    var opened = <bool>[];
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () async { opened.add(await maybeAutoSetup(c, extApp('dolphin'), 'play')); }, child: const Text('go'))))));
    await t.tap(find.text('go'));
    await t.pump(); await t.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('setup_flow')), findsOneWidget);
    Navigator.of(t.element(find.byKey(const Key('setup_flow')))).pop();
    await t.pumpAndSettle();
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(opened, [true, false]);
    SetupMarks.i.done.add('nethersx2');
    expect(await maybeAutoSetup(t.element(find.text('go')), extApp('nethersx2'), 'settings'), false);
  });
}
