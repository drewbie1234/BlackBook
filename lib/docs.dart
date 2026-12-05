// v1.5 – Real document library: import (file_picker), persist (JSON), view (pdfrx, lib/pdf_view.dart), share, rename, link, delete.
import 'dart:typed_data';
import 'share_menu.dart';
import 'share_bundle.dart' show ShareTarget;
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'selection.dart';
import 'main.dart' show refSub, RefSubBar;
import 'share_bundle.dart' show maxImportBytes;
import 'package:flutter/services.dart' show rootBundle;
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'asset_edit.dart';
import 'data.dart';
import 'ds.dart';
import 'scan_pdf.dart';
import 'main.dart' show bar, go;
import 'tree.dart';
import 'pdf_view.dart';
export 'pdf_view.dart' show DocViewerScreen;
import 'docs_io.dart' if (dart.library.js_interop) 'docs_io_web.dart' as io;

class DocRec {
  final String id;
  String title;
  final String type; // pdf, docx, xlsx, txt, jpg…
  final int size;
  final DateTime date;
  final String path; // file path, 'asset:…' (bundled demo) or 'web:…'
  final Set<String> assets;
  final List<String> tags;
  final bool demo;
  DocRec({required this.id, required this.title, required this.type, required this.size, required this.date, required this.path, Set<String>? assets, List<String>? tags, this.demo = false})
      : assets = assets ?? {}, tags = tags ?? [];
  bool get isPdf => type == 'pdf';
  String get kind => switch (type) { 'pdf' => 'PDF', 'doc' || 'docx' => 'Word', 'xls' || 'xlsx' || 'csv' => 'Excel', 'txt' => 'Text', 'jpg' || 'jpeg' || 'png' || 'webp' || 'heic' => 'Image', _ => type.toUpperCase() };
  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'type': type, 'size': size, 'date': date.toIso8601String(), 'path': path, 'assets': assets.toList(), 'tags': tags, 'demo': demo};
  factory DocRec.fromJson(Map j) => DocRec(
      id: j['id'], title: j['title'], type: j['type'], size: j['size'] ?? 0, date: DateTime.tryParse(j['date'] ?? '') ?? DateTime.now(), path: j['path'],
      assets: Set<String>.from(j['assets'] ?? []), tags: List<String>.from(j['tags'] ?? []), demo: j['demo'] == true);
}

const docKinds = ['All', 'PDF', 'Word', 'Excel', 'Text', 'Image'];
const docIcons = {'PDF': Icons.picture_as_pdf, 'Word': Icons.description, 'Excel': Icons.table_chart, 'Text': Icons.notes, 'Image': Icons.image};
const docColours = {'PDF': Color(0xFFEF5350), 'Word': Color(0xFF42A5F5), 'Excel': Color(0xFF66BB6A), 'Text': Color(0xFFB0BEC5), 'Image': Color(0xFFAB47BC)};
IconData docIcon(DocRec d) => docIcons[d.kind] ?? Icons.insert_drive_file;
Color docColour(DocRec d) => docColours[d.kind] ?? AppColors.ref;

