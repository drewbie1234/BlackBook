// v2.15: branded header on every tab, one hero design with quick actions, exploratory layout drafts.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/blackbook.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/ds.dart';
import 'package:fix_it/main.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/shift.dart';
import 'package:fix_it/tree.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    heroDraft.value = 0;
    await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load()]);
  });
  const titles = ['Black Book', 'Assets', 'Jobs', 'Parts', 'Team', 'Arcade', 'Reference'];
  const quick = [null, 'hq_add', 'hq_new_job', 'hq_new_part', 'hq_team', 'arcade_link', 'hq_calcs'];

  for (var tab = 0; tab < 7; tab++) {
    testWidgets('tab ${titles[tab]}: brand lockup with the tab name, amber rule, hero quick actions', (t) async {
      await t.binding.setSurfaceSize(const Size(412, 915));
      await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: Shell(initialTab: tab)));
      for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
      final lock = find.byKey(tab == 0 ? const Key('brand_lockup') : Key('brand_lockup_${titles[tab]}')).hitTestable();
      expect(lock, findsOneWidget);
      expect(find.descendant(of: lock, matching: find.byType(BlackBookMark)), findsOneWidget);
      expect(find.descendant(of: lock, matching: find.text(titles[tab])), findsOneWidget);
      if (tab > 0) expect(find.descendant(of: lock, matching: find.text('BLACK BOOK')), findsOneWidget);
      expect(find.byType(BrandRule).hitTestable(), findsWidgets);
      if (quick[tab] != null) expect(find.byKey(Key(quick[tab]!)).hitTestable(), findsOneWidget, reason: 'key action in the hero');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }

  for (final title in ['Reference', 'Assets', 'Parts', 'Black Book']) {
    testWidgets('header "$title" fits at 2x text, before the bar icons', (t) async {
      await t.binding.setSurfaceSize(const Size(412, 915));
      await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: MediaQuery(
          data: const MediaQueryData(size: Size(412, 915), textScaler: TextScaler.linear(2)),
          child: Builder(builder: (c) => Scaffold(appBar: topBar(c, title, onAdd: () {}), body: const SizedBox())))));
      await t.pump();
      expect(t.takeException(), isNull);
      final lock = find.byKey(title == appName ? const Key('brand_lockup') : Key('brand_lockup_$title'));
      expect(t.getRect(lock).right, lessThanOrEqualTo(t.getRect(find.byKey(const Key('bar_add'))).left + 1));
      expect(t.getRect(lock).left, greaterThanOrEqualTo(0));
    });
  }

  testWidgets('drafts: Standard keeps cards; Flat list turns list boxes into rows; Banner runs the hero edge to edge', (t) async {
    Widget page() => MaterialApp(theme: ThemeData.dark(), home: Scaffold(body: ListView(children: [
          const HeroHeader(section: true, title: 'Jobs', icon: Icons.build, color: AppColors.jobs),
          ListCard(key: const Key('lc'), color: AppColors.jobs, title: 'A job', onTap: () {}),
        ])));
    await t.pumpWidget(page());
    await t.pump(const Duration(seconds: 1));
    expect(find.descendant(of: find.byKey(const Key('lc')), matching: find.byType(Card)), findsOneWidget);
    final std = t.getRect(find.byKey(const Key('hero_Jobs')));
    expect(std.left, greaterThan(0));
    heroDraft.value = 2;
    await t.pump();
    expect(find.descendant(of: find.byKey(const Key('lc')), matching: find.byType(Card)), findsNothing);
    heroDraft.value = 1;
    await t.pump();
    expect(t.getRect(find.byKey(const Key('hero_Jobs'))).left, 0);
    expect(find.descendant(of: find.byKey(const Key('lc')), matching: find.byType(Card)), findsOneWidget);
    heroDraft.value = 3;
    await t.pump();
    expect(t.getRect(find.byKey(const Key('hero_Jobs'))).left, 0);
    expect(find.descendant(of: find.byKey(const Key('lc')), matching: find.byType(Card)), findsNothing);
    expect(t.takeException(), isNull);
    heroDraft.value = 0;
  });

  test('layout preview is saved and defaults to Standard', () async {
    SharedPreferences.setMockInitialValues({});
    await loadHeroDraft();
    expect(heroDraft.value, kDefaultDraft);
    await setHeroDraft(2);
    heroDraft.value = 0;
    await loadHeroDraft();
    expect(heroDraft.value, 2);
    await setHeroDraft(0);
  });
}
