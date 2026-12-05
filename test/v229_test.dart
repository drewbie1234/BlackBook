import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/free.dart';
import 'package:fix_it/gamer.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/tournament.dart';

TeamStore crew(String self, List<String> names) {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': 'M$self', 'team': 'T1', 'name': 'Team', 'key': base64.encode(Uint8List(32)),
    'members': [for (final n in {self, ...names}) Member(id: 'M$n', name: n, updated: 1, shift: n == 'Cy' ? 'Nights' : 'Days').toJson()]}, restore: true);
  return s;
}

/// Plays every open match: the lower seed index wins, the other player agrees.
void playAll(Tourneys x, Tourney t, {int guard = 60}) {
  for (var i = 0; i < guard && !x.byId(t.id)!.done; i++) {
    final open = x.matches(t.id).where((m) => !m.played).toList();
    if (open.isEmpty) break;
    for (final m in open) {
      final p = x.byId(t.id)!.players;
      final w = p.indexOf(m.a) < p.indexOf(m.b) ? m.a : m.b;
      x.claim(m, w);
      x.answer(x.matches(t.id).firstWhere((y) => y.id == m.id), true);
    }
  }
}

void main() {
  final six = ['Ann', 'Bo', 'Cy', 'Di', 'Ed', 'Flo'];
  test('knockout: 5 players get byes, top seed wins, one champion with trophy + bonus points', () {
    final s = crew('Ann', six);
    final x = Tourneys(s);
    final t = x.create(name: 'Cup', format: TFormat.knockout, seeding: 'random', game: 'duel', players: ['MAnn', 'MBo', 'MCy', 'MDi', 'MEd']);
    expect(x.matches(t.id).where((m) => m.bye).length, 1);
    playAll(x, t);
    final done = x.byId(t.id)!;
    expect(done.done, isTrue);
    expect(done.winner, done.players.first, reason: 'best seed always wins in this run');
    expect(x.matches(t.id).where((m) => !m.bye).length, 4, reason: 'n-1 real matches');
    expect(s.scores['TB${t.id}']!.value, tBonus);
    expect(recordOf(done.winner, s).trophies, 1);
    expect(s.board('duel', Period.all, Grouping.people).first.key, done.winner);
  });

  test('double knockout: everyone but the champion loses twice', () {
    final s = crew('Ann', six);
    final x = Tourneys(s);
    final t = x.create(name: 'DK', format: TFormat.double, seeding: 'random', game: 'manual', players: [for (final n in six) 'M$n']);
    playAll(x, t);
    final d = x.byId(t.id)!;
    expect(d.done, isTrue);
    final l = x.losses(d);
    expect(l[d.winner], lessThan(2));
    expect(l.entries.where((e) => e.key != d.winner).every((e) => e.value == 2), isTrue);
    expect(x.matches(t.id).any((m) => m.bracket == 'L'), isTrue);
    expect(x.matches(t.id).any((m) => m.bracket == 'F'), isTrue);
  });

  test('league plays everyone twice, round robin once; table decides', () {
    final s = crew('Ann', six);
    final x = Tourneys(s);
    final l = x.create(name: 'L', format: TFormat.league, seeding: 'random', game: 'tv', players: ['MAnn', 'MBo', 'MCy', 'MDi']);
    final r = x.create(name: 'R', format: TFormat.robin, seeding: 'random', game: 'tv', players: ['MAnn', 'MBo', 'MCy', 'MDi', 'MEd']);
    expect(x.matches(l.id).length, 12);
    expect(x.matches(r.id).length, 10);
    playAll(x, l); playAll(x, r);
    expect(x.byId(l.id)!.winner, x.byId(l.id)!.players.first);
    expect(x.table(x.byId(r.id)!).first.$2, 4);
  });

  test('confirmed Who won?: pending does not advance; disagree reopens; season seeding', () {
    final s = crew('Ann', six);
    final x = Tourneys(s);
    s.addScore('MDi', 'points', 50);
    final t = x.create(name: 'S', format: TFormat.knockout, seeding: 'season', game: 'duel', players: ['MAnn', 'MBo', 'MDi', 'MEd']);
    expect(x.byId(t.id)!.players.first, 'MDi', reason: 'season leader is top seed');
    final m = x.matches(t.id).first;
    x.claim(m, m.a);
    final pm = x.matches(t.id).first;
    expect(pm.status, 'pending'); expect(pm.played, isFalse);
    x.answer(pm, false);
    expect(x.matches(t.id).first.status, 'disputed');
    expect(x.matches(t.id).first.winner, '');
    expect(x.matches(t.id).length, 2, reason: 'no next round yet');
  });

  test('two phones with the same results build the same bracket; merge in any order', () {
    final a = crew('Ann', six), b = crew('Bo', six);
    final xa = Tourneys(a);
    final t = xa.create(name: 'Sync', format: TFormat.knockout, seeding: 'random', game: 'duel', players: ['MAnn', 'MBo', 'MCy', 'MDi']);
    b.merge(a.shareable());
    final xb = Tourneys(b);
    final m = xb.matches(t.id).firstWhere((m) => m.has('MBo'));
    xb.claim(m, 'MBo');
    a.merge(b.shareable());
    final am = xa.matches(t.id).firstWhere((y) => y.id == m.id);
    expect(xa.canAnswer(am), am.has('MAnn'));
    xa.answer(am, true);
    final other = xa.matches(t.id).firstWhere((y) => y.round == 1 && y.id != m.id);
    xa.claim(other, other.a); xa.answer(xa.matches(t.id).firstWhere((y) => y.id == other.id), true);
    b.merge(a.shareable());
    xb.advance(xb.byId(t.id)!);
    expect({for (final y in xb.matches(t.id)) y.id}, {for (final y in xa.matches(t.id)) y.id});
    expect(xa.matches(t.id).where((y) => y.round == 2).length, 1);
  });

  test('gamer profile round-trips; record and streak from wins and losses', () {
    final s = crew('Ann', six);
    s.updateMe(tag: 'AnnTheSpanner', fav: 'Make 24', main: 'Toad', pads: '8BitDo Pro 2');
    final j = Member.fromJson(jsonDecode(jsonEncode(s.me.toJson())));
    expect([j.tag, j.fav, j.main, j.pads], ['AnnTheSpanner', 'Make 24', 'Toad', '8BitDo Pro 2']);
    s.addScore('MAnn', 'duel', 1, vs: 'MBo', at: 1000);
    s.addScore('MBo', 'duel', 1, vs: 'MAnn', at: 2000);
    s.addScore('MAnn', 'link', 1, vs: 'MBo', at: 3000);
    s.addScore('MAnn', 'duel', 1, vs: 'MCy', at: 4000);
    s.addScore('MAnn', 'duel', 1, vs: 'MCy', at: 5000, status: 'disputed');
    final r = recordOf('MAnn', s);
    expect([r.wins, r.losses, r.streak], [3, 1, 'W2']);
    expect(recordOf('MBo', s).streak, 'L1');
  });

  test('free to play: until = duration, audience shift only reaches the same shift', () {
    final s = crew('Ann', six);
    final now = DateTime(2026, 10, 13, 9);
    expect(FreeLink.untilFor(const Duration(minutes: 30), now: now), now.add(const Duration(minutes: 30)).millisecondsSinceEpoch);
    expect(FreeLink.forMe({'a': 'shift', 'sh': 'Days'}, s), isTrue);
    expect(FreeLink.forMe({'a': 'shift', 'sh': 'Nights'}, s), isFalse);
    expect(FreeLink.forMe({'a': 'crew', 'sh': 'Nights'}, s), isTrue);
    s.updateMe(freeUntil: TeamStore.now() + 60000, freeGame: 'Pool', freeAud: 'shift');
    final j = Member.fromJson(jsonDecode(jsonEncode(s.me.toJson())));
    expect([j.freeAt(TeamStore.now()), j.freeGame, j.freeAud], [true, 'Pool', 'shift']);
    expect(j.freeAt(TeamStore.now() + 120000), isFalse, reason: 'switches off by itself');
  });

  testWidgets('tournament screens: list, bracket, match panel; gamer card; free panel', (t) async {
    final s = TeamStore.i..persist = false;
    s.fromJson({'self': 'MAnn', 'team': 'T1', 'key': base64.encode(List.filled(32, 1)), 'members': [for (final n in six) Member(id: 'M$n', name: n, updated: 1).toJson()]}, restore: true);
    final tr = Tourneys().create(name: 'Break-room cup', format: TFormat.double, seeding: 'random', game: 'manual', players: [for (final n in six) 'M$n']);
    await t.pumpWidget(const MaterialApp(home: TournamentsScreen()));
    await t.pumpAndSettle();
    expect(find.text('Break-room cup'), findsOneWidget);
    await t.pumpWidget(MaterialApp(home: TournamentScreen(id: tr.id)));
    await t.pumpAndSettle();
    final first = Tourneys().matches(tr.id).first;
    await t.tap(find.byKey(Key('match_${first.id}')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key('match_won_${first.a}')));
    await t.pumpAndSettle();
    expect(Tourneys().matches(tr.id).first.status, 'pending');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: GamerSection(s.members['MBo']!, onChallenge: () {}))));
    expect(find.byKey(const Key('gamer_challenge')), findsOneWidget);
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => freeToPlayPanel(c, demo: true), child: const Text('open'))))));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('free_shift')), findsNothing); // v2.35.1: no shifts on profiles
    expect(find.byKey(const Key('free_crew')), findsOneWidget);
  });
}