String fmtSize(int b) => b >= 1048576 ? '${(b / 1048576).toStringAsFixed(1)} MB' : b >= 1024 ? '${(b / 1024).round()} KB' : '$b B';
String fmtDate(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Strip a trailing " p.12" page reference used by step doc links.
String docBase(String ref) => ref.replaceFirst(RegExp(r' p\.\d+$'), '');
int docPage(String ref) => int.tryParse(RegExp(r' p\.(\d+)$').firstMatch(ref)?.group(1) ?? '') ?? 1;

const _demoFiles = {
  'SINUMERIK diagnostics manual (DEMO)': 'sinumerik_diagnostics', 'Grinder operator manual (DEMO)': 'grinder_operator', 'EDM operator guide (DEMO)': 'edm_operator',
  'Gantry robot manual (DEMO)': 'gantry_manual', 'Cell electrical drawings (DEMO)': 'cell_drawings', 'Mitutoyo CMM quick guide (DEMO)': 'mitutoyo_cmm',
  'CNC grinder manual (DEMO)': 'cnc_grinder', 'FANUC alarm list (DEMO)': 'fanuc_alarms', 'Laser safety rules (DEMO)': 'laser_safety', 'Cell overview (DEMO)': 'cell_overview',
};
const _demoTags = {'SINUMERIK diagnostics manual (DEMO)': ['alarms', 'Siemens'], 'FANUC alarm list (DEMO)': ['alarms', 'robot'], 'Cell electrical drawings (DEMO)': ['drawings'], 'Laser safety rules (DEMO)': ['safety']};

class DocStore extends ChangeNotifier {
  static final i = DocStore._();
  DocStore._();
  static const _k = 'fixit_docs_v1';
  final docs = <DocRec>[];
  bool loaded = false;

  Future<void>? _loading;
  /// v2.9 lazy start-up: load once (deferred until after the first frame); callers that need the data await this.
  Future<void> ensureLoaded() => _loading ??= load();

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString(_k);
    docs.clear();
    if (s != null) {
      try {
        docs.addAll([for (final j in jsonDecode(s) as List) DocRec.fromJson(j)]);
      } catch (_) {}
    }
    if (s == null) _seed();
    loaded = true;
    notifyListeners();
  }

  void _seed() {
    final d0 = DateTime(2026, 9, 1);
    var n = 0;
    for (final e in _demoFiles.entries) {
      final links = {for (final h in hubs.entries) if (h.value.manuals.contains(e.key)) h.key};
      docs.add(DocRec(id: 'D${++n}', title: e.key, type: 'pdf', size: 12000 + n * 731, date: d0.add(Duration(days: n * 3)), path: 'asset:assets/docs/${e.value}.pdf', assets: links, tags: List.of(_demoTags[e.key] ?? const ['manual']), demo: true));
    }
  }

  Future<void> save({bool strict = false}) async {
    final ok = await (await SharedPreferences.getInstance()).setString(_k, jsonEncode([for (final d in docs) d.toJson()]));
    if (!ok && strict) throw StateError('Could not save documents');
  }
  void changed() { save(); notifyListeners(); }

  DocRec? byRef(String ref) {
    final b = docBase(ref);
    for (final d in docs) { if (d.title == b) return d; }
    return null;
  }
  List<DocRec> forAsset(String id) => [for (final d in docs) if (d.assets.contains(id)) d];
  List<String> titlesFor(String id) => [for (final d in forAsset(id)) d.title];
  int get totalBytes => docs.fold<int>(0, (a, d) => a + d.size);

  /// Pick real files and copy them into the app's documents folder.
  Future<List<DocRec>> importFiles(BuildContext c, {String? assetId}) async {
    List<PlatformFile> picked;
    try {
      picked = await FilePicker.pickFiles(dialogTitle: 'Import documents', type: FileType.custom, allowedExtensions: const ['pdf', 'doc', 'docx', 'xls', 'xlsx', 'csv', 'txt', 'jpg', 'jpeg', 'png', 'webp']);
    } catch (e) {
      if (c.mounted) snack(c, 'Couldn\'t open the file picker');
      return [];
    }
    final out = <DocRec>[];
    for (final f in picked) {
      if ((await f.length() ?? 0) > maxImportBytes) { if (c.mounted) snack(c, '${f.name} is too large (limit ${maxImportBytes >> 20} MB)'); continue; }
      try {
        final bytes = await f.readAsBytes();
        final id = 'U${DateTime.now().microsecondsSinceEpoch}';
        final path = await io.saveDocBytes(id, f.name, bytes);
        final dot = f.name.lastIndexOf('.');
        final d = DocRec(id: id, title: dot > 0 ? f.name.substring(0, dot) : f.name, type: (f.extension ?? 'file').toLowerCase(), size: bytes.length, date: DateTime.now(), path: path, assets: {?assetId});
        docs.insert(0, d);
        out.add(d);
      } catch (_) {
        if (c.mounted) snack(c, 'Couldn\'t import ${f.name}');
      }
    }
    if (out.isNotEmpty) {
      changed();
      if (c.mounted) snack(c, 'Imported ${out.length} document${out.length == 1 ? '' : 's'}${io.docsMock ? ' (web DEMO: kept until reload)' : ''}');
    }
    return out;
  }

  /// Saves generated bytes (e.g. a PDF made from images) into the library.
  Future<DocRec> addBytes(String title, String type, Uint8List bytes, {String? assetId, List<String> tags = const [], String? stagedPath, bool persist = true}) async {
    final id = 'U${DateTime.now().microsecondsSinceEpoch}';
    var t = title;
    for (var n = 2; docs.any((d) => d.title == t); n++) {
      t = '$title ($n)';
    }
    final path = stagedPath ?? await io.saveDocBytes(id, '$id.$type', bytes);
    final sz = stagedPath != null ? await io.docSize(path) : bytes.length;
    final d = DocRec(id: id, title: t, type: type, size: sz, date: DateTime.now(), path: path, assets: {?assetId}, tags: [...tags]);
    docs.insert(0, d);
    if (persist) changed();
    return d;
  }

  /// Stage an import attachment before any existing records are replaced.
  Future<String> stageBytes(String type, Uint8List bytes) {
    final id = 'import-${DateTime.now().microsecondsSinceEpoch}';
    return io.saveDocBytes(id, '$id.$type', bytes);
  }
  Future<String> stageFile(String type, String src) {
    final id = 'import-${DateTime.now().microsecondsSinceEpoch}';
    return io.saveDocFile(id, '$id.$type', src);
  }
  Future<void> discardStaged(String path) => io.deleteDocFile(path);

  /// Raw bytes of a user document (null for bundled demo docs, which every phone already has).
  Future<Uint8List?> bytesOf(DocRec d) async {
    if (d.path.startsWith('asset:')) return null;
    if (d.path.startsWith('web:')) return io.webDocBytesFor(d.path.substring(4));
    return io.readDocBytes(d.path);
  }

  void rename(DocRec d, String t) {
    final old = d.title;
    d.title = t;
    _rewriteRefs(old, (r) => r.replaceFirst(old, t));
    changed();
  }

  /// Removes the file and unlinks it from assets, job steps and group documents.
  Future<void> delete(DocRec d) async {
    docs.remove(d);
    await io.deleteDocFile(d.path);
    _rewriteRefs(d.title, (_) => null);
    changed();
  }

  /// v2.39 bulk delete with undo: documents are unlinked now but their files are only removed when the
  /// undo window closes (`finalize`). `undo` puts the records and every link back.
  ({void Function() undo, Future<void> Function() finalize}) removeMany(List<DocRec> ds) {
    final titles = {for (final d in ds) d.title};
    final snaps = <List<String>, List<String>>{};
    void snap(List<String> l) { if (l.any((r) => titles.contains(docBase(r)))) snaps[l] = List.of(l); }
    for (final j in jobs) { for (final st in j.steps) { snap(st.docs); } }
    for (final h in hubs.values) { snap(h.manuals); }
    for (final g in TreeStore.i.groups) { snap(g.docs); }
    final at = {for (final d in ds) d: docs.indexOf(d)};
    for (final d in ds) { docs.remove(d); }
    for (final t in titles) { _rewriteRefs(t, (_) => null); }
    changed();
    return (
      undo: () {
        final order = at.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
        for (final e in order) { docs.insert(e.value.clamp(0, docs.length), e.key); }
        for (final e in snaps.entries) { e.key..clear()..addAll(e.value); }
        TreeStore.i.save();
        changed();
      },
      finalize: () async { for (final d in ds) { await io.deleteDocFile(d.path); } },
    );
  }

  void _rewriteRefs(String title, String? Function(String) f) {
    List<String> fix(List<String> l) => [for (final r in l) if (docBase(r) != title) r else if (f(r) != null) f(r)!];
    for (final j in jobs) {
      for (final s in j.steps) {
        final n = fix(s.docs);
        s.docs..clear()..addAll(n);
      }
    }
    for (final h in hubs.values) {
      final n = fix(h.manuals);
      h.manuals..clear()..addAll(n);
    }
    var tree = false;
    for (final g in TreeStore.i.groups) {
      final n = fix(g.docs);
      if (n.length != g.docs.length || n.join() != g.docs.join()) tree = true;
      g.docs..clear()..addAll(n);
    }
    if (tree) TreeStore.i.save();
  }
}

