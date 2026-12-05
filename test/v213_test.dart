// v2.13: the Ref tab is now the Black Book, with its own painted mark.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/blackbook.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/main.dart';
import 'package:fix_it/onboarding.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/shift.dart';
import 'package:fix_it/tree.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load()]);
  });

  testWidgets('v2.36: Reference opens from Home (Tools & reference); the mark belongs to the app', (t) async {
    await t.binding.setSurfaceSize(const Size(412, 915));
    await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: const Shell(initialTab: kTabRef)));
    for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
    expect(find.descendant(of: find.byKey(const Key('nav_bar')), matching: find.byType(BlackBookIcon)), findsNothing);
    expect(find.byKey(const Key('reference_hero')), findsOneWidget);
    expect(find.byType(BlackBookBackdrop), findsNothing);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('all mark concepts paint (mono, colour and backdrop) at several sizes', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Wrap(children: [
      for (final k in [1, 2, 3, 4]) ...[
        for (final s in [16.0, 24.0, 48.0]) BlackBookIcon(size: s, concept: k, color: Colors.amber),
        BlackBookMark(size: 96, concept: k),
        SizedBox(width: 300, height: 120, child: BlackBookBackdrop(concept: k)),
      ],
    ]))));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.byType(BlackBookIcon), findsNWidgets(12));
    expect(blackBookConcept, 4); // v2.14: the watchful book
  });

  test('tour and tips call the tab Reference; the first welcome card shows the app mark', () {
    expect(tourSteps.where((s) => s.title == 'Ref' && s.tab == 6), hasLength(1));
    expect(sectionTips.length, 7);
    expect(welcomeCards.first.blackBook, isTrue);
    expect(welcomeCards.first.title, startsWith('Black Book'));
  });
}
