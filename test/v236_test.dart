// v2.36: one Jobs feature. SOPs migrate to jobs, Repeat, Run, 6-tab bar, Team rename.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/jobs.dart';
import 'package:fix_it/job_run.dart';
import 'package:fix_it/main.dart';
import 'package:fix_it/sop_migrate.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('every SOP becomes a Not started job with steps and machines; titles tombstoned', () {
    sops['Mig SOP'] = Sop('Mig SOP', steps: [sopStep('Isolate', 'LOTO'), sopStep('Swap')]);
    sopLinks['Mig SOP'] = {'DEMO-A101'};
    final n = jobs.length;
    migrateSopsToJobs();
    final j = jobs.firstWhere((j) => j.title == 'Mig SOP');
    expect(jobs.length, greaterThan(n));
    expect(j.status, 'new');
    expect(j.steps.length, 2);
    expect(j.machines, contains('DEMO-A101'));
    expect(sops, isEmpty);
    expect(deletedSops, contains('Mig SOP'));
    expect(sopsMigrated, isTrue);
    final c = jobs.length;
    migrateSopsToJobs();
    expect(jobs.length, c, reason: 'running it again adds nothing');
  });

  test('Repeat this job: fresh copy, nothing ticked, Not started', () {
    final src = Job('J-R1', 'DEMO-A101', 'Belt', '—', '01/10/2026', [JobStep('a')..done = true, JobStep('b')..done = true], status: 'done');
    final r = repeatJob(src);
    expect(r.id, isNot(src.id));
    expect(r.status, 'new');
    expect(r.steps.map((s) => s.text), ['a', 'b']);
    expect(r.steps.every((s) => !s.done), isTrue);
    expect(jobStatusLabel['new'], 'Not started');
  });

  testWidgets('Run mode opens from any job', (t) async {
    final j = Job('J-R2', 'DEMO-A101', 'Run me', '—', '01/10/2026', [JobStep('one')], status: 'new');
    await t.pumpWidget(MaterialApp(home: JobRunScreen(job: j)));
    await t.pumpAndSettle();
    expect(find.text('Run me'), findsWidgets);
  });

  testWidgets('7-tab bar: Home, Assets, Jobs, Parts, Team, Arcade, Ref; no SOP wording', (t) async {
    t.view.physicalSize = const Size(1080, 2400); t.view.devicePixelRatio = 1; addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: Shell()));
    await t.pumpAndSettle();
    for (final l in ['Home', 'Assets', 'Jobs', 'Parts', 'Team', 'Arcade', 'Ref']) { expect(find.text(l), findsWidgets); }
    expect(find.text('SOPs'), findsNothing);
    expect(find.text('Crew'), findsNothing);
    expect(find.byKey(const Key('hub_shift')), findsOneWidget);
    expect(find.byKey(const Key('hub_reference')), findsOneWidget);
  });
}