/// Open a document reference ("Title" or "Title p.12"): PDFs in-app, others in the system app.
/// PDFs open in the in-app pdfx viewer; anything else via the phone's open-with chooser.
Future<void> openDoc(BuildContext c, String ref) async {
  await DocStore.i.ensureLoaded(); // v2.9 lazy start-up
  if (!c.mounted) return;
  final d = DocStore.i.byRef(ref);
  if (d == null) { snack(c, 'Document not in the library any more'); return; }
  if (d.isPdf) { go(c, DocViewerScreen(doc: d, page: docPage(ref))); return; }
  if (kIsWeb) { snack(c, 'DEMO (web): ${d.kind} files open in the phone\'s own app'); return; }
  if (!await io.docFileExists(d.path)) { if (c.mounted) snack(c, 'File missing on this phone'); return; }
  final p = await io.materialiseDoc(d.path, '${d.title}.${d.type}');
  final r = await OpenFilex.open(p);
  if (r.type != ResultType.done && c.mounted) snack(c, r.type == ResultType.noAppToOpen ? 'No app on this phone opens .${d.type} files' : 'Couldn\'t open: ${r.message}');
}

Future<void> shareDoc(BuildContext c, DocRec d) async {
  try {
    final XFile x;
    if (kIsWeb) {
      final b = d.path.startsWith('asset:') ? (await rootBundle.load(d.path.substring(6))).buffer.asUint8List() : null;
      if (b == null) { if (c.mounted) snack(c, 'DEMO (web): sharing works on the phone'); return; }
      x = XFile.fromData(b, name: '${d.title}.${d.type}', mimeType: 'application/pdf');
    } else {
      x = XFile(await io.materialiseDoc(d.path, '${d.title}.${d.type}'));
    }
    await SharePlus.instance.share(ShareParams(files: [x], title: d.title));
  } catch (_) {
    if (c.mounted) snack(c, 'Couldn\'t share this document');
  }
}

