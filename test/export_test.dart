// v2.8.1: SOP / job / parts exports build valid PDF, DOCX and XLSX (validated on the box with python-docx / openpyxl / LibreOffice).
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/export_docs.dart';
import 'package:fix_it/export_ui.dart';
import 'package:fix_it/parts.dart';
import 'package:fix_it/share_bundle.dart';
import 'package:fix_it/tree.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TreeStore.i.load();
    ShareIO.readAsset = (a) async { try { return (await rootBundle.load(a)).buffer.asUint8List(); } catch (_) { return null; } };
  });

  Future<ExportDoc> sop() async {
    final s = sopFor('Replace EDM ceramic guide');
    setSopStepParts(s.steps[2], {'P030': 1});
    setSopStepParts(s.steps[3], {'P031': 4});
    return sopExport(s, machines: sopLinks['Replace EDM ceramic guide'] ?? {'DEMO-A002'}, author: 'Engineer 1');
  }

  test('SOP export: header, numbered steps with thumbnails and parts, parts list, revision history', () async {
    final d = await sop();
    expect(d.header.map((h) => h.$1), ['Machine(s)', 'Group', 'Revision', 'Author', 'Date', 'Status']);
    final steps = d.tables.first;
    expect(steps.cols, ['No.', 'Step', 'Photo', 'Parts', 'Notes / warnings']);
    expect(steps.rows.length, 5);
    expect(steps.rows.where((r) => r[2].image != null).length, greaterThan(0), reason: 'photo thumbnails');
    expect(steps.rows[2][3].text, contains('1×'));
    expect(d.tables[1].heading, 'Parts list');
    expect(d.tables[1].rows.length, 2);
    expect(d.tables.last.heading, 'Revision history');
  });

  test('every format is a valid file (zip parts / PDF header) and samples are written for checking', () async {
    final out = Directory(Platform.environment['EXPORT_OUT'] ?? '/tmp/exp')..createSync(recursive: true);
    final docs = {
      'SOP_Replace_EDM_ceramic_guide': await sop(),
      'Job_J-0142': await jobExport(jobs.firstWhere((j) => j.id == 'J-0142'), author: 'Engineer 1'),
      'Parts_list_EDM': await partsExport('EDM spares', PartsStore.i.parts.take(8).toList(), qty: {for (final p in PartsStore.i.parts.take(8)) p.id: 2}),
    };
    for (final e in docs.entries) {
      for (final f in ['pdf', 'docx', 'xlsx']) {
        final b = await renderExport(e.value, f);
        File('${out.path}/${e.key}.$f').writeAsBytesSync(b);
        if (f == 'pdf') {
          expect(String.fromCharCodes(b.take(5)), '%PDF-');
        } else {
          final a = ZipDecoder().decodeBytes(b);
          expect(a.findFile('[Content_Types].xml'), isNotNull);
          expect(a.findFile(f == 'docx' ? 'word/document.xml' : 'xl/worksheets/sheet1.xml'), isNotNull);
        }
      }
    }
    final docx = ZipDecoder().decodeBytes(await renderExport(docs.values.first, 'docx'));
    expect(docx.files.where((f) => f.name.startsWith('word/media/')).length, greaterThan(0), reason: 'thumbnails embedded');
    expect(Uint8List, isNotNull);
  });

  test('Quick email presets: validation and saved list', () async {
    expect(validEmail('supervisor@site.co.uk'), isTrue);
    expect(validEmail('not an email'), isFalse);
    await EmailPresets.save(['a@b.co', 'c@d.org']);
    EmailPresets.value.value = [];
    await EmailPresets.load();
    expect(EmailPresets.value.value, ['a@b.co', 'c@d.org']);
  });

  test('SOP / job / project menus offer Quick email and PDF export; app code never sends mail itself', () {
    final src = {for (final f in ['lib/sop_screens.dart', 'lib/jobs.dart', 'lib/projects.dart', 'lib/parts.dart']) f: File(f).readAsStringSync()};
    for (final e in src.entries) { expect(e.value.contains('quickEmail('), isTrue, reason: e.key); expect(e.value.contains('Export PDF / Word / Excel') || e.value.contains('Export this list'), isTrue, reason: e.key); }
    final ui = File('lib/export_ui.dart').readAsStringSync();
    expect(ui.contains('ACTION_SEND') || ui.contains("invokeMethod('email'"), isTrue);
    expect(RegExp(r'smtp|mailer', caseSensitive: false).hasMatch(ui), isFalse);
  });
}
