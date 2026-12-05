// v2.3: modular backup/share/import scopes.
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/share_ui.dart';
import 'package:fix_it/ds.dart' show PrimaryButton;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/parts.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/shift.dart';
import 'package:fix_it/tree.dart';

Future<Bundle> rt(ShareTarget t) async => openBundle(sealBundle(await buildBundle(t), pin: '2468'), pin: '2468');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('manifest round-trips for every scope', () async {
    await TreeStore.i.load();
    expect(TreeStore.i.groups, isNotEmpty);
    final cases = <ShareTarget, (String, String)>{
      ShareTarget.full(): ('app', 'all'),
      for (final s in ['assets', 'jobs', 'sops', 'parts', 'docs', 'projects', 'vault', 'shift']) ShareTarget.section(s): ('section', s),
      ShareTarget.group(TreeStore.i.groups.first): ('group', 'assets'),
      ShareTarget.partCategory(PartsStore.i.parts.first.category): ('group', 'parts'),
      ShareTarget('job', 'j', jobs: [jobs.first]): ('item', 'jobs'),
      ShareTarget('part', 'p', parts: [PartsStore.i.parts.first]): ('item', 'parts'),
      ShareTarget('sop', 's', sops: [sopFor(allSopTitles().first)]): ('item', 'sops'),
      ShareTarget('asset', 'a', assets: [assets.first]): ('item', 'assets'),
      if (DocStore.i.docs.isNotEmpty) ShareTarget.doc(DocStore.i.docs.first): ('item', 'docs'),
      if (ProjectStore.i.projects.isNotEmpty) ShareTarget.project(ProjectStore.i.projects.first): ('item', 'projects'),
    };
    for (final e in cases.entries) {
      final b = await rt(e.key);
      expect((b.scope, b.section), e.value, reason: e.key.title);
      expect(b.legacy, isFalse);
      expect(b.manifest['appVersion'], appVersion);
      expect(b.manifest['device'], isNotEmpty);
      expect(DateTime.tryParse(b.manifest['created']), isNotNull);
      expect(b.badge, startsWith(e.value.$1.toUpperCase()));
    }
    final parts = await rt(ShareTarget.section('parts'));
    expect(parts.counts['parts'], PartsStore.i.parts.length);
    expect(parts.badge, 'SECTION · Parts · ${PartsStore.i.parts.length} items');
    expect((await rt(ShareTarget('sop', 's', sops: [sopFor(allSopTitles().first)]))).badge, 'ITEM · SOP');
  });

  test('legacy v2.x bundle (no manifest) is read as app / item by kind', () async {
    final full = await buildBundle(ShareTarget.full());
    full.json.remove('manifest');
    final b = openBundle(sealBundle(full, pin: '1111'), pin: '1111');
    expect(b.legacy, isTrue);
    expect(b.scope, 'app');
    expect(b.counts['jobs'], jobs.length);
    final j = await buildBundle(ShareTarget('job', 'j', jobs: [jobs.first]));
    j.json.remove('manifest');
    final bj = openBundle(sealBundle(j, pin: '1357'), pin: '1357');
    expect((bj.scope, bj.section), ('item', 'jobs'));
    final n = jobs.length;
    await applyBundle(bj);
    expect(jobs.length, n + 1, reason: 'legacy item imports as before (keep both)');
  });

  test('merge vs replace per scope', () async {
    // Section replace: Parts bundle replaces all parts.
    final before = PartsStore.i.parts.length;
    final sec = await rt(ShareTarget('section', 'two parts', parts: PartsStore.i.parts.take(2).toList(), scope: 'section', section: 'parts'));
    PartsStore.i.parts.add(PartRec('USR-P9', 'LOCAL-9', 'local only', '', '', '', 'Local'));
    await applyBundle(sec); // merge (default Keep both): nothing removed
    expect(PartsStore.i.parts.any((p) => p.id == 'USR-P9'), isTrue);
    expect(PartsStore.i.parts.length, greaterThanOrEqualTo(before + 1));
    expect(canReplace(sec), isTrue);
    await applyBundle(sec, replace: true);
    expect(PartsStore.i.parts.length, 2);
    expect(PartsStore.i.parts.any((p) => p.id == 'USR-P9'), isFalse);

    // Group (part category) replace: only that category is swapped.
    PartsStore.i.parts..add(PartRec('USR-A', 'A1', 'a', '', '', '', 'Belts'))..add(PartRec('USR-B', 'B1', 'b', '', '', '', 'Fuses'));
    final belts = await rt(ShareTarget.partCategory('Belts'));
    PartsStore.i.parts.add(PartRec('USR-A2', 'A2', 'a2', '', '', '', 'Belts'));
    await applyBundle(belts, replace: true);
    expect(PartsStore.i.parts.where((p) => p.category == 'Belts').map((p) => p.id), ['USR-A']);
    expect(PartsStore.i.parts.any((p) => p.id == 'USR-B'), isTrue);

    // Item: no replace-all, but merge works.
    final item = await rt(ShareTarget('job', 'j', jobs: [jobs.first]));
    expect(canReplace(item), isFalse);
    final n = jobs.length;
    await applyBundle(item);
    expect(jobs.length, n + 1);

    // Section replace for jobs.
    final js = await rt(ShareTarget('section', 'jobs', jobs: [jobs.first], scope: 'section', section: 'jobs'));
    await applyBundle(js, replace: true);
    expect(jobs.length, 1);

    // Projects section (non-full) now imports.
    if (ProjectStore.i.projects.isNotEmpty) {
      final pb = await rt(ShareTarget.section('projects'));
      final pn = ProjectStore.i.projects.length;
      await applyBundle(pb);
      expect(ProjectStore.i.projects.length, pn * 2);
      await applyBundle(pb, replace: true);
      expect(ProjectStore.i.projects.length, pn);
    }
    // Shift section restores the pattern.
    final sb = await rt(ShareTarget.section('shift'));
    expect(sb.json['shift'], isA<Map>());
    final name = ShiftStore.i.pattern?.name;
    await applyBundle(sb);
    expect(ShiftStore.i.pattern?.name, name);
  });

  test('wrong-section import is flagged', () async {
    final jb = await rt(ShareTarget.section('jobs'));
    expect(sectionMismatch(jb, 'parts'), contains('Jobs'));
    expect(sectionMismatch(jb, 'jobs'), isNull);
    expect(sectionMismatch(await rt(ShareTarget.full()), 'parts'), isNull, reason: 'app scope fits anywhere (full restore)');
    expect(jsonEncode(jb.counts), contains('jobs'));
    expect(Uint8List(0), isEmpty);
  });

  testWidgets('import screen shows the scope badge and warns on a wrong-section import', (t) async {
    final jb = await t.runAsync(() => rt(ShareTarget.section('jobs')));
    await t.pumpWidget(MaterialApp(home: PreviewScreen(bundle: jb!, here: 'parts')));
    await t.pump();
    expect(find.textContaining('SECTION · Jobs'), findsOneWidget);
    expect(find.text('Different section'), findsOneWidget);
    final btn = find.byKey(const Key('accept_share'));
    expect(t.widget<PrimaryButton>(btn).onPressed, isNull, reason: 'blocked until Import anyway');
    await t.tap(find.byKey(const Key('import_anyway')));
    await t.pump();
    expect(t.widget<PrimaryButton>(btn).onPressed, isNotNull);
    await t.pumpWidget(MaterialApp(home: PreviewScreen(bundle: jb, here: 'jobs')));
    await t.pump();
    expect(find.text('Different section'), findsNothing);
  });
}
