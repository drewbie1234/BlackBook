// v2.8.1 – professional exports. ONE document model (ExportDoc) rendered three ways with the same structure:
// PDF (pdf package), Word (.docx, real OOXML) and Excel (.xlsx, real OOXML). Replaces the old HTML-as-.doc / CSV.
// Layout: header block (title + key/value fields), then tables (numbered steps with photo thumbnails, parts…),
// then short text sections (safety, linked docs…), footer line.
import 'dart:convert';
import 'dart:typed_data';
import 'zip_strict.dart';
export 'zip_strict.dart' show zipStrict;
import 'package:image/image.dart' as img;
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'data.dart';
import 'safety.dart';
import 'parts.dart';
import 'share_bundle.dart' show ShareIO;
import 'tree.dart';
import 'add_content.dart' show ContentItem, sopStepMedia, jobStepMedia, mediaExportLines;

class ExportCell {
  final String text;
  /// Small JPEG thumbnails (step photos, video poster frames). v2.9: several per cell.
  final List<Uint8List> images;
  ExportCell(this.text, [Uint8List? image]) : images = [?image];
  ExportCell.media(this.text, this.images);
  Uint8List? get image => images.firstOrNull;
}

/// A media file that can travel next to the document in "Export with media" (.zip).
class ExportMedia {
  final String name;
  final Future<Uint8List?> Function() bytes;
  const ExportMedia(this.name, this.bytes);
}

class ExportTable {
  final String heading;
  final List<String> cols;
  final List<double> widths; // relative
  final List<List<ExportCell>> rows;
  final String empty;
  const ExportTable(this.heading, this.cols, this.widths, this.rows, {this.empty = 'None'});
}

class ExportDoc {
  final String kind; // SOP | Job | Parts list
  final String title;
  final List<(String, String)> header;
  final List<ExportTable> tables;
  final List<(String, List<String>)> sections;
  final String? warning;
  final String footer;
  final List<ExportMedia> media;
  const ExportDoc({required this.kind, required this.title, this.header = const [], this.tables = const [], this.sections = const [], this.warning, required this.footer, this.media = const []});
}

String _date(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Photo → small JPEG thumbnail (max 360 px), or null if unreadable.
Future<Uint8List?> thumbOf(Photo? p) async {
  if (p == null) return null;
  Uint8List? b = p.bytes;
  if (b == null && p.path != null) b = await ShareIO.read(p.path!);
  if (b == null && p.asset != null) b = await ShareIO.readAsset(p.asset!);
  if (b == null) return null;
  final im = img.decodeImage(b);
  if (im == null) return null;
  final s = im.width >= im.height ? img.copyResize(im, width: 360) : img.copyResize(im, height: 360);
  return Uint8List.fromList(img.encodeJpg(s, quality: 78));
}

/// Up to 3 thumbnails per step: photos first, then video poster frames.
Future<List<Uint8List>> mediaThumbs(List<ContentItem> m) async {
  final out = <Uint8List>[];
  for (final c in m) {
    if (out.length >= 3) break;
    final t = c.photo != null ? await thumbOf(c.photo) : c.clip?.thumb != null ? await thumbOf(Photo(bytes: c.clip!.thumb)) : null;
    if (t != null) out.add(t);
  }
  return out;
}

/// The step's media as files for "Export with media". Encrypted (vault) media is never included.
List<ExportMedia> mediaFiles(List<ContentItem> m, String prefix) {
  var n = 0;
  Future<Uint8List?> read({String? path, String? asset, Uint8List? bytes}) async => bytes ?? (path != null ? await ShareIO.read(path) : asset != null ? await ShareIO.readAsset(asset) : null);
  return [
    for (final c in m)
      if (c.photo != null) ExportMedia('$prefix-${++n}-photo.jpg', () => read(path: c.photo!.path, asset: c.photo!.asset, bytes: c.photo!.bytes))
      else if (c.clip != null && !c.clip!.enc) ExportMedia('$prefix-${++n}-video.mp4', () => read(path: c.clip!.path, asset: c.clip!.asset))
      else if (c.audio != null && !c.audio!.enc) ExportMedia('$prefix-${++n}-voice.${(c.audio!.path ?? c.audio!.asset ?? '.m4a').split('.').last}', () => read(path: c.audio!.path, asset: c.audio!.asset)),
  ];
}

/// "Export with media": the PDF plus every step photo / video / voice file in one .zip.
Future<Uint8List> toMediaZip(ExportDoc d) async {
  final files = <String, List<int>>{'${d.kind} - ${d.title}.pdf'.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' '): await toPdf(d)};
  for (final m in d.media) {
    final b = await m.bytes();
    if (b != null) files['media/${m.name}'] = b;
  }
  return zipStrict(files);
}

