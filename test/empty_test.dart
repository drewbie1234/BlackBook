import 'package:fix_it/storage_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/backups.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/gallery.dart';
import 'package:fix_it/screens.dart';
import 'package:fix_it/vault.dart';
import 'package:fix_it/main.dart';
import 'package:fix_it/me.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/reset.dart';
import 'package:fix_it/shift.dart';
import 'package:fix_it/tree.dart';

Future<void> _pumpScreen(WidgetTester t, Widget w) async {
  await t.binding.setSurfaceSize(const Size(412, 915));
  await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: w));
  for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
  final e = t.takeException();
  if (e is Error) debugPrint("EXC $e\n${e.stackTrace.toString().split("\n").where((l) => l.contains("fix_it")).take(4).join("\n")}");
  expect(e, isNull);
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load()]);
    wipeMemory();
  });

  for (var tab = 0; tab < 7; tab++) {
    testWidgets('tab $tab renders with completely empty stores', (t) async {
      await _pumpScreen(t, Shell(initialTab: tab));
      await t.pumpWidget(const SizedBox());
    });
  }
  final screens = <String, Widget Function()>{
    'search': () => const GlobalSearch(initial: 'M8'),
    'leave': () => const LeaveScreen(),
    'agenda': () => const ShiftTab(agenda: true),
    'gallery': () => const GalleryScreen(),
    'projects': () => const ProjectsScreen(),
    'vault': () => const VaultScreen(),
    'health': () => const StorageScreen(),
    'full transfer': () => const FullTransferScreen(),
    'backups': () => const BackupsScreen(),
    'welcome (empty start)': () => const FirstRunScreen(empty: true),
    'docs': () => const Scaffold(body: DocsTab()),
  };
  for (final e in screens.entries) {
    testWidgets('${e.key} renders with completely empty stores', (t) async { await _pumpScreen(t, e.value()); await t.pumpWidget(const SizedBox()); });
  }
  for (final sub in [1, 2]) {
    testWidgets('Ref sub-tab $sub renders empty', (t) async { refSub.value = sub; await _pumpScreen(t, const Shell(initialTab: kTabRef)); await t.pumpWidget(const SizedBox()); refSub.value = 0; });
  }
  testWidgets('Me renders empty', (t) async { await _pumpScreen(t, const MeScreen()); await t.pumpWidget(const SizedBox()); });
  testWidgets('Settings renders empty', (t) async { await _pumpScreen(t, const SettingsScreen()); await t.pumpWidget(const SizedBox()); });
}