Future<void> renameDoc(BuildContext c, DocRec d) async {
  final t = TextEditingController(text: d.title);
  final v = await showPanelDialog<String>(
      context: c,
      builder: (x) => PanelDialog(title: const Text('Rename document'), content: TextField(key: const Key('doc_rename'), controller: t, autofocus: true), actions: [
            TextButton(onPressed: () => Navigator.pop(x), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(x, t.text.trim()), child: const Text('Save')),
          ]));
  if (v != null && v.isNotEmpty && v != d.title) DocStore.i.rename(d, v);
}

Future<void> editTags(BuildContext c, DocRec d) async {
  final t = TextEditingController(text: d.tags.join(', '));
  final v = await showPanelDialog<String>(
      context: c,
      builder: (x) => PanelDialog(title: const Text('Tags'), content: TextField(controller: t, autofocus: true, decoration: const InputDecoration(hintText: 'e.g. alarms, drawings, safety')), actions: [
            TextButton(onPressed: () => Navigator.pop(x), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(x, t.text), child: const Text('Save')),
          ]));
  if (v == null) return;
  d.tags..clear()..addAll(v.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty));
  DocStore.i.changed();
}

Future<void> deleteDoc(BuildContext c, DocRec d) async {
  final uses = jobs.fold<int>(0, (a, j) => a + j.steps.where((s) => s.docs.any((r) => docBase(r) == d.title)).length);
  final ok = await showPanelDialog<bool>(
      context: c,
      builder: (x) => PanelDialog(
              title: const Text('Delete document?'),
              content: Text('"${d.title}" will be removed from this phone${d.assets.isEmpty ? '' : ', unlinked from ${d.assets.length} machine${d.assets.length == 1 ? '' : 's'}'}${uses == 0 ? '' : ' and removed from $uses job step${uses == 1 ? '' : 's'}'}. This can\'t be undone.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Cancel')),
                FilledButton(key: const Key('doc_delete_ok'), style: FilledButton.styleFrom(backgroundColor: AppColors.danger), onPressed: () => Navigator.pop(x, true), child: const Text('Delete')),
              ]));
  if (ok == true) {
    await DocStore.i.delete(d);
    if (c.mounted) snack(c, 'Deleted "${d.title}"');
  }
}

