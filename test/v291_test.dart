// v2.9.1: SOP edit-step parts, job step photo enlarge, asset/group duplicate, step docs open, editable asset tag,
// and the photo audit (every picture goes through the shared PhotoThumb unless deliberately excluded).
import 'dart:io';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/add_content.dart';
import 'package:fix_it/asset_edit.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/ds.dart' show snack;
import 'package:fix_it/jobs.dart';
import 'package:fix_it/parts.dart';
import 'package:fix_it/sop_screens.dart';
import 'package:fix_it/tree.dart';

Future<BuildContext> host(WidgetTester t, Widget w) async {
  await t.binding.setSurfaceSize(const Size(412, 915));
  late BuildContext ctx;
  await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: Builder(builder: (c) { ctx = c; return w; })));
  await t.pump(const Duration(milliseconds: 300));
  return ctx;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await TreeStore.i.load();
    await DocStore.i.load();
  });

  testWidgets('SOP Edit step: add a part with the standard picker, change its qty, remove one', (t) async {
    final p1 = PartsStore.i.parts[0], p2 = PartsStore.i.parts[1];
    final st = sopStep('Fit bearing');
    setSopStepParts(st, {p2.id: 1});
    final c = await host(t, const Scaffold());
    Map<String, String>? out;
    editSopStep(c, st).then((v) => out = v);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('sop_step_parts')), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('sop_step_part_add')));
    await t.tap(find.byKey(const Key('sop_step_part_add')));
    await t.pumpAndSettle();
    await t.tap(find.text(p1.desc).last);
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(Key('sop_step_part_${p1.id}')));
    await t.tap(find.byKey(Key('sop_step_part_${p1.id}')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('part_qty_plus')));
    await t.tap(find.byKey(const Key('part_qty_plus')));
    await t.tap(find.byKey(const Key('part_qty_plus')));
    await t.pump();
    await t.tap(find.byKey(const Key('part_quick_done')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(Key('sop_step_part_rm_${p2.id}')));
    await t.tap(find.byKey(Key('sop_step_part_rm_${p2.id}')));
    await t.pump();
    await t.ensureVisible(find.byKey(const Key('sop_step_save')));
    await t.tap(find.byKey(const Key('sop_step_save')));
    await t.pumpAndSettle();
    expect(sopStepParts(out!), {p1.id: 3});
  });

  testWidgets('snack() shows a message (regression: v2.9 snack called itself forever)', (t) async {
    final c = await host(t, const Scaffold());
    snack(c, 'Saved');
    await t.pump();
    expect(find.text('Saved'), findsOneWidget);
  });

  testWidgets('job step photos enlarge in place (no fixed-height strip)', (t) async {
    final bytes = await t.runAsync(() async => (await rootBundle.load('assets/demo/robot_arm.jpg')).buffer.asUint8List());
    final j = Job('J-T91', '', 'T', '', '01/01/2026', [JobStep('Do it', photos: [Photo(bytes: bytes)])]);
    await host(t, Scaffold(body: ListView(children: [StepTile(job: j, index: 0, onChanged: () {})])));
    await t.tap(find.byKey(const Key('thumb_0')));
    await t.pump(kDoubleTapTimeout + const Duration(milliseconds: 50));
    await t.pumpAndSettle();
    final sz = t.getSize(find.byKey(const Key('thumb_expanded_0')));
    expect(sz.width, greaterThan(250));
    expect(sz.height, greaterThan(180), reason: 'not squashed into a 62 px strip');
  });

  test('duplicate asset copies fields, Information and links into the same group; group duplicate copies assets', () {
    final a = assets.firstWhere((a) => a.id == 'DEMO-A101');
    hubFor(a.id).info.add(ContentItem(ContentKind.text, text: 'note X'));
    final part = PartsStore.i.parts.first..assetIds.add(a.id);
    final b = duplicateAsset(a, '${a.name} (copy)');
    expect(b.id, isNot(a.id));
    expect([b.make, b.control, b.model, b.serial, b.tag], [a.make, a.control, a.model, a.serial, a.tag]);
    expect(TreeStore.i.assetGroup[b.id], TreeStore.i.assetGroup[a.id]);
    expect(hubFor(b.id).info.map((i) => i.text), contains('note X'));
    expect(identical(hubFor(b.id).info, hubFor(a.id).info), isFalse);
    expect(sopLinks['Grinding wheel change'], contains(b.id));
    expect(part.assetIds, contains(b.id));
    final g = TreeStore.i.groups.firstWhere((g) => g.id == 'g_c1');
    final before = TreeStore.i.allAssets(g.id).length + TreeStore.i.assetsIn(g.id).length;
    final n = duplicateGroup(g, 'Cell 1 (copy)');
    expect(n.parent, g.parent);
    expect(TreeStore.i.allAssets(n.id).length + TreeStore.i.assetsIn(n.id).length, before);
  });

  testWidgets('duplicate from the asset ⋯ menu opens a MINI rename prefilled "Name (copy)"', (t) async {
    final a = assets.firstWhere((a) => a.id == 'DEMO-A102');
    await host(t, Scaffold(body: Center(child: Builder(builder: (x) => assetMenu(x, a)))));
    await t.tap(find.byKey(Key('asset_menu_${a.id}')));
    await t.pumpAndSettle();
    final dup = find.byKey(const Key('opt_duplicate'));
    await t.scrollUntilVisible(dup, 100, scrollable: find.descendant(of: find.byKey(const Key('options_panel')), matching: find.byType(Scrollable)).first);
    await t.ensureVisible(dup);
    await t.pumpAndSettle();
    await t.tap(dup);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('panel_mini')), findsOneWidget);
    expect(find.text('${a.name} (copy)'), findsOneWidget);
    final n = assets.length;
    await t.tap(find.text('Duplicate').last);
    await t.pumpAndSettle();
    expect(assets.length, n + 1);
    expect(assets.last.name, '${a.name} (copy)');
  });

  testWidgets('doc chips on SOP steps and job steps open the document (pdfx viewer for PDFs)', (t) async {
    final ref = DocStore.i.docs.firstWhere((d) => d.isPdf).title;
    DocViewerScreen.testStub = true;
    await host(t, Scaffold(body: StepMediaStrip([ContentItem(ContentKind.doc, ref: ref)])));
    await t.tap(find.byKey(Key('doc_chip_$ref')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byType(DocViewerScreen), findsOneWidget);

    await host(t, Scaffold(body: mediaChips(JobStep('x', docs: [ref]))));
    await t.tap(find.byKey(Key('doc_chip_$ref')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byType(DocViewerScreen), findsOneWidget);

  });

  test('asset ID/tag is editable, clearable and persists; the internal id is unchanged', () {
    final a = assets.firstWhere((a) => a.id == 'DEMO-A103');
    expect(a.tag, 'DEMO-A103');
    a.tag = '';
    TreeStore.i.editAsset(a);
    a.tag = 'X';
    a.apply(TreeStore.i.edits[a.id]!);
    expect(a.tag, '');
    expect(a.id, 'DEMO-A103');
  });

  test('UI shows a.tag, never the raw internal id, as the asset ID line', () {
    for (final f in ['lib/hub.dart', 'lib/asset_edit.dart', 'lib/global_search.dart', 'lib/parts.dart', 'lib/tree.dart']) {
      final s = File(f).readAsStringSync();
      expect(RegExp(r"Text\(a\.id\)|'\$\{a\.(area|make)\} · \$\{a\.id\}'|\[a\.id, a\.control").hasMatch(s), isFalse, reason: f);
    }
  });

  // Every on-screen picture goes through the shared PhotoThumb (or ClipThumb for video). Raw Image widgets are only
  // allowed in the places listed here, each with the reason. A new raw Image anywhere else fails this test.
  test('photo audit: no picture rendered outside the shared photo widget (except listed exclusions)', () {
    const allowed = {
      'lib/tournament.dart': 'v2.33 match photo proof (a small score photo from the tournament record, not a work photo)',
      'lib/crew.dart': 'v2.33.3 team badge photo (a 192 px team logo from the team log, not a work photo)',
      'lib/emu_screen.dart': 'Arcade screenshot/test frame in place of the game Texture (not a photo)',
      'lib/photos.dart': 'PhotoThumb itself, the full-screen viewer page + filmstrip, markup editor canvas, camera preview, demo picker grid',
      'lib/ds.dart': 'thumbOr: list-row icons (tapping the row opens the item)',
      'lib/ds_hero.dart': 'hero background cover (decorative) and the legacy thumb fallback',
      'lib/video.dart': 'ClipThumb poster (shared video tile with the same tap rules)',
      'lib/gallery.dart': 'gallery selection grid (tap selects / opens the source item)',
      'lib/tree.dart': 'group box cover (card background) and picker list rows',
      'lib/docs.dart': 'document crop / page preview',
      'lib/ocr.dart': 'OCR crop preview',
      'lib/quick_photo.dart': 'Multiple-capture strip (tap = that photo\'s comment, long-press = remove)',
      'lib/app_camera.dart': 'In-app camera strip and name panel (tap = name / note, live capture thumbnails)',
      'lib/scan_pdf.dart': 'Create-PDF page editor and page strip',
    };
    final raw = RegExp(r'(?<![A-Za-z.])(Image\(|Image\.(memory|asset|file|network)\(|DecorationImage\()');
    final bad = <String>[];
    for (final f in Directory('lib').listSync().whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final name = f.path.replaceAll('\\', '/');
      if (allowed.containsKey(name)) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (raw.hasMatch(lines[i]) && !lines[i].contains('ResizeImage(')) bad.add('$name:${i + 1}');
      }
    }
    expect(bad, isEmpty, reason: 'use PhotoThumb (or add a justified exclusion): $bad');
  });
}