String _machineText(Iterable<String> ids) => ids.isEmpty
    ? '—'
    : ids.map((id) {
        final a = assets.where((a) => a.id == id).firstOrNull;
        if (a == null) return id;
        final g = TreeStore.i.path(TreeStore.i.assetGroup[a.id]).map((g) => g.name).join(' › ');
        return g.isEmpty ? a.name : '${a.name} ($g)';
      }).join('; ');

PartRec? _part(String id) => PartsStore.i.parts.where((p) => p.id == id).firstOrNull;
String _partShort(String id, int q) { final p = _part(id); return '$q× ${p == null ? id : '${p.desc} [${p.partNo}]'}'; }

ExportTable _partsTable(Map<String, int> m, {String heading = 'Parts list'}) => ExportTable(heading, const ['Qty', 'Part no', 'Description', 'Maker', 'Location', 'RS no'], const [1, 2.2, 4, 1.8, 2.2, 1.6], [
      for (final e in m.entries)
        if (_part(e.key) case final p?) [ExportCell('${e.value}'), ExportCell(p.partNo), ExportCell(p.desc), ExportCell(p.maker), ExportCell(p.location), ExportCell(p.rs)]
        else [ExportCell('${e.value}'), ExportCell(e.key), ExportCell('(part removed)'), ExportCell(''), ExportCell(''), ExportCell('')],
    ], empty: 'No parts');

Future<ExportDoc> sopExport(Sop s, {required Set<String> machines, String author = '', String status = 'Uncontrolled personal draft'}) async {
  final rows = <List<ExportCell>>[];
  final files = <ExportMedia>[];
  for (var i = 0; i < s.steps.length; i++) {
    final st = s.steps[i];
    final media = sopStepMedia(st);
    files.addAll(mediaFiles(media, 'step${i + 1}'));
    final notes = [
      ...sopSafety(st).lines,
      if ((st['w'] ?? '').isNotEmpty) 'WARNING: ${st['w']}',
      ...mediaExportLines(media),
    ].join('\n');
    rows.add([
      ExportCell('${i + 1}'),
      ExportCell([st['t'] ?? '', if ((st['d'] ?? '').isNotEmpty) st['d']!].join('\n')),
      ExportCell.media('', await mediaThumbs(media)),
      ExportCell(sopStepParts(st).entries.map((e) => _partShort(e.key, e.value)).join('\n')),
      ExportCell(notes),
    ]);
  }
  final iso = [for (var i = 0; i < s.steps.length; i++) if (sopSafety(s.steps[i]) case final f when f.loto.isNotEmpty || f.de.isNotEmpty) 'Step ${i + 1}: ${[if (f.de.isNotEmpty) 'de-energise ${f.deText}', if (f.loto.isNotEmpty) f.lotoText].join(' · ')}'];
  final docs = [for (final c in s.info) if (c.ref != null && c.photo == null) c.ref!];
  final groups = {for (final m in machines) ...TreeStore.i.path(TreeStore.i.assetGroup[m]).map((g) => g.name)};
  return ExportDoc(
      kind: 'SOP',
      title: s.title,
      warning: 'Follow your site\'s own isolation, lock-out/tag-out and permit-to-work procedures. This document does not replace them.',
      header: [
        ('Machine(s)', _machineText(machines)),
        ('Group', groups.isEmpty ? '—' : groups.join(', ')),
        ('Revision', 'v${s.version}'),
        ('Author', author.isEmpty ? '—' : author),
        ('Date', _date(DateTime.now())),
        ('Status', status),
      ],
      tables: [
        ExportTable('Procedure', const ['No.', 'Step', 'Photo', 'Parts', 'Notes / warnings'], const [0.8, 5, 2.2, 3, 3.4], rows, empty: 'No steps'),
        _partsTable(s.parts),
        ExportTable('Revision history', const ['Rev', 'Date', 'Change', 'Steps'], const [1, 2, 6, 1.2], [
          for (final r in s.revisions) [ExportCell('v${r.version}'), ExportCell(r.date), ExportCell(r.note), ExportCell('${r.steps.length}')],
          [ExportCell('v${s.version}'), ExportCell(_date(DateTime.now())), ExportCell('Current (this export)'), ExportCell('${s.steps.length}')],
        ]),
      ],
      sections: [
        ('Safety & isolation', iso.isEmpty ? ['No isolation points recorded. Isolate per site procedure.'] : iso),
        if (docs.isNotEmpty) ('Linked documents', docs),
      ],
      media: files,
      footer: 'Black Book · SOP "${s.title}" v${s.version} · exported ${_date(DateTime.now())}');
}