Widget docMenu(BuildContext c, DocRec d, {VoidCallback? onDeleted}) => PopupMenuButton<String>(
    key: Key('doc_menu_${d.id}'),
    tooltip: 'Document options',
    icon: const Icon(Icons.more_vert),
    onSelected: (v) async {
      switch (v) {
        case 'rename': await renameDoc(c, d);
        case 'link':
          final s = await pickAssets(c, Set.of(d.assets), title: 'Machines for this document');
          if (s != null) { d.assets..clear()..addAll(s); DocStore.i.changed(); }
        case 'tags': await editTags(c, d);
        case 'share': await shareDoc(c, d);
        case 'sb_share' || 'sb_backup': await handleShareBackup(c, v, () => ShareTarget.doc(d));
        case 'delete':
          await deleteDoc(c, d);
          if (!DocStore.i.docs.contains(d)) onDeleted?.call();
      }
    },
    itemBuilder: (_) => [
          const PopupMenuItem(value: 'rename', child: ListTile(leading: Icon(Icons.drive_file_rename_outline), title: Text('Rename'))),
          const PopupMenuItem(value: 'link', child: ListTile(leading: Icon(Icons.precision_manufacturing), title: Text('Link machines'))),
          const PopupMenuItem(value: 'tags', child: ListTile(leading: Icon(Icons.sell), title: Text('Tags'))),
          const PopupMenuItem(value: 'share', child: ListTile(leading: Icon(Icons.attach_file), title: Text('Share file'), subtitle: Text('The original document'))),
          ...shareBackupEntries(),
          const PopupMenuItem(value: 'delete', child: ListTile(leading: Icon(Icons.delete_outline, color: AppColors.danger), title: Text('Delete'))),
        ]);

String docSubtitle(DocRec d) => [
      '${d.kind} · ${fmtSize(d.size)} · ${fmtDate(d.date)}',
      if (d.assets.isNotEmpty) '${d.assets.length} machine${d.assets.length == 1 ? '' : 's'}',
      if (d.tags.isNotEmpty) d.tags.map((t) => '#$t').join(' '),
    ].join(' · ');

Widget docTile(BuildContext c, DocRec d, {Widget? trailing, SelectionController<String>? sel}) => ListCard(
    selection: sel, selectionId: d.id,
    key: Key('doc_${d.id}'), icon: docIcon(d), color: docColour(d), title: d.title, subtitle: docSubtitle(d), trailing: trailing ?? docMenu(c, d), onTap: () => openDoc(c, d.title));

/// Pick a library document (or import a new one). Returns the document title.
Future<String?> pickDoc(BuildContext c, {String title = 'Link a document', String? assetId}) => showAppSheet<String>(context: c, size: PanelSize.full, title: title, builder: (_) => _DocPicker(assetId: assetId));

