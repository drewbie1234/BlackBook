import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/seasons.dart';

TeamStore fresh() {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': 'Mme', 'team': 'T1', 'key': base64.encode(List.filled(32, 1)), 'members': [Member(id: 'Mme', name: 'Me Myself', shift: 'Nights', updated: 1).toJson()]}, restore: true);
  return s;
}

int ms(int y, int m, int d) => DateTime(y, m, d, 12).millisecondsSinceEpoch;

void main() {
  setUp(() => TeamStore.now = () => ms(2026, 10, 13));
  tearDown(() => TeamStore.now = () => DateTime.now().millisecondsSinceEpoch);

  test('season is the calendar month; days left counts to the 1st', () {
    final se = Season.of(DateTime(2026, 10, 13));
    expect(se.key, '2026-10');
    expect(se.name, 'October 2026');
    expect(se.prev.key, '2026-09');
    expect(Season.of(DateTime(2026, 1, 5)).prev.key, '2025-12');
    expect(se.daysLeft(DateTime(2026, 10, 13)), 19);
    expect(se.contains(ms(2026, 10, 31)), isTrue);
    expect(se.contains(ms(2026, 11, 1)), isFalse);
  });

  test('season points: points as-is, wins x3, other scores 1 each; only this month', () {
    final s = fresh();
    final d = s.addMember('Alex', shift: 'Days');
    s.addScore('Mme', 'points', 5, at: ms(2026, 10, 2));
    s.addScore('Mme', 'reaction', 250, at: ms(2026, 10, 3));
    s.addScore(d.id, 'duel', 2, at: ms(2026, 10, 4));
    s.addScore(d.id, 'points', 100, at: ms(2026, 9, 4)); // last season
    final x = Seasons(s);
    final p = x.people(x.current);
    expect([for (final r in p) (r.label, r.points)], [('Alex', 6), ('Me Myself', 6)]);
    final sh = x.shifts(x.current);
    expect(sh.map((r) => r.label), containsAll(['Days', 'Nights']));
    expect(sh.firstWhere((r) => r.mine).label, 'Nights');
  });

  test('trophies go to finished seasons only; ties share; shift trophy too', () {
    final s = fresh();
    final d = s.addMember('Alex', shift: 'Days');
    final g = s.addMember('Riley', shift: 'Nights');
    s.addScore('Mme', 'points', 7, at: ms(2026, 9, 2));
    s.addScore(g.id, 'points', 7, at: ms(2026, 9, 3));
    s.addScore(d.id, 'points', 9, at: ms(2026, 9, 4));
    s.addScore(d.id, 'points', 50, at: ms(2026, 10, 4)); // current: no trophy yet
    final x = Seasons(s);
    expect(x.finished().map((e) => e.key), ['2026-09']);
    final t = x.trophies();
    expect(t.where((e) => !e.shift).single.winner, 'Alex');
    expect(t.where((e) => e.shift).single.winner, 'Nights'); // 14 vs 9
    expect(x.trophiesOf(s.me).single.shift, isTrue);
    expect(x.earned(s.me), containsAll(['first', 'shift']));
    expect(x.earned(s.me).contains('champ'), isFalse);
    expect(x.earned(s.members[d.id]!), containsAll(['champ', 'bigmonth']));
  });

  test('badges: quick hands, duellist, regular, tea hero', () {
    final s = fresh();
    s.addScore('Mme', 'reaction', 210, at: ms(2026, 10, 1));
    s.addScore('Mme', 'duel', 1, at: ms(2026, 10, 1));
    s.addScore('Mme', 'duel', 2, at: ms(2026, 10, 2));
    for (var i = 1; i <= 10; i++) { s.addScore('Mme', 'points', 1, at: ms(2026, 8, i)); }
    final tea = s.addTracker(TrackerType.tea, 'Tea');
    for (var i = 0; i < 10; i++) { s.track(tea.id, member: 'Mme', value: 4); }
    expect(Seasons(s).earned(s.me), containsAll(['first', 'quick', 'duellist', 'regular', 'tea']));
  });

  test('demo seed gives last month a champion', () {
    final s = fresh()..seedDemo();
    final x = Seasons(s);
    expect(x.trophies().where((t) => !t.shift), isNotEmpty);
  });

  testWidgets('season and trophy screens render', (t) async {
    final s = TeamStore.i..persist = false;
    s.fromJson({'self': 'Mme', 'team': 'T1', 'key': base64.encode(List.filled(32, 1)), 'members': [Member(id: 'Mme', name: 'Me Myself', shift: 'Nights', updated: 1).toJson()]}, restore: true);
    s.seedDemo();
    await t.pumpWidget(const MaterialApp(home: SeasonScreen()));
    await t.pumpAndSettle();
    expect(find.text('October 2026'), findsWidgets);
    expect(find.byKey(const Key('season_g_true')), findsNothing); // v2.35.1: shift grouping hidden
    await t.tap(find.byKey(const Key('season_m_2026-09')));
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.emoji_events), findsWidgets);
    await t.pumpWidget(const MaterialApp(home: TrophyScreen()));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('badge_first')), findsOneWidget);
    await t.scrollUntilVisible(find.text('September 2026'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('September 2026'), findsWidgets);
  });
}