Future<ExportDoc> jobExport(Job j, {String author = ''}) async {
  final rows = <List<ExportCell>>[];
  final files = <ExportMedia>[];
  for (var i = 0; i < j.steps.length; i++) {
    final st = j.steps[i];
    final media = jobStepMedia(st);
    files.addAll(mediaFiles(media, 'step${i + 1}'));
    rows.add([
      ExportCell('${i + 1}'),
      ExportCell(st.text.isEmpty ? '(no text)' : st.text),
      ExportCell.media('', await mediaThumbs(media)),
      ExportCell(st.parts.entries.map((e) => _partShort(e.key, e.value)).join('\n')),
      ExportCell([...st.safety.lines, ...mediaExportLines(media)].join('\n')),
    ]);
  }
  // v2.34: safety and recorded torque for the whole job
  final safety = [for (var i = 0; i < j.steps.length; i++) for (final l in j.steps[i].safety.lines) 'Step ${i + 1}: $l'];
  final total = <String, int>{};
  for (final st in j.steps) { st.parts.forEach((k, v) { if (!k.startsWith('proj:')) total[k] = (total[k] ?? 0) + v; }); }
  final notes = [if (j.notes.isNotEmpty) j.notes, for (final c in j.info) if (c.text.isNotEmpty) c.text];
  return ExportDoc(
      kind: 'Job',
      title: '${j.id} · ${j.title}',
      header: [('Machine', _machineText(j.machines)), ('Date', j.date), ('Alarm', j.alarm), ('Status', jobStatusLabel[j.status] ?? j.status), ('Engineer', author.isEmpty ? '—' : author), ('Steps', '${j.steps.length}')],
      tables: [ExportTable('Steps', const ['No.', 'Step', 'Photo', 'Parts', 'Notes'], const [0.8, 5, 2.2, 3, 3.4], rows, empty: 'No steps'), _partsTable(total, heading: 'Parts used')],
      sections: [if (safety.isNotEmpty) ('Safety, isolation & torque', safety), if (notes.isNotEmpty) ('Notes', notes)],
      media: files,
      footer: 'Black Book · job ${j.id} · exported ${_date(DateTime.now())}');
}

/// v2.35: a list of jobs (the Jobs page as filtered).
Future<ExportDoc> jobsExport(String title, List<Job> list, {String author = ''}) async => ExportDoc(
    kind: 'Jobs list',
    title: title,
    header: [('Jobs', '${list.length}'), ('Date', _date(DateTime.now())), ('Author', author.isEmpty ? '—' : author)],
    tables: [
      ExportTable('Jobs', const ['Job', 'Date', 'Machine', 'Fault / task', 'Status', 'Steps'], const [1.2, 1.4, 2, 4, 1.4, 0.9], [
        for (final j in list) [ExportCell(j.id), ExportCell(j.date), ExportCell(_machineText(j.machines)), ExportCell(j.title), ExportCell(jobStatusLabel[j.status] ?? j.status), ExportCell('${j.steps.length}')],
      ], empty: 'No jobs'),
    ],
    footer: 'Black Book · $title · exported ${_date(DateTime.now())}');

Future<ExportDoc> partsExport(String title, List<PartRec> parts, {Map<String, int>? qty, Map<String, String>? status, String author = ''}) async {
  final rows = <List<ExportCell>>[];
  for (var i = 0; i < parts.length; i++) {
    final p = parts[i];
    rows.add([ExportCell('${i + 1}'), ExportCell('', await thumbOf(p.photos.firstOrNull)), ExportCell(p.partNo), ExportCell(p.desc), ExportCell(p.maker), ExportCell(p.location), ExportCell(p.rs),
      if (qty != null) ExportCell('${qty[p.id] ?? 1}'), if (status != null) ExportCell(status[p.id] ?? '')]);
  }
  return ExportDoc(
      kind: 'Parts list',
      title: title,
      header: [('Items', '${parts.length}'), ('Date', _date(DateTime.now())), ('Author', author.isEmpty ? '—' : author)],
      tables: [ExportTable('Parts', ['No.', 'Photo', 'Part no', 'Description', 'Maker', 'Location', 'RS no', if (qty != null) 'Qty', if (status != null) 'Status'], [0.7, 1.6, 2, 4, 1.8, 2, 1.6, if (qty != null) 0.9, if (status != null) 1.4], rows, empty: 'No parts')],
      footer: 'Black Book · $title · exported ${_date(DateTime.now())}');
}