class _DocPicker extends StatefulWidget {
  final String? assetId;
  const _DocPicker({this.assetId});
  @override
  State<_DocPicker> createState() => _DocPickerState();
}

class _DocPickerState extends State<_DocPicker> {
  String q = '';
  @override
  Widget build(BuildContext c) {
    final all = DocStore.i.docs.where((d) => q.isEmpty || '${d.title} ${d.tags.join(' ')}'.toLowerCase().contains(q)).toList();
    if (widget.assetId != null) all.sort((a, b) => (b.assets.contains(widget.assetId) ? 1 : 0) - (a.assets.contains(widget.assetId) ? 1 : 0));
    return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.75),
        child: ListView(shrinkWrap: true, children: [
          Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: AppSearchField(hint: 'Search documents', onChanged: (v) => setState(() => q = v.toLowerCase()))),
          ListCard(key: const Key('doc_import_new'), icon: Icons.upload_file, color: AppColors.accent, title: 'Import from phone…', subtitle: 'PDF, Word, Excel, text or images', onTap: () async {
            final r = await DocStore.i.importFiles(c, assetId: widget.assetId);
            if (r.isNotEmpty && c.mounted) Navigator.pop(c, r.first.title);
          }),
          ListCard(key: const Key('doc_scan_new'), icon: Icons.document_scanner, color: AppColors.ref, title: 'Create PDF from images', subtitle: 'Camera or gallery pages → one A4 PDF', onTap: () async {
            final d = await createPdfFromImages(c, assetId: widget.assetId);
            if (d != null && c.mounted) Navigator.pop(c, d.title);
          }),
          for (final d in all) ListCard(icon: docIcon(d), color: docColour(d), title: d.title, subtitle: docSubtitle(d), onTap: () => Navigator.pop(c, d.title)),
          if (all.isEmpty) const EmptyState('No matching documents', icon: Icons.search_off),
          const SizedBox(height: Space.l),
        ]));
  }
}

/// Ref ▸ Docs sub-tab (also used standalone as the "PDF library").
class DocsTab extends StatefulWidget {
  final bool embedded;
  const DocsTab({super.key, this.embedded = false});
  @override
  State<DocsTab> createState() => _DocsTabState();
}

