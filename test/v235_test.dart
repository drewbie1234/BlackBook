import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/safety.dart';
import 'package:fix_it/jobs.dart';
import 'package:fix_it/parts.dart';
import 'package:fix_it/store.dart';
import 'package:fix_it/sop_screens.dart';
import 'package:fix_it/export_docs.dart';
import 'package:fix_it/asset_edit.dart';
import 'package:fix_it/me.dart' show TrashScreen;

Future<void> big(WidgetTester t) async {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Future<void> tapOk(WidgetTester t) async { await t.tap(find.byKey(const Key('safety_ok'))); await t.pumpAndSettle(); }

void main() {
  setUp(() { SharedPreferences.setMockInitialValues({}); SafetyStore.i..persist = false..fromJson({}); });

  test('dates: real dd/mm/yyyy only; job numbers never reused after a delete', () {
    expect(parseDay('31/02/2026'), isNull);
    expect(parseDay('14/10/2026'), DateTime(2026, 10, 14));
    expect(dayText(DateTime(2026, 3, 4)), '04/03/2026');
    final id = nextJobId();
    final j = Job(id, 'DEMO-A101', 'x', '—', '14/10/2026', [], status: 'open');
    jobs.insert(0, j);
    jobs.remove(j);
    Trash.i.add(TrashItem(DateTime.now(), job: j));
    expect(nextJobId(), isNot(id));
    Trash.i.remove(j == Trash.i.items.first.job ? Trash.i.items.first : Trash.i.items.last);
  });

  test('status, stock and Recently deleted survive save/restore; old jobs load as done', () async {
    final j = Job('J-9001', 'DEMO-A101', 'Status test', '—', '14/10/2026', [JobStep('a')], status: 'waiting');
    jobs.insert(0, j);
    final p = PartsStore.i.parts.first..stock = 1..minStock = 2;
    final gone = Job('J-9002', 'DEMO-A101', 'Binned', '—', '14/10/2026', []);
    Trash.i.add(TrashItem(DateTime.now(), job: gone));
    final snap = await AppDb.i.snapshot();
    (snap['jobs'] as List).add({'id': 'J-0001', 'title': 'legacy', 'steps': []});
    AppDb.i.restore(snap);
    expect(jobs.firstWhere((x) => x.id == 'J-9001').status, 'waiting');
    expect(jobs.firstWhere((x) => x.id == 'J-0001').status, 'done');
    expect(PartsStore.i.parts.firstWhere((x) => x.id == p.id).needsReorder, isTrue);
    expect(Trash.i.items.any((t) => t.job?.id == 'J-9002'), isTrue);
    jobs.removeWhere((x) => x.id == 'J-9001' || x.id == 'J-0001');
    Trash.i.items.clear();
    PartsStore.i.parts.firstWhere((x) => x.id == p.id)..stock = null..minStock = null;
  });

  test('repeat job copies steps, safety plan and parts but not ticks; jobs list export', () async {
    final src = Job('J-9003', 'DEMO-A101', 'Belt', '—', '01/10/2026', [JobStep('Fit belt', parts: {'P001': 2}, safety: StepSafety(loto: ['Q1'], lotoDone: ['Q1']), done: true)]);
    final n = repeatJob(src);
    expect(n.status, 'new'); // v2.36: a repeat starts as Not started
    expect(n.steps.single.parts, {'P001': 2});
    expect(n.steps.single.safety.loto, ['Q1']);
    expect(n.steps.single.safety.lotoDone, isEmpty);
    expect(n.steps.single.done, isFalse);
    final d = await jobsExport('Jobs', [n]);
    expect(d.tables.single.rows.single.map((c) => c.text), contains('Belt')); // v2.36.2: status no longer shown on lists/cards
    jobs.remove(n);
  });

  testWidgets('Jobs list: no status filters/tags; long-press selects, options in ⋯ with Run and Repeat', (t) async {
    await big(t);
    await t.pumpWidget(const MaterialApp(home: JobsScreen()));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('jobf_open')), findsNothing);
    expect(find.byKey(const Key('jobf_waiting')), findsNothing);
    expect(find.byKey(const Key('jobf_new')), findsNothing);
    expect(find.byKey(const Key('job_tag_status_J-0147')), findsNothing);
    expect(find.byKey(const Key('jobf_week')), findsOneWidget);
    await t.longPress(find.byKey(const Key('job_row_J-0146'))); await t.pumpAndSettle();
    // v2.39: long-press starts multi-select; the single-job options stay one tap away in ⋯
    expect(find.byKey(const Key('selection_bar')), findsOneWidget);
    await t.tap(find.byKey(const Key('sel_more'))); await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('sel_opt_options'))); await t.pumpAndSettle();
    expect(find.byKey(const Key('options_panel')), findsOneWidget);
    expect(find.byKey(const Key('opt_run')), findsOneWidget);
    expect(find.byKey(const Key('opt_repeat')), findsOneWidget);
    expect(find.byKey(const Key('opt_done')), findsNothing);
  });

  testWidgets('edit job: a mistyped date is flagged, not silently dropped', (t) async {
    await big(t);
    final j = Job('J-9004', 'DEMO-A101', 'Date', '—', '01/10/2026', [JobStep('')], status: 'open');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (x) => TextButton(onPressed: () => editJob(x, j), child: const Text('go'))))));
    await t.tap(find.text('go')); await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('job_Date')), '31/02/2026');
    await t.tap(find.byKey(const Key('panel_ok'))); await t.pumpAndSettle();
    expect(find.textContaining('Not a real date'), findsOneWidget);
    await t.enterText(find.byKey(const Key('job_Date')), '2/3/2026');
    await t.tap(find.byKey(const Key('panel_ok'))); await t.pumpAndSettle();
    expect(j.date, '02/03/2026');
  });

  testWidgets('job page: Repeat in the bottom bar; ⋯ has Run and Repeat, no status', (t) async {
    await big(t);
    final j = Job('J-9005', 'DEMO-A101', 'Finish', '—', '01/10/2026', [JobStep('x')], status: 'open');
    jobs.insert(0, j);
    await t.pumpWidget(MaterialApp(home: JobScreen(job: j)));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('job_finish')), findsNothing);
    expect(find.byKey(const Key('job_repeat')), findsOneWidget);
    await t.tap(find.byKey(const Key('job_menu'))); await t.pumpAndSettle();
    expect(find.byKey(const Key('opt_repeat')), findsOneWidget);
    expect(find.byKey(const Key('opt_run')), findsOneWidget);
    expect(find.byKey(const Key('opt_done')), findsNothing);
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    jobs.remove(j);
  });

  testWidgets('Safety & torque on a NEW job step (Add step → step screen row)', (t) async {
    await big(t);
    final j = Job('J-9006', 'DEMO-A101', 'New step', '—', '01/10/2026', [], status: 'open');
    jobs.insert(0, j);
    await t.pumpWidget(MaterialApp(home: JobScreen(job: j)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('add_step')).last); await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('safety_ppe')));
    await t.tap(find.byKey(const Key('safety_ppe'))); await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('ppe_gloves'))); await t.pump();
    await tapOk(t);
    expect(j.steps.single.safety.ppe, ['gloves']);
    jobs.remove(j);
  });

  testWidgets('Safety & torque on an EXISTING job step via Add to step', (t) async {
    await big(t);
    final j = Job('J-9007', 'DEMO-A101', 'Existing', '—', '01/10/2026', [JobStep('Fit cover')], status: 'open');
    jobs.insert(0, j);
    await t.pumpWidget(MaterialApp(home: JobScreen(job: j)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('add_to step 1'))); await t.pumpAndSettle();
    expect(find.byKey(const Key('add_safety_grid')), findsOneWidget);
    await t.tap(find.byKey(const Key('add_opt_Torque'))); await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('tq_plus'))); await t.pump();
    await tapOk(t);
    expect(j.steps.single.safety.torque, isNotNull);
    expect(find.byKey(const Key('step0_badges')), findsOneWidget);
    await t.tap(find.byKey(const Key('add_to step 1'))); await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('add_opt_LOTO'))); await t.pumpAndSettle();
    final sug = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('loto_add_')).first;
    await t.ensureVisible(sug);
    await t.tap(sug); await t.pump();
    await tapOk(t);
    expect(j.steps.single.safety.loto, isNotEmpty);
    jobs.remove(j);
  });

  testWidgets('Safety & torque on a NEW SOP step (editor row)', (t) async {
    await big(t);
    Map<String, String>? out;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (x) => TextButton(onPressed: () async => out = await editSopStep(x, sopStep(''), isNew: true), child: const Text('go'))))));
    await t.tap(find.text('go')); await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('sop_step_t')), 'Isolate');
    await t.tap(find.byKey(const Key('safety_de'))); await t.pumpAndSettle();
    await tapOk(t);
    await t.ensureVisible(find.byKey(const Key('sop_step_save')));
    await t.tap(find.byKey(const Key('sop_step_save'))); await t.pumpAndSettle();
    expect(out, isNotNull);
    expect(sopSafety(out!).de, isNotEmpty);
  });

  testWidgets('Safety & torque on an EXISTING SOP step via Add to step (v2.36: SOP screens retired)', skip: true, (t) async {
    await big(t);
    final title = allSopTitles().firstWhere((x) => sopFor(x).steps.isNotEmpty);
    final st = sopFor(title).steps.first;
    final before = sopSafety(st).ppe.contains('hivis');
    await t.pumpWidget(MaterialApp(home: SopCaptureScreen(title: title)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('sop_step_add_0'))); await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('add_opt_PPE'))); await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byKey(const Key('ppe_hivis')), 100, scrollable: find.descendant(of: find.byKey(const Key('ppe_panel')), matching: find.byType(Scrollable)).first);
    await t.tap(find.byKey(const Key('ppe_hivis'))); await t.pump();
    await tapOk(t);
    expect(sopSafety(sopFor(title).steps.first).ppe.contains('hivis'), !before);
    expect(find.byKey(const Key('sop_step_badges_0')), findsOneWidget);
  });

  testWidgets('parts: needs-reorder chip, long-press quick panel, delete offers to remove from SOP steps, restore', (t) async {
    await big(t);
    final p = PartsStore.i.parts.firstWhere((p) => sopStepsUsingPart(p.id) > 0, orElse: () => PartsStore.i.parts.first);
    p..stock = 0..minStock = 2;
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: PartsTab())));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('partf_reorder'))); await t.pumpAndSettle();
    expect(find.byKey(Key('part_${p.id}')), findsOneWidget);
    expect(find.byKey(Key('part_tag_reorder_${p.id}')), findsOneWidget);
    await t.longPress(find.byKey(Key('part_${p.id}'))); await t.pumpAndSettle();
    expect(find.byKey(const Key('selection_bar')), findsOneWidget); // v2.39 multi-select; quick actions are in ⋯
    await t.tap(find.byKey(const Key('sel_more'))); await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('sel_opt_quick'))); await t.pumpAndSettle();
    expect(find.byKey(const Key('pq_job')), findsOneWidget);
    expect(find.byKey(const Key('pq_rs')), findsOneWidget);
    await t.tapAt(const Offset(10, 10)); await t.pumpAndSettle();
    final used = sopStepsUsingPart(p.id);
    await t.tap(find.byKey(Key('card_menu_${p.id}'))); await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byKey(const Key('opt_delete')), 100, scrollable: find.descendant(of: find.byKey(const Key('options_panel')), matching: find.byType(Scrollable)).first);
    await t.tap(find.byKey(const Key('opt_delete'))); await t.pumpAndSettle();
    if (used > 0) {
      await t.tap(find.byKey(const Key('opt_unlink'))); await t.pumpAndSettle();
      expect(sopStepsUsingPart(p.id), 0);
    } else {
      await t.tap(find.text('Delete').last); await t.pumpAndSettle();
    }
    expect(PartsStore.i.parts.contains(p), isFalse);
    await t.pumpWidget(const MaterialApp(home: TrashScreen()));
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key('restore_${p.id}'))); await t.pumpAndSettle();
    expect(PartsStore.i.parts.contains(p), isTrue);
    p..stock = null..minStock = null;
  });

  testWidgets('asset ⋯ / long-press is a panel with Start job here, Repeat last job and Move', (t) async {
    await big(t);
    final a = assets.firstWhere((a) => jobs.any((j) => j.assetId == a.id));
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: Builder(builder: (x) => assetMenu(x, a))))));
    await t.tap(find.byKey(Key('asset_menu_${a.id}'))); await t.pumpAndSettle();
    expect(find.byKey(const Key('opt_job')), findsOneWidget);
    expect(find.byKey(const Key('opt_repeat')), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const Key('opt_move')), 100, scrollable: find.descendant(of: find.byKey(const Key('options_panel')), matching: find.byType(Scrollable)).first);
    expect(find.byKey(const Key('opt_move')), findsOneWidget);
  });
}
