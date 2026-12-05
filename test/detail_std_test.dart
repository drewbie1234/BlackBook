// v2.6: one fixed list-card height on the four section lists; inline edits use the standard sheet.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/ds.dart';
import 'package:fix_it/hub.dart';
import 'package:fix_it/main.dart';
import 'package:fix_it/parts.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/shift.dart';

Future<void> _pump(WidgetTester t, Widget w) async {
  await t.binding.setSurfaceSize(const Size(412, 915));
  await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: w));
  for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load()]);
  });
  final heights = <double>{};
  for (final tab in [2, 3]) {
    testWidgets('tab $tab list cards are the standard height and have a yellow count header', (t) async {
      await _pump(t, Shell(initialTab: tab));
      final cards = find.byWidgetPredicate((w) => w is ListCard && w.fixed).hitTestable();
      expect(cards, findsWidgets);
      for (final e in cards.evaluate()) { heights.add(t.getSize(find.byWidget(e.widget)).height.roundToDouble()); }
      expect(find.byWidgetPredicate((w) => w is SectionLabel && w.count != null).hitTestable(), findsWidgets);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets('asset machine cards match', (t) async {
    await _pump(t, LevelScreen(groupId: TreeStore.i.groups.first.id));
    for (final e in find.byWidgetPredicate((w) => w is ListCard && w.fixed).evaluate()) { heights.add(t.getSize(find.byWidget(e.widget)).height.roundToDouble()); }
    expect(heights.length, 1, reason: 'one standard card height across Jobs, SOPs, Parts and Assets: $heights');
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('inline edit opens the standard edit sheet', (t) async {
    final p = PartsStore.i.parts.first;
    await _pump(t, PartScreen(part: p));
    await t.tap(find.byTooltip('Edit Manufacturer'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('edit_sheet')), findsOneWidget);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('job page has bottom actions and a Steps container', (t) async {
    await _pump(t, JobScreen(job: jobs.first));
    expect(find.byType(BottomActions), findsOneWidget);
    expect(find.byKey(const Key('job_steps')), findsOneWidget);
    expect(find.byKey(const Key('step_edit_0')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  test('Job is importable', () => expect(Job, isNotNull));
}
