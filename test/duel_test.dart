import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/duel.dart';
import 'package:fix_it/duel_screen.dart';
import 'package:fix_it/reference.dart';
import 'package:fix_it/team.dart';

TeamStore phone(String name) {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': 'M$name', 'team': 'T1', 'name': 'Team', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)), 'members': [Member(id: 'M$name', name: name, updated: 1).toJson()]}, restore: true);
  return s;
}

Future<void> settle() async { for (var i = 0; i < 80; i++) { await Future<void>.delayed(Duration.zero); } }

RefTable table(String id, List<String> cols, List<List<String>> rows) => RefTable.fromJson({'id': id, 'category': 'c', 'title': 'Bolt torque', 'source': '', 'columns': cols, 'rows': rows});
final bolts = table('bolt_torque', ['Size', '8.8 (Nm)', '10.9 (Nm)'], [['M6', '10', '15'], ['M8', '25', '36'], ['M10', '49', '72'], ['M12', '85', '125'], ['M16', '210', '310']]);

void main() {
  test('same seed, same challenge on both phones', () {
    expect(reactionDelays(42), reactionDelays(42));
    expect(make24Numbers(9), make24Numbers(9));
    expect(wirePath(5), wirePath(5));
    expect(quizQuestions([bolts], 3).map((q) => q.q), quizQuestions([bolts], 3).map((q) => q.q));
    expect(Artillery(8).ground, Artillery(8).ground);
  });

  test('Make 24: puzzles are solvable, answers are checked', () {
    for (var s = 0; s < 30; s++) { expect(can24(make24Numbers(s)), isTrue); }
    expect(check24('(8-4)×(3+3)', [8, 4, 3, 3]), isTrue);
    expect(check24('8×3', [8, 3, 1, 1]), isFalse, reason: 'must use all four');
    expect(check24('6×4+1-1', [6, 4, 1, 1]), isTrue);
    expect(evalExpr('2+'), isNull);
    expect(evalExpr('8÷0'), isNull);
  });

  test('quiz questions come from the table, four options, one right', () {
    final q = quizQuestions([bolts], 1, 5);
    expect(q, hasLength(5));
    for (final x in q) { expect(x.options.toSet(), hasLength(4)); expect(x.answer, inInclusiveRange(0, 3)); }
    expect(quizPoints(true, 0), 150); expect(quizPoints(false, 0), 0); expect(quizPoints(true, 20000), 100);
  });

  test('scores and winners', () {
    expect(reactionScore([200, 300, -1]), 500);
    expect(duelOutcome(DuelGame.reaction, 200, 250), 1);
    expect(duelOutcome(DuelGame.quiz, 200, 250), -1);
    expect(duelOutcome(DuelGame.torque, 3, 3), 0);
    final t = torqueTargets(4, bolts);
    expect(t, hasLength(5));
    expect(torqueError(50, 55), closeTo(10, 1e-9));
    expect(torqueAt(50, 2500), closeTo(60, 1e-9));
  });

  test('artillery: shots are the same on both phones; three hits wins', () {
    final a = Artillery(77), b = Artillery(77);
    for (var i = 0; i < 6; i++) { a.fire(30.0 + i * 7, 50.0 + i * 5); b.fire(30.0 + i * 7, 50.0 + i * 5); }
    expect(a.hp, b.hp); expect(a.turn, b.turn);
    // find a hitting shot by search and check it lands on the other tank
    final c = Artillery(77);
    (double, double)? hit;
    for (var ang = 10.0; ang < 80 && hit == null; ang += 1) { for (var p = 20.0; p <= 100 && hit == null; p += 1) { if ((c.fly(0, ang, p).$2 - c.tankX(1)).abs() < .045) hit = (ang, p); } }
    expect(hit, isNotNull);
    expect(c.fire(hit!.$1, hit.$2), isTrue);
    expect(c.hp[1], 2);
  });

  test('duel link: invite → accept → scores swap → host logs the winner once', () async {
    final a = phone('Ann'), b = phone('Bob');
    final net = MemoryNetwork();
    final la = CrewLinkService.build(transports: [MemoryTransport(net, 'a', maxFrame: 600)], store: a, confirm: (s, c) async => true);
    final lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b', maxFrame: 600)], store: b, confirm: (s, c) async => true);
    final da = DuelLink()..useHub(la)..store = a, db = DuelLink()..useHub(lb)..store = b;
    await la.start(); await lb.start(); await settle();
    final s = await la.connect(la.peers.values.single); await s.opened; await settle();
    await da.host(s, DuelGame.make24, seedFor: 1234); await settle();
    expect(db.state, DuelState.invited);
    expect(db.invite!.game, DuelGame.make24);
    expect(db.invite!.seed, 1234);
    await db.accept(); await settle();
    expect(da.state, DuelState.playing); expect(db.state, DuelState.playing);
    await db.finish(12.5); await settle();
    expect(da.theirScore, 12.5);
    await da.finish(9.0); await settle();
    expect(da.outcome, 1); expect(db.outcome, -1);
    expect(da.state, DuelState.done);
    expect(a.scores.values.where((e) => e.kind == 'duel').single.member, 'MAnn');
    expect(b.scores.values.where((e) => e.kind == 'duel'), isEmpty, reason: 'guest doesn\'t log: the host\'s score syncs');
    // artillery shots relay
    final got = <(double, double)>[];
    final sub = db.shots.stream.listen(got.add);
    await da.sendShot(40, 70); await settle();
    expect(got, [(40.0, 70.0)]);
    await sub.cancel();
    await la.stop(); await lb.stop();
  });

  testWidgets('lobby lists six games; practice games run', (t) async {
    t.view.physicalSize = const Size(1080, 4800); t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: DuelLobby(demo: 'lobby')));
    await t.pump();
    final sc = find.descendant(of: find.byKey(const Key('duel_list')), matching: find.byType(Scrollable)).first;
    for (final g in DuelGame.values) { await t.scrollUntilVisible(find.byKey(Key('duel_${g.name}')), 100, scrollable: sc); expect(find.byKey(Key('duel_${g.name}')), findsOneWidget); }
    expect(find.byKey(const Key('challenge_artillery')), findsOneWidget);
    await t.pumpWidget(const MaterialApp(home: DuelLobby(demo: 'invite', key: ValueKey('i'))));
    await t.pump();
    expect(find.byKey(const Key('duel_invite')), findsOneWidget);

    var score = -1.0;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Make24Duel(seed: 7, onDone: (v) => score = v.toDouble()))));
    await t.tap(find.byKey(const Key('m24_giveup')));
    expect(score, 999);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: TorqueDuel(seed: 1, table: bolts, onDone: (v) => score = v.toDouble()))));
    await t.pump();
    for (var i = 0; i < 5; i++) {
      final g = await t.startGesture(t.getCenter(find.byKey(const Key('torque_pull'))));
      await t.pump(const Duration(milliseconds: 2000));
      await g.up();
      await t.pump();
    }
    expect(score, inInclusiveRange(0, 100), reason: 'five bolts done (test clock: the stopwatch barely moves)');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: QuizDuel(seed: 1, tables: [bolts], onDone: (v) => score = v.toDouble()))));
    await t.pump();
    expect(find.byKey(const Key('quiz_q')), findsOneWidget);
    await t.pumpWidget(const MaterialApp(home: DuelPlay(game: DuelGame.artillery, seed: 3)));
    await t.pump();
    expect(find.byKey(const Key('art_fire')), findsOneWidget);
    await t.tap(find.byKey(const Key('art_fire')));
    await t.pump(const Duration(seconds: 2));
    expect(find.byKey(const Key('art_status')), findsOneWidget);
  });
}
