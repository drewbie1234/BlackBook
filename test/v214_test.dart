// v2.14: the app is Black Book (was Fettle, Fix-it). Data, keys and older files keep working.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/backups.dart';
import 'package:fix_it/blackbook.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/main.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/save_file.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/shift.dart';
import 'package:fix_it/storage_scan.dart';
import 'package:fix_it/tree.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load()]);
  });

  test('a real .fettle backup written by Fettle v2.13 opens', () {
    final f = File('test/fixtures/Fettle_backup-20261012-1530.fettle').readAsBytesSync();
    expect(isFixit(f), isTrue);
    expect('${openBundle(f, pin: '2468').json}', contains('Made by Fettle v2.13'));
    expect(friendlyFileTitle('Fettle_backup-20261012-1530.fettle'), 'Full backup');
  });

  test('new files are .blackbook in Downloads/Black Book; all three generations are recognised', () {
    final n = datedName('Black Book backup', 'blackbook');
    expect(n, matches(RegExp(r'^Black_Book_backup-\d{8}-\d{4}\.blackbook$')));
    expect(friendlyFileTitle(n), 'Full backup');
    expect(friendlyFileTitle('Black_Book_Pump_room-20261014-1200.blackbook'), 'Pump room');
    expect(friendlyFileTitle('Fix-it_backup-20261011-1523.fixit'), 'Full backup');
    expect(downloadsFolders.first, 'Black Book');
    expect(downloadsFolders, containsAll(['Fettle', 'Fix-it']));
    for (final e in ['blackbook', 'fettle', 'fixit']) { expect(catOf('/data/app/backups/a.$e'), StoreCat.backups); }
  });

  testWidgets('Home: brand lockup (mark + "Black Book" wordmark) in the app bar with the amber rule', (t) async {
    await t.binding.setSurfaceSize(const Size(412, 915));
    await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: const Shell()));
    for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
    final lock = find.byKey(const Key('brand_lockup'));
    expect(lock, findsOneWidget);
    expect(find.descendant(of: lock, matching: find.byType(BlackBookMark)), findsOneWidget);
    expect(find.byKey(const Key('brand_wordmark')), findsOneWidget);
    expect(find.byType(BrandRule), findsOneWidget);
    expect(t.getRect(lock).bottom, lessThan(100), reason: 'sits in the app bar, not above the content');
    expect(find.bySemanticsLabel('Black Book'), findsWidgets);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('brand lockup scales down at 2x text instead of overflowing', (t) async {
    await t.pumpWidget(const MediaQuery(data: MediaQueryData(size: Size(412, 915), textScaler: TextScaler.linear(2)),
        child: MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 170, height: 56, child: BrandLockup()))))));
    await t.pump();
    expect(t.takeException(), isNull);
  });

  test('no "Fettle" left in user-visible strings in lib/ (compatibility lists excepted)', () {
    final hits = <String>[];
    for (final f in Directory('lib').listSync().whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final raw in f.readAsLinesSync()) {
        final l = raw.replaceAll(RegExp(r'\s//\s.*$'), '');
        if (l.trimLeft().startsWith('//')) continue;
        if (l.contains('Fettle') && !l.contains("'Fettle', 'Fix-it'") && !l.contains('Fettle|Fix')) hits.add('${f.path}: $l');
      }
    }
    expect(hits, isEmpty);
    expect(appName, 'Black Book');
  });

  test('Android label, splash and web are branded Black Book', () {
    expect(File('android/app/src/main/AndroidManifest.xml').readAsStringSync(), contains('android:label="Black Book"'));
    for (final v in ['values-v31', 'values-night-v31']) {
      final s = File('android/app/src/main/res/$v/styles.xml').readAsStringSync();
      expect(s, contains('windowSplashScreenAnimatedIcon'));
      expect(s, contains('@drawable/splash_icon'));
    }
    expect(File('android/app/src/main/res/drawable-nodpi/splash_icon.png').existsSync(), isTrue);
    expect(File('android/app/src/main/res/drawable/launch_background.xml').readAsStringSync(), contains('splash_logo'));
    final web = File('web/index.html').readAsStringSync();
    expect(web, contains('<title>Black Book (prototype)</title>'));
    expect(web, contains('bb-splash'));
    expect(web, contains('flutter-first-frame'));
  });
}
