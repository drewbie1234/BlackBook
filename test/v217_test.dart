// v2.17: Home hub (standard-size hero with search inside), Crew: scoreboards, spinners, games; Crew in full backups.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/clock_dot.dart';
import 'package:fix_it/crew.dart';
import 'package:fix_it/emu_screen.dart' show ArcadeScreen;
import 'package:fix_it/docs.dart';
import 'package:fix_it/ds.dart';
import 'package:fix_it/main.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/shift.dart';
import 'package:fix_it/tree.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    heroDraft.value = kDefaultDraft;
    await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load(), CrewStore.i.load()]);
  });
  tearDown(() => heroDraft.value = 0);

  Future<void> pumpApp(WidgetTester t, Widget home) async {
    await t.binding.setSurfaceSize(const Size(412, 915));
    await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: home));
    for (var i = 0; i < 8; i++) { await t.pump(const Duration(milliseconds: 300)); }
  }

  test('demo data on first run only', () async {
    expect(CrewStore.i.boards, isNotEmpty);
    expect(CrewStore.i.wheels.map((w) => w.name), containsAll(['Takeaway', 'Pick someone']));
    expect(CrewStore.i.wheels.firstWhere((w) => w.name == 'Takeaway').items, containsAll(['Pizza', 'Chinese', 'Indian', 'Chippy', 'Kebab', 'Burger']));
    CrewStore.i.boards.clear();
    await CrewStore.i.save();
    await CrewStore.i.load();
    expect(CrewStore.i.boards, isEmpty, reason: 'an emptied list stays empty');
  });

  test('scores, history, reset; Pick someone uses team players', () {
    final s = CrewStore.i, b = s.boards.first, t = b.teams.first, p0 = t.points;
    s.score(b, t, 1); s.score(b, t, 1); s.score(b, t, -1);
    expect(t.points, p0 + 1);
    expect(b.history.length, 3);
    s.reset(b);
    expect(b.teams.every((x) => x.points == 0), isTrue);
    expect(b.history, isEmpty);
    expect(s.slices(s.wheels.firstWhere((w) => w.people)), containsAll(['Alex', 'Riley']));
  });

  test('Team is included in a full backup and restored', () async {
    CrewStore.i.boards.first.name = 'Darts';
    final bun = await buildBundle(ShareTarget.full());
    expect((bun.json['crew'] as Map)['boards'], isNotEmpty);
    CrewStore.i.boards.clear();
    CrewStore.i.fromJson(bun.json['crew']);
    expect(CrewStore.i.boards.first.name, 'Darts');
  });

  testWidgets('Home hero is the same height as other tabs and holds the search; hub reaches every area', (t) async {
    await pumpApp(t, const Shell(initialTab: 0));
    final home = t.getRect(find.byKey(const Key('next_hero')));
    expect(find.descendant(of: find.byKey(const Key('next_hero')), matching: find.byKey(const Key('home_search'))), findsOneWidget);
    for (final k in ['assets', 'jobs', 'parts', 'shift', 'reference', 'vault', 'photos', 'team']) {
      expect(find.byKey(Key('hub_$k')), findsOneWidget, reason: k);
    }
    // v2.17.2: exactly the same height as every section hero (1 px for rounding).
    for (final (tab, k) in [(1, 'hero_Assets'), (2, 'hero_Jobs'), (3, 'hero_Parts'), (4, 'crew_hero'), (5, 'arcade_hero'), (6, 'hero_Reference tables')]) {
      tabIndex.value = tab;
      for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
      expect((home.height - t.getRect(find.byKey(Key(k)).hitTestable()).height).abs(), lessThanOrEqualTo(1), reason: k);
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('scoreboard: one tap adds a point', (t) async {
    await pumpApp(t, const BoardScreen(id: 'B1'));
    final team = CrewStore.i.boards.first.teams.first, p = team.points;
    await t.tap(find.byKey(Key('plus_${team.name}')));
    await t.pump();
    expect(team.points, p + 1);
  });

  testWidgets('spinner lands on a slice and shows it in a slide-up panel', (t) async {
    await pumpApp(t, const SpinnerScreen(id: 'W1'));
    await t.tap(find.byKey(const Key('wheel')));
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('spin_result')), findsOneWidget);
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
  });

  testWidgets('games: coin flip opens a panel; Team hub lists sections', (t) async {
    await pumpApp(t, const ArcadeScreen());
    await t.scrollUntilVisible(find.byKey(const Key('game_coin')), 300, scrollable: find.descendant(of: find.byKey(const Key('arcade_list')), matching: find.byType(Scrollable)).first);
    await t.ensureVisible(find.byKey(const Key('game_coin')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('game_coin')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('coin_result')), findsOneWidget);
  });

  test('month snap is remembered', () async {
    await loadMonthSnap();
    expect(monthSnap.value, isTrue);
    await setMonthSnap(false);
    monthSnap.value = true;
    await loadMonthSnap();
    expect(monthSnap.value, isFalse);
    await setMonthSnap(true);
  });

  for (final sz in [const Size(412, 915), const Size(360, 780), const Size(600, 960)]) {
    testWidgets('hero heights match exactly at $sz', (t) async {
      await t.binding.setSurfaceSize(sz);
      await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: const Shell(initialTab: 0)));
      for (var i = 0; i < 8; i++) { await t.pump(const Duration(milliseconds: 300)); }
      final h = t.getRect(find.byKey(const Key('next_hero'))).height;
      for (final (tab, k) in [(1, 'hero_Assets'), (2, 'hero_Jobs'), (3, 'hero_Parts'), (4, 'crew_hero'), (5, 'arcade_hero'), (6, 'hero_Reference tables')]) {
        tabIndex.value = tab;
        for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
        expect((h - t.getRect(find.byKey(Key(k)).hitTestable()).height).abs(), lessThanOrEqualTo(1), reason: '$k at $sz');
      }
      // v2.18: Reference sub-tabs sit under the hero, so each Reference hero is edge to edge and the same height.
      for (final (sub, k) in [(0, 'hero_Reference tables'), (1, 'hero_Calculators'), (2, 'hero_Documents')]) {
        refSub.value = sub;
        tabIndex.value = kTabRef;
        for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
        final r = t.getRect(find.byKey(Key(k)).hitTestable());
        expect(r.left, 0, reason: k);
        expect((h - r.height).abs(), lessThanOrEqualTo(1), reason: '$k at $sz');
        expect(find.byKey(const Key('ref_subtabs')).hitTestable(), findsOneWidget);
        expect(t.getRect(find.byKey(const Key('ref_subtabs')).hitTestable()).top, greaterThanOrEqualTo(r.bottom - 1));
      }
      refSub.value = 0;
      expect(t.takeException(), isNull);
      tabIndex.value = 0;
    });
  }

  testWidgets("today's block and clock dot in the 14-day strip", (t) async {
    await pumpApp(t, const Shell(initialTab: 0));
    expect(find.descendant(of: find.byKey(const Key('next14')), matching: find.byKey(const Key('today_block'))), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('today_block')), matching: find.byKey(const Key('clock_dot'))), findsOneWidget);
  });

  test('clock maths and dot style choice', () async {
    final k = DayClock.of(DateTime(2026, 10, 12, 12), (DateTime(2026, 10, 12, 6), DateTime(2026, 10, 12, 18)));
    expect(k.now, closeTo(.5, 1e-6));
    expect(k.onShift, isTrue);
    expect(k.shiftFrac, closeTo(.5, 1e-6));
    await loadTodayDot();
    expect(todayDotStyle.value, kTodayDotStyle);
    await setTodayDot(3);
    todayDotStyle.value = 0;
    await loadTodayDot();
    expect(todayDotStyle.value, 3);
    await setTodayDot(kTodayDotStyle);
  });

  test('v2.18: last night\'s shift carries into the early hours', () {
    final k = DayClock.of(DateTime(2026, 10, 13, 3), (DateTime(2026, 10, 12, 18), DateTime(2026, 10, 13, 6)));
    expect(k.start, closeTo(-.25, 1e-6));
    expect(k.onShift, isTrue);
    expect(k.shiftFrac, closeTo(.75, 1e-6));
  });

  testWidgets('v2.18: header mark, title and tagline are the same size on every tab', (t) async {
    await pumpApp(t, const Shell(initialTab: 0));
    const titles = ['Black Book', 'Assets', 'Jobs', 'Parts', 'Team', 'Arcade', 'Reference'];
    Size? mark, word, tag;
    double? bar;
    for (var tab = 0; tab < 7; tab++) {
      tabIndex.value = tab;
      for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
      final lock = find.byKey(tab == 0 ? const Key('brand_lockup') : Key('brand_lockup_${titles[tab]}')).hitTestable();
      final m = t.getSize(find.descendant(of: lock, matching: find.byKey(const Key('brand_mark'))));
      final w = t.getSize(find.descendant(of: lock, matching: find.byKey(tab == 0 ? const Key('brand_wordmark') : Key('brand_wordmark_${titles[tab]}'))));
      final g = t.getSize(find.descendant(of: lock, matching: find.byKey(const Key('brand_tagline'))));
      final b = t.getSize(find.ancestor(of: lock, matching: find.byType(AppBar))).height;
      mark ??= m; tag ??= g; bar ??= b; word ??= w;
      expect(m, mark, reason: titles[tab]);
      expect(w.height, word.height, reason: titles[tab]);
      expect(g.height, tag.height, reason: titles[tab]);
      expect(b, bar, reason: titles[tab]);
    }
    tabIndex.value = 0;
  });
}