class _DocsTabState extends State<DocsTab> {
  String q = '', kind = 'All';
  Future<void> Function()? fin;
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: DocStore.i,
      builder: (c, _) {
        final s = DocStore.i;
        final list = s.docs.where((d) => (kind == 'All' || d.kind == kind) && (q.isEmpty || '${d.title} ${d.tags.join(' ')} ${d.type}'.toLowerCase().contains(q))).toList();
        Widget mk(SelectionController<String> sel) => ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
          Appear(0, 
              child: HeroHeader(section: true, 
                  eyebrow: 'Library on this phone',
                  title: 'Documents',
                  subtitle: 'Manuals, drawings and sheets. PDFs open in the app, offline',
                  icon: Icons.folder_open,
                  color: AppColors.ref,
                  stats: [HeroStat('documents', value: s.docs.length), HeroStat('PDFs', value: s.docs.where((d) => d.isPdf).length), HeroStat('stored', text: fmtSize(s.totalBytes))],
                  quick: [
                    HeroQuick('Import file', Icons.upload_file, () => s.importFiles(c)),
                    HeroQuick('PDF from images', Icons.document_scanner, () => createPdfFromImages(c)),
                    HeroQuick('Tables', Icons.menu_book, () => refSub.value = 0),
                  ],
                  bottom: AppSearchField(hint: 'Search titles and tags', onChanged: (v) => setState(() => q = v.toLowerCase())))),
          if (widget.embedded) const RefSubBar(),
          if (io.docsMock) const Banner2('DEMO (web): imported files stay in memory until reload. On the phone they\'re copied into the app\'s storage.', icon: Icons.info_outline),
          Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xs),
              child: Row(children: [
                Expanded(child: PrimaryButton('Import file', key: const Key('doc_import'), icon: Icons.upload_file, onPressed: () => s.importFiles(c))),
                const SizedBox(width: Space.s),
                Expanded(child: SecondaryButton('PDF from images', key: const Key('doc_scan'), icon: Icons.document_scanner, onPressed: () => createPdfFromImages(c))),
              ])),
          FilterBar([
            for (final k in docKinds) AppFilterChip(k, key: Key('docf_$k'), count: k == 'All' ? s.docs.length : s.docs.where((d) => d.kind == k).length, color: AppColors.ref, selected: kind == k, onSelected: (_) => setState(() => kind = k)),
          ]),
          if (!s.loaded) const Padding(padding: EdgeInsets.all(Space.xl), child: Center(child: CircularProgressIndicator())),
          if (s.loaded && s.docs.isEmpty) ListEmpty(icon: Icons.folder_off, color: AppColors.ref, title: 'No documents yet', hint: 'Import PDFs, Word or Excel files from your phone.', action: 'Import file', onAction: () => s.importFiles(c))
          else if (s.loaded && list.isEmpty) ListEmpty.noMatch(color: AppColors.ref, what: 'documents', onAction: () => setState(() => kind = 'All')),
          for (final d in list) docTile(c, d, sel: sel),
        ]);
        return SelectionHost<String>(builder: (c, sel) {
          sel.prune(s.docs.map((d) => d.id));
          List<DocRec> picked() => [for (final d in s.docs) if (sel.has(d.id)) d];
          final actions = <SelAction>[
            SelAction('share', 'Share', Icons.share, () async {
              final l = picked();
              final v = await pickOption(c, 'Share ${l.length} document${l.length == 1 ? '' : 's'}', shareOpts, color: AppColors.ref);
              if (v != null && c.mounted) await handleShareBackup(c, v, () => ShareTarget('doc', l.length == 1 ? l.first.title : '${l.length} documents', docs: l, section: 'docs'));
            }),
            SelAction('delete', 'Delete', Icons.delete_outline, () {
              final l = picked();
              bulkDelete<String>(c, sel, noun: 'document', count: l.length,
                  detail: 'The files are removed from this phone and unlinked from machines and job steps. You can undo for a few seconds after.',
                  run: () async { final r = s.removeMany(l); fin = r.finalize; return r.undo; },
                  finalize: () async { await fin?.call(); });
            }, danger: true),
          ];
          final bar2 = sel.active ? selectionAppBar<String>(c, sel, all: () => [for (final d in list) d.id]) : null;
          final bottom = sel.active ? SelectionActionBar(actions: actions) : null;
          final b2 = mk(sel);
          if (widget.embedded) return sel.active ? Scaffold(appBar: bar2, bottomNavigationBar: bottom, body: b2) : b2;
          return Scaffold(appBar: bar2 ?? bar('Documents'), bottomNavigationBar: bottom, body: b2);
        });
      });
}

/// Back-compat entry points used by older screens.
class PdfLibraryScreen extends StatelessWidget {
  const PdfLibraryScreen({super.key});
  @override
  Widget build(BuildContext c) => const DocsTab();
}

class PdfViewerScreen extends StatelessWidget {
  final String title;
  final int page;
  const PdfViewerScreen({super.key, required this.title, this.page = 1});
  @override
  Widget build(BuildContext c) => FutureBuilder<void>(
      future: DocStore.i.ensureLoaded(), // v2.9 lazy start-up: the library may still be loading
      builder: (_, snap) {
        if (snap.connectionState != ConnectionState.done) return Scaffold(appBar: bar(title), body: const Center(child: CircularProgressIndicator()));
        final d = DocStore.i.byRef(title);
        if (d == null) return Scaffold(appBar: bar(title), body: const EmptyState('Document not in the library any more', icon: Icons.folder_off));
        return DocViewerScreen(doc: d, page: page);
      });
}
