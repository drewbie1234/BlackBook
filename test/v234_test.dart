import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/safety.dart';
import 'package:fix_it/sop_screens.dart';
import 'package:fix_it/export_docs.dart';
import 'package:fix_it/share_bundle.dart';

void main() {
  setUp(() { SharedPreferences.setMockInitialValues({}); SafetyStore.i..persist = false..fromJson({}); });

  test('old text fields migrate to structured safety; nothing lost', () {
    final s = StepSafety.fromLegacy('Gloves, glasses, cut sleeves', 'Main isolator Q1, air valve V3 (DEMO)', '10 Nm (8.8, indicative) cross');
    expect(s.ppe, ['gloves', 'glasses', 'x:cut sleeves']);
    expect(s.loto, ['Main isolator Q1', 'air valve V3 (DEMO)']);
    expect(s.torque!.nm, 10);
    expect(s.torque!.pattern, 'Cross');
    expect(s.torque!.note, contains('8.8'));
    final m = {'t': 'x', 'ppe': 'Gloves', 'loto': '', 'tq': ''};
    expect(sopSafety(m).ppe, ['gloves']);
    final v = sopSafety(m)..loto.add('Q1')..torque = Torque(nm: 25, bolts: 4);
    setSopSafety(m, v);
    expect(m['loto'], 'Q1'); expect(m['tq'], contains('25 Nm'));
    expect(sopSafety(m).toJson(), v.plan().toJson());
  });

  test('SOP → job keeps description, PPE, LOTO and torque (were dropped)', () {
    final st = Map<String, String>.of(sopSteps.first);
    final j = jobStepFromSop(st);
    expect(j.text, contains('Isolate main isolator'));
    expect(j.safety.ppe, containsAll(['gloves', 'glasses']));
    expect(j.safety.loto, isNotEmpty);
    final st4 = jobStepFromSop(Map.of(sopSteps[3]));
    expect(st4.safety.torque!.nm, 10);
  });

  test('job step safety round-trips through a bundle; job export lists torque actuals', () async {
    final s = JobStep('Fit', safety: StepSafety(ppe: ['gloves'], loto: ['Q1'], torque: Torque(nm: 25, bolts: 2), actual: [25, 24.5], lotoDone: ['Q1']), done: true);
    final job = Job('J-SAF', 'DEMO-A101', 'Safety job', '—', '', [s]);
    final b = await buildBundle(ShareTarget('job', 'J', jobs: [job]));
    final js = (b.jobs.single['steps'] as List).single as Map;
    final back = StepSafety.fromJson(js['safety']);
    expect(back.actual, [25, 24.5]); expect(back.ticked, isTrue); expect(js['done'], true);
    final d = await jobExport(job);
    final text = jsonEncode([for (final t in d.tables) for (final r in t.rows) for (final c in r) c.text, for (final x in d.sections) x.$2]);
    expect(text, contains('Actual: 25, 24.5 Nm'));
    expect(text, contains('Isolation: Q1'));
  });

  testWidgets('PPE picker: multi-select with symbols and a custom item; new steps start blank', (t) async {
    final s = StepSafety();
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) => SafetyRow(s, changed: () {})))));
    expect(find.byKey(const Key('safety_copy_prev')), findsNothing);
    await t.tap(find.byKey(const Key('safety_ppe'))); await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('ppe_gloves'))); await t.tap(find.byKey(const Key('ppe_ears'))); await t.pump();
    expect(find.text('2 picked'), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const Key('ppe_custom')), 200, scrollable: find.descendant(of: find.byKey(const Key('ppe_panel')), matching: find.byType(Scrollable)).first);
    await t.tap(find.byKey(const Key('ppe_custom'))); await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('ppe_custom_name')), 'Cut sleeves');
    await t.tap(find.byKey(const Key('ppe_icon_3'))); await t.pump();
    await t.tap(find.byKey(const Key('ppe_custom_ok'))); await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('safety_ok'))); await t.pumpAndSettle();
    expect(s.ppe.length, 3);
    expect(SafetyStore.i.recents.first, isNotEmpty);
    expect(ppeItem(s.ppe.last).icon, kPpeIcons[3]);
  });

  testWidgets('torque by tapping: chips set Nm, bolts, pattern; actual recorded', (t) async {
    final s = StepSafety();
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) => SafetyRow(s, changed: () {})))));
    await t.tap(find.byKey(const Key('safety_tq'))); await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('tq_nm_50'))); await t.pump();
    await t.ensureVisible(find.byKey(const Key('tq_bolts_6'))); await t.tap(find.byKey(const Key('tq_bolts_6'))); await t.pump();
    await t.ensureVisible(find.byKey(const Key('tq_pat_Cross'))); await t.tap(find.byKey(const Key('tq_pat_Cross'))); await t.pump();
    await t.tap(find.byKey(const Key('safety_ok'))); await t.pumpAndSettle();
    expect([s.torque!.nm, s.torque!.bolts, s.torque!.pattern], [50, 6, 'Cross']);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: TorqueActuals(s, changed: () {}))));
    await t.tap(find.byKey(const Key('tq_bolt_0'))); await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('act_spec'))); await t.pumpAndSettle();
    expect(s.actual.first, 50);
  });

  testWidgets('run mode: summary first, LOTO ticks gate Next and survive Previous, title says Step', (t) async {
    final sop = Sop('Run test', steps: [
      {'t': 'Isolate', 'd': 'Lock it', 'ppe': 'Gloves', 'loto': 'Q1, V3', 'tq': ''},
      {'t': 'Fit', 'd': '', 'ppe': '', 'loto': '', 'tq': '25 Nm'},
    ]);
    await t.pumpWidget(MaterialApp(home: SopGuidedScreen(sop: sop, machine: 'DEMO-A101')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('run_summary')), findsOneWidget);
    expect(find.text('Q1'), findsOneWidget);
    await t.tap(find.byKey(const Key('run_next'))); await t.pumpAndSettle();
    expect(find.text('Step 1/2'), findsOneWidget);
    FilledButton? btn() => t.widgetList<FilledButton>(find.descendant(of: find.byKey(const Key('run_next')), matching: find.byType(FilledButton))).firstOrNull;
    bool enabled() => btn()?.onPressed != null || t.widget<ButtonStyleButton>(find.descendant(of: find.byKey(const Key('run_next')), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)).first).onPressed != null;
    expect(enabled(), isFalse, reason: 'LOTO not ticked');
    await t.tap(find.byKey(const Key('run_loto_Q1'))); await t.pump();
    await t.tap(find.byKey(const Key('run_prev'))); await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('run_next'))); await t.pumpAndSettle();
    final q1 = t.widget<CheckboxListTile>(find.byKey(const Key('run_loto_Q1')));
    expect(q1.value, isTrue, reason: 'tick kept after going back');
    await t.tap(find.byKey(const Key('run_loto_V3'))); await t.pump();
    expect(enabled(), isTrue);
  });
}
