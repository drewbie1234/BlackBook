// v2.16: Banner is the standard; Shift and Home use the shared hero; compact month fits under the hero.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/ds.dart';
import 'package:fix_it/main.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/shift.dart';
import 'package:fix_it/tree.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await loadHeroDraft();
    await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load()]);
  });
  tearDown(() => heroDraft.value = 0);

  test('Banner is the default for everyone, even with an old v2.15 choice saved', () async {
    SharedPreferences.setMockInitialValues({'fixit_hero_draft': 0});
    await loadHeroDraft();
    expect(heroDraft.value, 1);
    expect(heroDraftNames[kDefaultDraft], 'Standard');
  });

  Future<void> open(WidgetTester t, int tab) async {
    await t.binding.setSurfaceSize(const Size(412, 915));
    await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: tab == 5 ? const Shell(initialTab: 0, initialPage: ShiftTab()) : Shell(initialTab: tab)));
    for (var i = 0; i < 8; i++) { await t.pump(const Duration(milliseconds: 300)); }
  }

  for (final (tab, key) in [(0, 'next_hero'), (5, 'next_shift_card'), (2, 'hero_Jobs')]) {
    testWidgets('tab $tab: shared hero runs edge to edge', (t) async {
      await open(t, tab);
      final f = find.byKey(Key(key)).hitTestable();
      expect(f, findsOneWidget);
      expect(t.getRect(f).left, 0);
      expect(t.getRect(f).width, 412);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('Shift: stats + low-key buttons in the hero; whole month visible under it', (t) async {
    if (ShiftStore.i.pattern == null) return;
    await open(t, 5);
    expect(find.descendant(of: find.byKey(const Key('next_shift_card')), matching: find.byKey(const Key('shift_stats'))), findsOneWidget);
    expect(find.byKey(const Key('leave_pill')), findsOneWidget);
    final hero = t.getRect(find.byKey(const Key('next_shift_card')));
    expect(hero.bottom, lessThan(915 * 0.55));
    final now = DateTime.now();
    final last = DateTime.utc(now.year, now.month + 1, 0);
    final cell = find.byKey(Key('day_${dkey(last)}_${now.month}')).hitTestable();
    expect(cell, findsOneWidget);
    expect(t.getRect(cell).bottom, lessThan(915 - 80));
    expect(t.takeException(), isNull);
  });
}
