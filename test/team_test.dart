import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crew.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/team_screen.dart';

TeamStore fresh({bool demo = false}) {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': 'Mme', 'team': 'T1', 'key': base64.encode(List.filled(32, 1)), 'members': [Member(id: 'Mme', name: 'Me Myself', shift: 'Nights', dept: 'Electrical', updated: 1).toJson()]}, restore: true);
  if (demo) s.seedDemo();
  return s;
}

void main() {
  test('merge: newer copy wins per id, order and repeats do not matter, tombstones stick', () {
    final a = fresh(), b = fresh();
    final m = a.addMember('Alex Reed', shift: 'Nights');
    b.merge(a.shareable());
    b.members[m.id]!..name = 'Alex R'..updated = 100000000000000;
    a.removeMember(m.id); // older than b's edit? no: now() < b's huge time
    a.merge(b.shareable()); b.merge(a.shareable()); a.merge(b.shareable());
    expect(a.members[m.id]!.name, b.members[m.id]!.name);
    expect(a.members[m.id]!.deleted, b.members[m.id]!.deleted);
    // a later removal beats an earlier edit everywhere
    final c = fresh(), d = fresh();
    final x = c.addMember('Riley');
    d.merge(c.shareable());
    TeamStore.now = () => DateTime.now().millisecondsSinceEpoch + 5000;
    c.removeMember(x.id);
    TeamStore.now = () => DateTime.now().millisecondsSinceEpoch;
    d.merge(c.shareable()); d.merge(c.shareable());
    expect(d.members[x.id]!.deleted, isTrue);
    expect(d.active.any((m) => m.id == x.id), isFalse);
  });

  test('my own profile is never changed by a sync', () {
    final a = fresh();
    a.applyRemote({'members': [Member(id: 'Mme', name: 'Hacked', updated: 999999999999999).toJson()]});
    expect(a.me.name, 'Me Myself');
  });

  test('demo team is local only: never in what we share', () {
    final s = fresh(demo: true);
    expect(s.active.length, greaterThan(5));
    final sh = s.shareable();
    expect((sh['members'] as List).length, 1);
    expect(sh['scores'], isEmpty);
    expect(sh['trackers'], isEmpty);
    expect(sh['events'], isEmpty);
    s.addScore(s.selfId, 'reaction', 222);
    expect((s.shareable()['scores'] as List).length, 1);
    expect(jsonEncode(sh), isNot(contains('vault')));
  });

  test('scoreboard points credit by linked member id; names are only suggestions', () {
    final s = fresh();
    final dave = s.addMember('Alex Reed');
    s.addMember('Alex Smith');
    expect(s.suggest('alex reed')!.id, dave.id);
    s.creditBoard('Pool', {}, ['Alex Reed'], 3); // not linked → no credit even with an exact name
    expect(s.bestOf(dave.id, 'points'), isNull);
    s.creditBoard('Pool', {'AR': dave.id}, ['AR'], 3);
    expect(s.bestOf(dave.id, 'points'), 3);
  });

  test('leaderboards: people, shifts (mine marked), departments, week vs all time', () {
    final s = fresh();
    final a = s.addMember('Ann', shift: 'Days', dept: 'Mechanical');
    final b = s.addMember('Bob', shift: 'Nights', dept: 'Electrical');
    s.addScore(a.id, 'points', 5); s.addScore(b.id, 'points', 2); s.addScore(s.selfId, 'points', 4);
    s.addScore(a.id, 'points', 50, at: DateTime.now().subtract(const Duration(days: 30)).millisecondsSinceEpoch);
    expect(s.board('points', Period.week, Grouping.people).map((r) => r.label).toList(), ['Ann', 'Me Myself', 'Bob']);
    expect(s.board('points', Period.all, Grouping.people).first.value, 55);
    final sh = s.board('points', Period.week, Grouping.shifts);
    expect(sh.first.label, 'Nights'); expect(sh.first.value, 6); expect(sh.first.mine, isTrue);
    expect(s.board('points', Period.week, Grouping.depts).firstWhere((r) => r.mine).label, 'Electrical');
    s.addScore(a.id, 'reaction', 300); s.addScore(b.id, 'reaction', 210); s.addScore(b.id, 'reaction', 250);
    expect(s.board('reaction', Period.all, Grouping.people).first.label, 'Bob');
    expect(s.board('reaction', Period.all, Grouping.people).first.value, 210);
  });

  test('trackers: tea round is fair by count, kitty balance, days since', () {
    final s = fresh();
    final a = s.addMember('Ann'), b = s.addMember('Bob');
    final tea = s.addTracker(TrackerType.tea, 'Tea');
    s.track(tea.id, member: a.id); s.track(tea.id, member: s.selfId);
    expect(s.teaNext(tea.id), b.id);
    s.track(tea.id, member: b.id); s.track(tea.id, member: b.id);
    expect(s.teaCounts(tea.id)[b.id], 2);
    final kit = s.addTracker(TrackerType.kitty, 'Kitty');
    s.track(kit.id, value: 1000); s.track(kit.id, value: -350);
    expect(s.kitty(kit.id), 650);
    expect(money(650), '£6.50');
    s.undo(s.eventsOf(kit.id).first);
    expect(s.kitty(kit.id), anyOf(1000, -350));
    final since = s.addTracker(TrackerType.since, 'Since');
    s.track(since.id);
    expect(s.daysSince(since.id, at: DateTime.now().add(const Duration(days: 3))), 3);
    // two phones logging rounds at once never lose one (events union)
    final o = fresh(); o.merge(s.shareable());
    o.track(tea.id, member: a.id); s.track(tea.id, member: a.id);
    o.merge(s.shareable()); s.merge(o.shareable());
    expect(s.teaCounts(tea.id)[a.id], 3); expect(o.teaCounts(tea.id)[a.id], 3);
  });

  test('team code: QR invite round trip, join adopts the key; leave and reset rotate it', () {
    final a = fresh(), b = TeamStore()..persist = false;
    b.fromJson({'self': 'Mb', 'team': 'T2', 'key': base64.encode(List.filled(32, 2)), 'members': [Member(id: 'Mb', name: 'Bob', updated: 1).toJson()]}, restore: true);
    final code = a.inviteCode();
    expect(code.startsWith('BBTEAM1:'), isTrue);
    expect(utf8.decode(base64Url.decode(code.substring(8))), isNot(contains('vault')));
    expect(() => b.parseInvite('hello'), throwsA(isA<String>()));
    b.acceptInvite(code);
    expect(b.teamId, a.teamId); expect(b.key, a.key); expect(b.members.containsKey('Mme'), isTrue);
    final k = List.of(a.key), id = a.teamId;
    a.resetKey();
    expect(a.key, isNot(k)); expect(a.teamId, isNot(id)); expect(a.members.length, 1);
    a.addMember('Zed'); final k2 = List.of(a.key);
    a.leave();
    expect(a.key, isNot(k2)); expect(a.active.length, 1); expect(a.me.name, 'Me Myself');
  });

  test('demo: every shift shows on this week\'s shift board', () {
    final s = fresh(demo: true);
    final labels = s.board('points', Period.week, Grouping.shifts).map((r) => r.label).toSet();
    expect(labels, containsAll(['Days', 'Nights', 'Lates']));
  });

  test('backup round trip keeps self, team key, members, scores and trackers', () {
    final a = fresh(demo: true);
    final j = jsonDecode(jsonEncode(a.toJson()));
    final b = TeamStore()..persist = false;
    b.fromJson(j, restore: true);
    expect(b.selfId, a.selfId); expect(b.key, a.key);
    expect(b.members.length, a.members.length); expect(b.scores.length, a.scores.length); expect(b.trackers.length, 3);
  });

  testWidgets('Team page: hero with top three and every section opens directly', (t) async {
    SharedPreferences.setMockInitialValues({});
    TeamStore.i..persist = false..fromJson(fresh(demo: true).toJson(), restore: true);
    await CrewStore.i.load();
    t.view.physicalSize = const Size(1080, 2340); t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: CrewScreen()));
    await t.pump();
    expect(find.byKey(const Key('top_three')), findsNothing); // v2.35.1 declutter
    for (final k in ['MEMBERS', 'PLAY', 'FUN', 'SEND & RECEIVE']) {
      await t.scrollUntilVisible(find.text(k), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text(k), findsOneWidget, reason: k);
    }
    await t.scrollUntilVisible(find.byKey(const Key('privacy_note')), 300, scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('privacy_note')), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const Key('tracker_Kdemo_tea')), -300, scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const Key('tracker_Kdemo_tea')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('tea_next')), findsOneWidget);
    final before = TeamStore.i.eventsOf('Kdemo_tea').length;
    await t.tap(find.byKey(const Key('tea_next')));
    await t.pump();
    expect(TeamStore.i.eventsOf('Kdemo_tea').length, before + 1);
  });

  testWidgets('scoreboard player picker links a player to a member', (t) async {
    SharedPreferences.setMockInitialValues({});
    TeamStore.i..persist = false..fromJson(fresh(demo: true).toJson(), restore: true);
    final team = CrewTeam('Reds', 0, players: ['Jordan']);
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () => linkPlayers(c, team), child: const Text('go')))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('Suggested: Jordan Cole'), findsOneWidget);
    await t.tap(find.byKey(const Key('accept_Jordan')));
    await t.pump();
    expect(TeamStore.i.members[team.links['Jordan']]!.name, 'Jordan Cole');
  });
}