// ───────────────────────── PDF ─────────────────────────
/// v2.9: PDFs use the bundled DejaVu Sans (Latin incl. Polish/Czech/Turkish, Greek, Cyrillic, technical symbols).
/// If the font can't be loaded we fall back to the built-in Helvetica (WinAnsi only) and map other characters.
pw.ThemeData? _pdfTheme;
bool _unicode = false;
Future<void> _loadPdfFonts() async {
  if (_pdfTheme != null) return;
  try {
    final r = await rootBundle.load('assets/fonts/DejaVuSans.ttf'), b = await rootBundle.load('assets/fonts/DejaVuSans-Bold.ttf');
    _pdfTheme = pw.ThemeData.withFont(base: pw.Font.ttf(r), bold: pw.Font.ttf(b));
    _unicode = true;
  } catch (_) {
    _pdfTheme = pw.ThemeData.base();
    _unicode = false;
  }
}

String _pdfSafe(String s) => _unicode ? s.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '') : _winAnsi(s);
String _winAnsi(String s) => s.replaceAll('→', '->').replaceAll('›', '>').replaceAll('≥', '>=').replaceAll('≤', '<=').replaceAll('Ø', 'O').replaceAll('²', '2').replaceAll(RegExp(r'[^\x09\x0A\x0D\x20-\x7E\xA0-\xFF–—‘’“”•…€]'), '?');

const _amber = PdfColor.fromInt(0xFFF2A900), _ink = PdfColor.fromInt(0xFF1F2328), _grey = PdfColor.fromInt(0xFF6B7280), _line = PdfColor.fromInt(0xFFD0D5DD), _band = PdfColor.fromInt(0xFFF6F7F9);

Future<Uint8List> toPdf(ExportDoc d) async {
  await _loadPdfFonts();
  final doc = pw.Document(title: _pdfSafe(d.title), author: 'Black Book', creator: 'Black Book', theme: _pdfTheme);
  pw.Widget cell(ExportCell c, {bool head = false}) => pw.Padding(
      padding: const pw.EdgeInsets.all(4),
      child: c.images.isNotEmpty
          ? pw.Wrap(spacing: 3, runSpacing: 3, children: [for (final im in c.images) pw.Image(pw.MemoryImage(im), height: c.images.length > 1 ? 34 : 48, fit: pw.BoxFit.contain)])
          : pw.Text(_pdfSafe(c.text), style: pw.TextStyle(fontSize: head ? 8.5 : 8.5, fontWeight: head ? pw.FontWeight.bold : pw.FontWeight.normal, color: head ? PdfColors.white : _ink)));
  doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(32, 32, 32, 36),
      footer: (ctx) => pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            pw.Text(_pdfSafe(d.footer), style: const pw.TextStyle(fontSize: 7, color: _grey)),
            pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 7, color: _grey)),
          ]),
      build: (ctx) => [
            pw.Container(
                padding: const pw.EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: const pw.BoxDecoration(color: _ink),
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  pw.Text(d.kind.toUpperCase(), style: const pw.TextStyle(fontSize: 8, color: _amber, letterSpacing: 1.5)),
                  pw.SizedBox(height: 2),
                  pw.Text(_pdfSafe(d.title), style: const pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
                ])),
            pw.Container(height: 3, color: _amber),
            pw.SizedBox(height: 8),
            pw.Table(columnWidths: const {0: pw.FlexColumnWidth(1.3), 1: pw.FlexColumnWidth(4), 2: pw.FlexColumnWidth(1.3), 3: pw.FlexColumnWidth(4)}, border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: _line, width: 0.5), bottom: pw.BorderSide(color: _line, width: 0.5)), children: [
              for (var i = 0; i < d.header.length; i += 2)
                pw.TableRow(children: [
                  for (final h in d.header.skip(i).take(2)) ...[
                    pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 3), child: pw.Text(_pdfSafe(h.$1), style: const pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: _grey))),
                    pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 3), child: pw.Text(_pdfSafe(h.$2), style: const pw.TextStyle(fontSize: 9, color: _ink))),
                  ],
                  if (d.header.length - i == 1) ...[pw.SizedBox(), pw.SizedBox()],
                ]),
            ]),
            if (d.warning != null) ...[
              pw.SizedBox(height: 8),
              pw.Container(
                  padding: const pw.EdgeInsets.all(6),
                  decoration: pw.BoxDecoration(color: const PdfColor.fromInt(0xFFFFF4E5), border: pw.Border.all(color: _amber, width: 0.8)),
                  child: pw.Text(_pdfSafe('! ${d.warning}'), style: const pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColor.fromInt(0xFF7A4B00)))),
            ],
            for (final t in d.tables) ...[
              pw.SizedBox(height: 12),
              pw.Text(_pdfSafe(t.heading), style: const pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: _ink)),
              pw.SizedBox(height: 4),
              if (t.rows.isEmpty)
                pw.Text(_pdfSafe(t.empty), style: const pw.TextStyle(fontSize: 8.5, color: _grey))
              else
                pw.Table(
                    columnWidths: {for (var i = 0; i < t.widths.length; i++) i: pw.FlexColumnWidth(t.widths[i])},
                    border: pw.TableBorder.all(color: _line, width: 0.5),
                    children: [
                      pw.TableRow(decoration: const pw.BoxDecoration(color: _ink), repeat: true, children: [for (final h in t.cols) cell(ExportCell(h), head: true)]),
                      for (var r = 0; r < t.rows.length; r++) pw.TableRow(decoration: pw.BoxDecoration(color: r.isOdd ? _band : PdfColors.white), children: [for (final c in t.rows[r]) cell(c)]),
                    ]),
            ],
            for (final s in d.sections) ...[
              pw.SizedBox(height: 12),
              pw.Text(_pdfSafe(s.$1), style: const pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: _ink)),
              pw.SizedBox(height: 3),
              for (final l in s.$2) pw.Bullet(text: _pdfSafe(l), style: const pw.TextStyle(fontSize: 8.5, color: _ink), bulletSize: 2.5),
            ],
          ]));
  return doc.save();
}

