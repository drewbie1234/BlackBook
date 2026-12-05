// v2.9-clean: coverage for code that had none (strict zip writer, empty exports, project export, job export totals).
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/export_docs.dart';
import 'package:fix_it/tree.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async { SharedPreferences.setMockInitialValues({}); await TreeStore.i.load(); });

  test('zipStrict: every entry round-trips and local headers carry CRC/sizes (no data descriptor)', () {
    final files = {'a.txt': utf8.encode('hello'), 'dir/b.xml': utf8.encode('<x>${'é' * 500}</x>'), 'empty': <int>[]};
    final z = zipStrict(files);
    final a = ZipDecoder().decodeBytes(z);
    for (final e in files.entries) { expect(a.findFile(e.key)!.content, e.value, reason: e.key); }
    final flags = z[6] | (z[7] << 8);
    expect(flags & 0x08, 0, reason: 'bit 3 (data descriptor) must be clear for Word/LibreOffice');
    expect(flags & 0x800, 0x800, reason: 'UTF-8 names');
  });

  test('an SOP with no steps, parts or revisions still exports to all formats with empty-state text', () async {
    final s = Sop('Empty SOP');
    final d = await sopExport(s, machines: {});
    expect(d.tables.first.rows, isEmpty);
    expect(d.tables.first.empty, 'No steps');
    expect(d.header.firstWhere((h) => h.$1 == 'Machine(s)').$2, '—');
    for (final f in ['pdf', 'docx', 'xlsx']) { expect((await renderExport(d, f)).length, greaterThan(500), reason: f); }
  });

  test('job export totals parts across steps and ignores project item links', () async {
    final j = Job('J-T1', '', 'Test', '', '01/01/2026', [
      JobStep('one', parts: {'P030': 1, 'proj:x:y': 2}),
      JobStep('two', parts: {'P030': 2}),
    ]);
    final d = await jobExport(j);
    final parts = d.tables[1];
    expect(parts.rows.length, 1);
    expect(parts.rows.single.first.text, '3');
  });

  test('PDF text with non-WinAnsi characters still renders (mapped, not crashing)', () async {
    const d = ExportDoc(kind: 'SOP', title: 'Ø20 → ≥ 5 mm² 测试', footer: 'f', header: [('a', 'b')]);
    final b = await renderExport(d, 'pdf');
    expect(String.fromCharCodes(b.take(5)), '%PDF-');
  });
}
