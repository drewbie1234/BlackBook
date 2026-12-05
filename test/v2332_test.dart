import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/share_ui.dart';

Photo _p(int n, String l) => Photo(bytes: Uint8List.fromList(List.filled(n, 1)), label: l);
Job _job() => Job('J-X1', 'DEMO-A101', 'Two-step job', 'E1', '', [
      JobStep('First', photos: [_p(100, 'a'), _p(200, 'b')]),
      JobStep('Second', photos: [_p(300, 'c')]),
    ]);
Job _job2() => Job('J-X2', 'DEMO-A101', 'Other job', 'E2', '', [JobStep('Only', photos: [_p(50, 'd')])]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('crossed-out job drops its steps and their photos from the bundle', () async {
    final j1 = _job(), j2 = _job2();
    final o = ShareOpts()..skip.add(j1);
    final b = await buildBundle(ShareTarget('section', 'Jobs', jobs: [j1, j2]), opts: o);
    expect(b.jobs.map((j) => j['id']), ['J-X2']);
    expect(previewOf(b).counts['steps'], 1);
    expect(b.stats['Photos'], (1, 50));
    expect(b.mediaBytes, 50);
  });

  test('crossed-out step and single photo are left out; the rest stays', () async {
    final j = _job();
    final o = ShareOpts()..skip.addAll([j.steps[1], j.steps[0].photos[0]]);
    final b = await buildBundle(ShareTarget('job', 'J', jobs: [j]), opts: o);
    final steps = b.jobs.single['steps'] as List;
    expect(steps.length, 1);
    expect((steps.single['photos'] as List).length, 1);
    expect(b.stats['Photos'], (1, 200));
    // the full build lists every item so the sheet can show them crossed out
    final all = await buildBundle(ShareTarget('job', 'J', jobs: [j]));
    expect(all.items['steps']!.length, 2);
    expect(all.items['photos']!.length, 3);
    expect(all.items['photos']!.first.parent, same(j.steps[0]));
  });

  test('machine bug: one machine shared → the Machines list shows only it; linked machines are separate and named with their cell, no repeats', () async {
    final a = assets.firstWhere((a) => a.id == 'DEMO-A105');
    final b = await buildBundle(ShareTarget.ofAssets('asset', a.name, [a]));
    final p = previewOf(b);
    expect(p.counts['machines'], 1);
    expect(p.machines.length, 1, reason: 'was the machine plus every machine its SOPs and parts link to');
    expect(p.machines.single, startsWith('Wash station #1'));
    expect(p.linked.toSet().length, p.linked.length, reason: 'no duplicate names');
    expect(p.linked, isNot(contains(p.machines.single)));
  });

  test('dedupNames folds repeats', () {
    expect(dedupNames(['A', 'B', 'A']), ['A ×2', 'B']);
  });

  testWidgets('share sheet: tap the steps chip, untick a step; chips, list and hero update live', (t) async {
    t.view.physicalSize = const Size(1080, 2400); t.view.devicePixelRatio = 2.6;
    addTearDown(t.view.reset);
    final j = _job();
    await t.pumpWidget(MaterialApp(home: ShareSheetScreen(target: ShareTarget('job', 'J', jobs: [j]))));
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    expect(find.text('2 steps'), findsOneWidget);
    await t.tap(find.byKey(const Key('inc_steps')));
    await t.pumpAndSettle();
    expect(find.text('2 of 2 included'), findsOneWidget);
    await t.tap(find.byKey(const Key('pick_steps_1')));
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    expect(find.text('1 of 2 included'), findsOneWidget);
    final tile = t.widget<CheckboxListTile>(find.byKey(const Key('pick_steps_1')));
    expect(tile.value, isFalse);
    await t.tap(find.byKey(const Key('pick_done')));
    await t.pumpAndSettle();
    expect(find.text('1 of 2 steps'), findsOneWidget);
    // photos of the dropped step show as left out with their step
    await t.tap(find.byKey(const Key('inc_photos')));
    await t.pumpAndSettle();
    expect(find.text('2 of 3 included · 300 B'), findsOneWidget);
    expect(find.textContaining('left out with its step'), findsOneWidget);
    await t.tap(find.byKey(const Key('pick_none')));
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    expect(find.text('0 of 3 included'), findsOneWidget);
    await t.tap(find.byKey(const Key('pick_done')));
    await t.pumpAndSettle();
    expect(find.text('0 of 3 photos'), findsOneWidget);
  });
}