// ───────────────────────── Word (.docx) ─────────────────────────
String _x(String s) => const HtmlEscape(HtmlEscapeMode.element).convert(s).replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');

(int, int) _imgSize(Uint8List b) { final i = img.decodeImage(b); return i == null ? (4, 3) : (i.width, i.height); }

Uint8List toDocx(ExportDoc d) {
  final media = <String, Uint8List>{};
  String run(String t, {bool b = false, int sz = 18, String color = '1F2328'}) {
    final lines = t.split('\n');
    return [for (var i = 0; i < lines.length; i++) '<w:r><w:rPr>${b ? '<w:b/>' : ''}<w:color w:val="$color"/><w:sz w:val="$sz"/></w:rPr>${i > 0 ? '<w:br/>' : ''}<w:t xml:space="preserve">${_x(lines[i])}</w:t></w:r>'].join();
  }
  String para(String inner, {int after = 60, String? shade, String? style}) => '<w:p><w:pPr>${style == null ? '' : '<w:pStyle w:val="$style"/>'}${shade == null ? '' : '<w:shd w:val="clear" w:color="auto" w:fill="$shade"/>'}<w:spacing w:after="$after"/></w:pPr>$inner</w:p>';
  String picture(Uint8List b) {
    final n = media.length + 1;
    media['media/image$n.jpg'] = b;
    final (w, h) = _imgSize(b);
    const maxW = 1150000, maxH = 860000; // EMU (~3.2 × 2.4 cm)
    final scale = [maxW / w, maxH / h].reduce((a, b) => a < b ? a : b);
    final cx = (w * scale).round(), cy = (h * scale).round();
    return '<w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0"><wp:extent cx="$cx" cy="$cy"/><wp:docPr id="$n" name="Picture $n"/>'
        '<a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:nvPicPr><pic:cNvPr id="$n" name="image$n.jpg"/><pic:cNvPicPr/></pic:nvPicPr>'
        '<pic:blipFill><a:blip r:embed="rIdImg$n"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>'
        '</a:graphicData></a:graphic></wp:inline></w:drawing></w:r>';
  }
  const totalTw = 10466; // A4 width minus 2 × 720 twips margins
  String table(List<double> widths, List<String> cols, List<List<ExportCell>> rows, {bool header = true}) {
    final sum = widths.fold<double>(0, (a, b) => a + b);
    final tw = [for (final w in widths) (w / sum * totalTw).round()];
    String tc(int i, String inner, {String? fill}) => '<w:tc><w:tcPr><w:tcW w:w="${tw[i]}" w:type="dxa"/>${fill == null ? '' : '<w:shd w:val="clear" w:color="auto" w:fill="$fill"/>'}</w:tcPr>$inner</w:tc>';
    final b = StringBuffer('<w:tbl><w:tblPr><w:tblW w:w="$totalTw" w:type="dxa"/><w:tblBorders>'
        '${['top', 'left', 'bottom', 'right', 'insideH', 'insideV'].map((s) => '<w:$s w:val="single" w:sz="4" w:space="0" w:color="D0D5DD"/>').join()}</w:tblBorders>'
        '<w:tblLayout w:type="fixed"/><w:tblCellMar><w:top w:w="40" w:type="dxa"/><w:left w:w="70" w:type="dxa"/><w:bottom w:w="40" w:type="dxa"/><w:right w:w="70" w:type="dxa"/></w:tblCellMar></w:tblPr><w:tblGrid>${tw.map((w) => '<w:gridCol w:w="$w"/>').join()}</w:tblGrid>');
    if (header) b.write('<w:tr><w:trPr><w:tblHeader/></w:trPr>${[for (var i = 0; i < cols.length; i++) tc(i, para(run(cols[i], b: true, sz: 17, color: 'FFFFFF'), after: 0), fill: '1F2328')].join()}</w:tr>');
    for (var r = 0; r < rows.length; r++) {
      b.write('<w:tr><w:trPr><w:cantSplit/></w:trPr>${[for (var i = 0; i < rows[r].length; i++) tc(i, para(rows[r][i].images.isNotEmpty ? rows[r][i].images.map(picture).join() : run(rows[r][i].text, sz: 17), after: 0), fill: r.isOdd ? 'F6F7F9' : null)].join()}</w:tr>');
    }
    return '$b</w:tbl>';
  }
  final body = StringBuffer()
    ..write(para(run(d.kind.toUpperCase(), b: true, sz: 16, color: 'B07A00'), after: 0))
    ..write(para(run(d.title, b: true, sz: 34), after: 120))
    ..write(table(const [1.3, 4, 1.3, 4], const [], [
      for (var i = 0; i < d.header.length; i += 2)
        [for (final h in d.header.skip(i).take(2)) ...[ExportCell(h.$1), ExportCell(h.$2)], if (d.header.length - i == 1) ...[ExportCell(''), ExportCell('')]],
    ], header: false));
  if (d.warning != null) body.write(para(run('! ${d.warning}', b: true, sz: 17, color: '7A4B00'), after: 120, shade: 'FFF4E5'));
  for (final t in d.tables) {
    body.write(para(run(t.heading, b: true, sz: 24), after: 60).replaceFirst('<w:spacing', '<w:keepNext/><w:spacing w:before="240"').replaceFirst('w:before="240" w:after', 'w:before="240" w:after'));
    body.write(t.rows.isEmpty ? para(run(t.empty, sz: 17, color: '6B7280')) : table(t.widths, t.cols, t.rows));
  }
  for (final s in d.sections) {
    body.write(para(run(s.$1, b: true, sz: 24), after: 60).replaceFirst('<w:spacing', '<w:spacing w:before="240"'));
    for (final l in s.$2) { body.write(para(run('•  $l', sz: 17))); }
  }
  body.write('<w:sectPr><w:footerReference w:type="default" r:id="rIdFooter"/><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="720" w:right="720" w:bottom="720" w:left="720" w:header="360" w:footer="360" w:gutter="0"/></w:sectPr>');
  const ns = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"';
  final docXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document $ns><w:body>$body</w:body></w:document>';
  final footer = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:ftr $ns>${para(run(d.footer, sz: 14, color: '6B7280'), after: 0)}</w:ftr>';
  final rels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rIdStyles" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '<Relationship Id="rIdFooter" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/>'
      '${[for (var n = 1; n <= media.length; n++) '<Relationship Id="rIdImg$n" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/image$n.jpg"/>'].join()}</Relationships>';
  const styles = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Calibri"/><w:sz w:val="18"/><w:lang w:val="en-GB"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="60" w:line="252" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults><w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style></w:styles>';
  const types = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Default Extension="jpg" ContentType="image/jpeg"/>'
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/><Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/><Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/><Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/></Types>';
  const rootRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/></Relationships>';
  final core = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"><dc:title>${_x(d.title)}</dc:title><dc:creator>Black Book</dc:creator><dcterms:created xsi:type="dcterms:W3CDTF">${DateTime.now().toUtc().toIso8601String().split('.').first}Z</dcterms:created></cp:coreProperties>';
  return zipStrict({
    '[Content_Types].xml': utf8.encode(types),
    '_rels/.rels': utf8.encode(rootRels),
    'docProps/core.xml': utf8.encode(core),
    'word/document.xml': utf8.encode(docXml),
    'word/styles.xml': utf8.encode(styles),
    'word/footer1.xml': utf8.encode(footer),
    'word/_rels/document.xml.rels': utf8.encode(rels),
    for (final e in media.entries) 'word/${e.key}': e.value,
  });
}

