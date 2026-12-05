import 'package:fix_it/ext_emu.dart';
import 'package:fix_it/presets.dart';
import 'package:fix_it/setup_flow.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const okIni = '[General]\nISOPaths = 2\nISOPath0 = content://com.android.externalstorage.documents/tree/primary%3ABlackBook%2FGames%2FGameCube\nISOPath1 = content://com.android.externalstorage.documents/tree/primary%3ABlackBook%2FGames%2FWii\n[Android]\nShowInputOverlay = False\n';
const reinstall = 'Permission Denial: opening provider org.dolphinemu.dolphinemu.features.DocumentProvider from ProcessRecord{1 uk.demo.fix_it} requires that you obtain access using ACTION_OPEN_DOCUMENT or related APIs';

Future<void> open(WidgetTester t, DolphinState s) async {
  t.view.physicalSize = const Size(412 * 3, 2400 * 3); t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => setupFlowPanel(c, extApp('dolphin'), demoDolphin: s), child: const Text('go'))))));
  await t.tap(find.text('go'));
  await t.pumpAndSettle();
}

String primary(WidgetTester t) => (t.widget<Text>(find.descendant(of: find.byKey(const Key('dolphin_next')), matching: find.byType(Text)))).data!;

void main() {
  test('the reinstall error is an access error and is shown in plain words', () {
    final e = PlatformException(code: 'extemu', message: reinstall);
    expect(isAccessError(e), true);
    expect(plainError(e).contains('Permission'), false);
    expect(plainError(e).contains('ProcessRecord'), false);
    expect(isAccessError(PlatformException(code: 'extemu', message: 'java.lang.SecurityException: nope')), true);
    expect(isAccessError(PlatformException(code: 'extemu', message: 'ENOSPC')), false);
    expect(plainError(PlatformException(code: 'extemu', message: 'write failed: ENOSPC (No space left on device)'), what: 'save it'), contains('storage is full'));
    expect(plainError(Exception('something odd at java.io.Foo')), isNot(contains('java')));
    expect(kReconnectMsg, contains('reinstalled'));
  });

  test('next step follows the checklist order', () {
    expect(const DolphinState(installed: false, tree: 'none').next, 'install');
    expect(const DolphinState(installed: true, tree: 'none').next, 'open');
    expect(const DolphinState(installed: true, tree: 'none', openTapped: true).next, 'folders');
    expect(const DolphinState(installed: true, tree: 'none', openTapped: true, foldersTapped: true).next, 'connect');
    expect(const DolphinState(installed: true, tree: 'gone', openTapped: true, foldersTapped: true).next, 'connect');
    expect(const DolphinState(installed: true, tree: 'ok', ini: '').next, 'open');
    expect(const DolphinState(installed: true, tree: 'ok', ini: '[General]\nISOPaths = 0\n').next, 'folders');
    expect(const DolphinState(installed: true, tree: 'ok', ini: okIni).next, 'setup');
    expect(const DolphinState(installed: true, tree: 'ok', ini: okIni, setup: 'x').next, 'done');
    // a fresh Dolphin (overlay back on) needs Set up again even if it was done before
    expect(DolphinState(installed: true, tree: 'ok', ini: okIni.replaceFirst('False', 'True'), setup: 'x').next, 'setup');
  });

  test('a stale grant is dropped and released', () async {
    SharedPreferences.setMockInitialValues({'bb_dolphin_user_tree': 'content://org.dolphinemu.dolphinemu.user/tree/root'});
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ExtHost.ch, (m) async { calls.add(m.method); return m.method == 'treeCheck' ? 'gone' : m.method == 'installed' ? ['org.dolphinemu.dolphinemu'] : null; });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ExtHost.ch, null));
    isAppInstalled = (_) async => true;
    final s = await readDolphinState('org.dolphinemu.dolphinemu');
    expect(s.tree, 'gone');
    expect(s.next, 'open'); // order: open once, folders, then connect again
    expect(calls, containsAll(['treeCheck', 'forget']));
    expect(calls.contains('readRel'), false);
    expect(PresetStore.i.dolphinTree, isNull);
    expect((await SharedPreferences.getInstance()).getString('bb_dolphin_user_tree'), isNull);
  });

  testWidgets('checklist: ticks, statuses and one primary button for the next step', (t) async {
    PresetStore.i.presets.clear();
    await open(t, const DolphinState(installed: true, tree: 'gone', openTapped: true, foldersTapped: true));
    expect(find.byKey(const Key('dtick_install')), findsOneWidget);
    expect(find.byKey(const Key('dtick_open')), findsOneWidget);
    expect(find.byKey(const Key('dtick_connect')), findsNothing);
    expect(find.textContaining('reinstalled'), findsOneWidget);
    expect(find.text('Checked after step 4'), findsOneWidget);
    expect(primary(t), 'Connect Dolphin\'s folder');
    expect(find.byKey(const Key('dclose_note')), findsNothing); // only at the Set up step

  });

  testWidgets('checklist at the Set up step shows the close-Dolphin note and App info', (t) async {
    await open(t, const DolphinState(installed: true, tree: 'ok', ini: okIni));
    for (final k in ['install', 'open', 'folders', 'connect']) { expect(find.byKey(Key('dtick_$k')), findsOneWidget, reason: k); }
    expect(find.text('GameCube ✓  Wii ✓'), findsOneWidget);
    expect(primary(t), 'Apply settings and controls');
    expect(find.byKey(const Key('dclose_note')), findsOneWidget);
    expect(find.byKey(const Key('dappinfo')), findsOneWidget);
  });

  testWidgets('missing Wii folder is shown with a cross; all done disables the button', (t) async {
    await open(t, const DolphinState(installed: true, tree: 'ok', ini: '[General]\nISOPaths = 1\nISOPath0 = content://x/tree/primary%3ABlackBook%2FGames%2FGameCube\n'));
    expect(find.text('GameCube ✓  Wii ✗'), findsOneWidget);
    expect(primary(t), 'Add game folders in Dolphin');
  });

  testWidgets('all done', (t) async {
    await open(t, const DolphinState(installed: true, tree: 'ok', ini: okIni, setup: 'GameCube controls, Wii Remote controls, no on-screen buttons · 2026-10-13 22:30'));
    expect(find.byKey(const Key('dtick_setup')), findsOneWidget);
    expect(primary(t), 'All set');
    expect(t.widget<FilledButton>(find.byKey(const Key('dolphin_next'))).onPressed, isNull);
    expect(find.byKey(const Key('dolphin_again')), findsOneWidget);
  });
}
