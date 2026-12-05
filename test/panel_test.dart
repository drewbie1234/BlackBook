// v2.7: one slide-up panel system; no old dialog boxes; equal bottom-bar buttons.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/asset_edit.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/ds.dart';
import 'package:fix_it/hub.dart';
import 'package:fix_it/parts.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/screens.dart' show SopCaptureScreen;
import 'package:fix_it/shift.dart';

void main() {
  test('no old dialog style anywhere in the app code', () {
    final bad = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart') && !RegExp(r'[\\/]ds(_\w+)?\.dart$').hasMatch(f.path))) {
      final src = f.readAsStringSync();
      for (final pat in [RegExp(r'\bshowDialog\b'), RegExp(r'\bAlertDialog\b'), RegExp(r'\bSimpleDialog\b'), RegExp(r'\bshowCupertinoDialog\b'), RegExp(r'(?<![A-Za-z])Dialog\(')]) {
        if (pat.hasMatch(src)) bad.add('${f.path}: ${pat.pattern}');
      }
    }
    expect(bad, isEmpty);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load()]);
  });
  Future<BuildContext> host(WidgetTester t, Widget w) async {
    await t.binding.setSurfaceSize(const Size(412, 915));
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: Builder(builder: (c) { ctx = c; return w; })));
    await t.pump(const Duration(milliseconds: 500));
    return ctx;
  }

  testWidgets('confirm opens a MINI panel with the standard footer, not a dialog', (t) async {
    final c = await host(t, const Scaffold());
    confirm(c, 'Delete?', 'Body', 'Delete');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('panel_mini')), findsOneWidget);
    expect(find.byKey(const Key('panel_footer')), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('Link machine opens a FULL panel styled like Add manuals', (t) async {
    final c = await host(t, const Scaffold());
    pickAssets(c, {}, title: 'Link machines');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('panel_full')), findsOneWidget);
    expect(find.byKey(const Key('panel_list')), findsOneWidget);
    expect(find.byKey(const Key('picker_search')), findsOneWidget);
    expect(find.byType(ListCard), findsWidgets);
    expect(find.byKey(const Key('panel_footer')), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
  });

  testWidgets('item-page bottom bars: two buttons, identical size', (t) async {
    for (final w in <Widget>[JobScreen(job: jobs.first), PartScreen(part: PartsStore.i.parts.first), AssetScreen(asset: assets.first)]) {
      await host(t, w);
      final bar = find.byKey(const Key('bottom_actions'));
      expect(bar, findsOneWidget);
      final cells = find.descendant(of: bar, matching: find.byType(SizedBox)).evaluate().where((e) => (e.widget as SizedBox).height == 52).map((e) => t.getSize(find.byWidget(e.widget))).toList();
      expect(cells.length, 2);
      expect(cells[0], cells[1], reason: '$w buttons must match');
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('container headers: only a plain + (left of) the ⋯ on asset, job, part and SOP pages', (t) async {
    for (final w in <Widget>[AssetScreen(asset: assets[1]), JobScreen(job: jobs.first), PartScreen(part: PartsStore.i.parts.first), const SopCaptureScreen()]) {
      await host(t, w);
      for (final e in find.byType(ContainerMenu).evaluate()) {
        final menu = t.getRect(find.byWidget(e.widget));
        final row = find.ancestor(of: find.byWidget(e.widget), matching: find.byType(Row)).first;
        expect(find.descendant(of: row, matching: find.text('Add')), findsNothing, reason: '$w: no text pills in headers');
        final plus = find.descendant(of: row, matching: find.byIcon(Icons.add));
        for (final p in plus.evaluate()) {
          final r = t.getRect(find.byWidget(p.widget));
          expect(r.right <= menu.left + 1 && menu.left - r.right < 16, isTrue, reason: '+ sits immediately left of ⋯');
        }
        final buttons = find.descendant(of: row, matching: find.byWidgetPredicate((w) => w is TextButton || w is FilledButton || w is OutlinedButton || w is ElevatedButton || (w is IconButton && w.icon is Icon && (w.icon as Icon).icon != Icons.add && (w.icon as Icon).icon != Icons.more_horiz)));
        expect(buttons, findsNothing, reason: '$w: header holds only + and ⋯');
      }
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('one machine picker: single and multi share layout, CURRENT SELECTION, group labels', (t) async {
    final c = await host(t, const Scaffold());
    // single, nothing selected: no "No machine" row, footer says continue without machine
    pickMachine(c, title: 'New job · which machine?');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('pick_none')), findsNothing);
    expect(find.text('Continue without machine'), findsOneWidget);
    expect(find.byKey(const Key('current_selection')), findsNothing);
    await t.enterText(find.descendant(of: find.byKey(const Key('picker_search')), matching: find.byType(TextField)), 'DEMO-C2W1');
    await t.pump();
    await t.tap(find.byKey(const Key('pick_DEMO-C2W1')));
    await t.pump();
    expect(find.byKey(const Key('current_selection')), findsOneWidget);
    expect(find.text('Wash station #1 · Cell 2'), findsOneWidget, reason: 'chip shows the parent group');
    expect(find.textContaining('Use Wash station #1 · Cell 2'), findsOneWidget);
    Navigator.pop(c);
    await t.pumpAndSettle();
    // multi with same-named machines from different cells
    final ids = {'DEMO-A105', 'DEMO-C2W1', 'DEMO-C3W1'};
    pickAssets(c, ids, title: 'Link machines');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('current_selection')), findsOneWidget);
    expect(find.byKey(const Key('count_Current selection')), findsOneWidget);
    expect((t.widget(find.byKey(const Key('count_Current selection'))) as Text).data, '3');
    final labels = [for (final id in ids) machineLabel(id)];
    expect(labels.toSet().length, 3, reason: 'no ambiguous duplicates');
    for (final l in labels) { expect(find.text(l), findsOneWidget); }
  });
}