// ───────────────────────── Excel (.xlsx) ─────────────────────────
/// One sheet: header block, then each table (bold header row, borders, wrapped text). Photo columns show "Yes"/"".
Uint8List toXlsx(ExportDoc d) {
  final rows = <String>[];
  var r = 0;
  String col(int i) => String.fromCharCode(65 + i);
  String c(int ci, String v, int style) => '<c r="${col(ci)}${r + 1}" t="inlineStr" s="$style"><is><t xml:space="preserve">${_x(v)}</t></is></c>';
  void row(List<String> cells, {double? ht}) { rows.add('<row r="${r + 1}"${ht == null ? '' : ' ht="$ht" customHeight="1"'}>${cells.join()}</row>'); r++; }
  final merges = <String>[];
  final maxCols = d.tables.fold<int>(4, (a, t) => t.cols.length > a ? t.cols.length : a);
  row([c(0, d.kind.toUpperCase(), 5)]);
  row([c(0, d.title, 1)], ht: 24);
  for (final h in d.header) { row([c(0, h.$1, 3), c(1, h.$2, 4)]); merges.add('B$r:${col(maxCols - 1)}$r'); }
  if (d.warning != null) { row([c(0, '! ${d.warning}', 6)], ht: 30); merges.add('A$r:${col(maxCols - 1)}$r'); }
  for (final t in d.tables) {
    row([]);
    row([c(0, t.heading, 2)]);
    if (t.rows.isEmpty) { row([c(0, t.empty, 4)]); continue; }
    row([for (var i = 0; i < t.cols.length; i++) c(i, t.cols[i], 7)]);
    for (final x in t.rows) { row([for (var i = 0; i < x.length; i++) c(i, x[i].images.isNotEmpty ? '${x[i].images.length} image${x[i].images.length == 1 ? '' : 's'}' : x[i].text, 8)]); }
  }
  for (final s in d.sections) {
    row([]);
    row([c(0, s.$1, 2)]);
    for (final l in s.$2) { row([c(0, l, 4)]); merges.add('A$r:${col(maxCols - 1)}$r'); }
  }
  row([]);
  row([c(0, d.footer, 5)]);
  final widths = <double>[for (var i = 0; i < maxCols; i++) 12];
  for (final t in d.tables) {
    final sum = t.widths.fold<double>(0, (a, b) => a + b);
    for (var i = 0; i < t.widths.length; i++) { final w = (t.widths[i] / sum * 110).clamp(6, 60).toDouble(); if (w > widths[i]) widths[i] = w; }
  }
  if (widths.isNotEmpty && widths[0] < 16) widths[0] = 16; // header labels
  final sheet = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr><cols>${[for (var i = 0; i < widths.length; i++) '<col min="${i + 1}" max="${i + 1}" width="${widths[i].toStringAsFixed(1)}" customWidth="1"/>'].join()}</cols>'
      '<sheetData>${rows.join()}</sheetData>${merges.isEmpty ? '' : '<mergeCells count="${merges.length}">${merges.map((m) => '<mergeCell ref="$m"/>').join()}</mergeCells>'}'
      '<pageMargins left="0.4" right="0.4" top="0.5" bottom="0.5" header="0.3" footer="0.3"/><pageSetup paperSize="9" orientation="landscape" fitToWidth="1" fitToHeight="0"/></worksheet>';
  // styles: 0 default, 1 title, 2 section heading, 3 label, 4 wrapped value, 5 small grey, 6 warning, 7 table header, 8 table cell
  const styles = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<fonts count="6"><font><sz val="10"/><name val="Calibri"/></font><font><b/><sz val="16"/><name val="Calibri"/></font><font><b/><sz val="12"/><name val="Calibri"/></font><font><b/><sz val="10"/><color rgb="FF6B7280"/><name val="Calibri"/></font><font><b/><sz val="10"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font><font><b/><sz val="10"/><color rgb="FF7A4B00"/><name val="Calibri"/></font></fonts>'
      '<fills count="5"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF1F2328"/></patternFill></fill><fill><patternFill patternType="solid"><fgColor rgb="FFFFF4E5"/></patternFill></fill><fill><patternFill patternType="solid"><fgColor rgb="FFF6F7F9"/></patternFill></fill></fills>'
      '<borders count="2"><border/><border><left style="thin"><color rgb="FFD0D5DD"/></left><right style="thin"><color rgb="FFD0D5DD"/></right><top style="thin"><color rgb="FFD0D5DD"/></top><bottom style="thin"><color rgb="FFD0D5DD"/></bottom></border></borders>'
      '<cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="9">'
      '<xf/>'
      '<xf fontId="1" applyFont="1"/>'
      '<xf fontId="2" applyFont="1"/>'
      '<xf fontId="3" applyFont="1"><alignment vertical="top"/></xf>'
      '<xf applyAlignment="1"><alignment wrapText="1" vertical="top"/></xf>'
      '<xf fontId="3" applyFont="1"/>'
      '<xf fontId="5" fillId="3" applyFont="1" applyFill="1" applyAlignment="1"><alignment wrapText="1" vertical="top"/></xf>'
      '<xf fontId="4" fillId="2" borderId="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment wrapText="1" vertical="center"/></xf>'
      '<xf borderId="1" applyBorder="1" applyAlignment="1"><alignment wrapText="1" vertical="top"/></xf>'
      '</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>';
  final name = d.kind.replaceAll(RegExp(r'[^A-Za-z ]'), '');
  final wb = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="$name" sheetId="1" r:id="rId1"/></sheets></workbook>';
  const wbRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>';
  const rootRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>';
  const types = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>';
  return zipStrict({
    '[Content_Types].xml': utf8.encode(types),
    '_rels/.rels': utf8.encode(rootRels),
    'xl/workbook.xml': utf8.encode(wb),
    'xl/_rels/workbook.xml.rels': utf8.encode(wbRels),
    'xl/styles.xml': utf8.encode(styles),
    'xl/worksheets/sheet1.xml': utf8.encode(sheet),
  });
}

const exportMimes = {
  'pdf': 'application/pdf',
  'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'zip': 'application/zip',
};

Future<Uint8List> renderExport(ExportDoc d, String fmt) async => switch (fmt) { 'pdf' => await toPdf(d), 'zip' => await toMediaZip(d), 'docx' => toDocx(d), _ => toXlsx(d) };

/// A project part list (items may be free text or linked to Parts).
Future<ExportDoc> projectExport(dynamic p, {String author = ''}) async {
  // p is a Project (typed dynamically to keep this file free of the projects import cycle).
  final rows = <List<ExportCell>>[];
  final items = p.items as List;
  for (var i = 0; i < items.length; i++) {
    final it = items[i];
    final pr = it.part as PartRec?;
    rows.add([
      ExportCell('${i + 1}'),
      ExportCell('', await thumbOf((it.photos as List).isNotEmpty ? it.photos.first as Photo : pr?.photos.firstOrNull)),
      ExportCell(it.name as String),
      ExportCell((it.partNo as String).isNotEmpty ? it.partNo as String : pr?.partNo ?? ''),
      ExportCell('${it.qty}'),
      ExportCell(it.status as String),
      ExportCell([if ((it.supplier as String).isNotEmpty) it.supplier as String, if ((it.rs as String).isNotEmpty) 'RS ${it.rs}'].join('\n')),
      ExportCell(it.notes as String),
    ]);
  }
  int count(String s) => items.where((i) => i.status == s).length;
  return ExportDoc(
      kind: 'Parts list',
      title: p.name as String,
      header: [
        ('Machine(s)', _machineText((p.assets as Set).cast<String>())),
        ('Due', p.due == null ? '—' : _date(p.due as DateTime)),
        ('Items', '${items.length} · ${items.fold<int>(0, (a, i) => a + (i.qty as int))} pcs'),
        ('Status', '${count('needed')} needed · ${count('ordered')} ordered · ${count('received')} received'),
        ('Author', author.isEmpty ? '—' : author),
        ('Date', _date(DateTime.now())),
      ],
      tables: [ExportTable('Items', const ['No.', 'Photo', 'Item', 'Part no', 'Qty', 'Status', 'Supplier / RS', 'Notes'], const [0.7, 1.6, 3.4, 2, 0.8, 1.4, 2.2, 2.6], rows, empty: 'No items')],
      sections: [if ((p.desc as String).isNotEmpty) ('Description', [p.desc as String])],
      footer: 'Black Book · parts list "${p.name}" · exported ${_date(DateTime.now())}');
}
