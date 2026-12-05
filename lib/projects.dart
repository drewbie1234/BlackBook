// v1.6 – Project part lists: projects with items (from Parts or quick-add), status, qty, supplier/RS, notes, photos, docs. Persisted locally.
import 'save_file.dart';
import 'export_docs.dart' show projectExport;
import 'export_ui.dart';
import 'me.dart' show meName;
import 'add_content.dart';
import 'share_menu.dart';
import 'selection.dart';
import 'share_bundle.dart' show ShareTarget;
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'asset_edit.dart';
import 'data.dart';
import 'docs.dart';
import 'ds.dart';
import 'hub.dart' show confirm, askQty, JobScreen, StepActions;
import 'main.dart' show bar, go, searchRs;
import 'parts.dart';
import 'photos.dart';

const itemStatuses = ['needed', 'ordered', 'received'];
const statusColours = {'needed': Color(0xFFFF8A65), 'ordered': Color(0xFF4FC3F7), 'received': Color(0xFF66BB6A)};
const statusIcons = {'needed': Icons.radio_button_unchecked, 'ordered': Icons.local_shipping, 'received': Icons.check_circle};
const projColour = Color(0xFF9575CD);

class ProjItem {
  final String id;
  String name, partNo, supplier, rs, notes, status;
  String? partId;
  int qty;
  final List<Photo> photos;
  final List<String> docs;
  final List<ContentItem> info;
  ProjItem({required this.id, required this.name, this.partNo = '', this.supplier = '', this.rs = '', this.notes = '', this.status = 'needed', this.partId, this.qty = 1, List<Photo>? photos, List<String>? docs, List<ContentItem>? info})
      : info = info ?? [], photos = photos ?? [], docs = docs ?? [];
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'partNo': partNo, 'supplier': supplier, 'rs': rs, 'notes': notes, 'status': status, 'partId': partId, 'qty': qty, 'photos': [for (final p in photos) photoToJson(p)], 'docs': docs, 'info': infoToJson(info)};
  factory ProjItem.fromJson(Map j) => ProjItem(
      id: j['id'], name: j['name'] ?? '', partNo: j['partNo'] ?? '', supplier: j['supplier'] ?? '', rs: j['rs'] ?? '', notes: j['notes'] ?? '', status: j['status'] ?? 'needed', partId: j['partId'], qty: j['qty'] ?? 1,
      photos: [for (final p in (j['photos'] ?? []) as List) photoFromJson(p)], docs: List<String>.from(j['docs'] ?? []), info: infoFromJson(j['info']));
  PartRec? get part => partId == null ? null : PartsStore.i.parts.where((p) => p.id == partId).firstOrNull;
  ImageProvider? get thumb => photos.isNotEmpty ? photos.first.thumb : (part?.photos.isNotEmpty ?? false) ? part!.photos.first.thumb : null;
}

class Project {
  final String id;
  String name, desc;
  DateTime? due;
  final Set<String> assets;
  final List<ProjItem> items;
  final List<String> jobIds;
  final DateTime created;
  final List<ContentItem> info;
  Project({required this.id, required this.name, this.desc = '', this.due, Set<String>? assets, List<ProjItem>? items, List<String>? jobIds, DateTime? created, List<ContentItem>? info})
      : info = info ?? [], assets = assets ?? {}, items = items ?? [], jobIds = jobIds ?? [], created = created ?? DateTime.now();
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'desc': desc, 'due': due?.toIso8601String(), 'assets': assets.toList(), 'items': [for (final i in items) i.toJson()], 'jobIds': jobIds, 'created': created.toIso8601String(), 'info': infoToJson(info)};
  factory Project.fromJson(Map j) => Project(
      id: j['id'], name: j['name'], desc: j['desc'] ?? '', due: j['due'] == null ? null : DateTime.tryParse(j['due']), assets: Set<String>.from(j['assets'] ?? []),
      items: [for (final i in (j['items'] ?? []) as List) ProjItem.fromJson(i)], jobIds: List<String>.from(j['jobIds'] ?? []), created: DateTime.tryParse(j['created'] ?? ''), info: infoFromJson(j['info']));
  int count(String s) => items.where((i) => i.status == s).length;
  int get qty => items.fold(0, (a, i) => a + i.qty);
  double get progress => items.isEmpty ? 0 : count('received') / items.length;
}

class ProjectStore extends ChangeNotifier {
  static final i = ProjectStore._();
  ProjectStore._();
  static const _k = 'fixit_projects_v1';
  final projects = <Project>[];

  Future<void>? _loading;
  /// v2.9 lazy start-up: load once (deferred until after the first frame); callers that need the data await this.
  Future<void> ensureLoaded() => _loading ??= load();

  Future<void> load() async {
    final s = (await SharedPreferences.getInstance()).getString(_k);
    projects.clear();
    if (s != null) {
      try {
        projects.addAll([for (final j in jsonDecode(s) as List) Project.fromJson(j)]);
      } catch (_) {}
    } else {
      _seed();
    }
    notifyListeners();
  }

  void _seed() {
    String pid(String no) => PartsStore.i.parts.where((p) => p.partNo == no).map((p) => p.id).firstOrNull ?? '';
    ProjItem fromPart(String no, int q, String st) {
      final p = PartsStore.i.parts.where((p) => p.partNo == no).firstOrNull;
      return ProjItem(id: 'I$no', name: p?.desc ?? no, partNo: no, partId: pid(no).isEmpty ? null : pid(no), qty: q, status: st, supplier: p == null ? '' : 'Stores', rs: p?.rs ?? '');
    }
    projects.addAll([
      Project(id: 'PR1', name: 'Fixture rebuild (DEMO)', desc: 'Rebuild of the Cell 1 grinding fixture: new clamps, fasteners and air fittings.', due: DateTime.now().add(const Duration(days: 12)), assets: {'DEMO-A101'}, items: [
        ProjItem(id: 'I1', name: 'M8 × 25 cap screw A2', partNo: 'M8x25 A2', qty: 20, supplier: 'RS', status: 'ordered', notes: 'Stainless, DIN 912'),
        ProjItem(id: 'I2', name: 'M8 washer A2', partNo: 'M8 A2 washer', qty: 20, supplier: 'RS', status: 'needed'),
        ProjItem(id: 'I3', name: '6 mm push-fit elbow', partNo: 'PL6-M5', qty: 4, supplier: 'RS', status: 'received', photos: [demo('pneumatic_cyl', 'Old fitting')]),
        fromPart('6204-2RS', 2, 'needed'),
      ]),
      Project(id: 'PR2', name: 'Cell 2 coolant upgrade (DEMO)', desc: 'Swap the coolant filters and add level sensing on the Cell 2 grinders.', due: DateTime.now().add(const Duration(days: 30)), assets: {'DEMO-C2G1'}, items: [
        ProjItem(id: 'I5', name: 'Coolant filter element', partNo: 'CF-25', qty: 3, supplier: 'Stores', status: 'ordered'),
        ProjItem(id: 'I6', name: 'Level sensor, PNP', partNo: 'LS-PNP-24', qty: 1, supplier: 'RS', status: 'needed', notes: 'Check thread size before ordering'),
      ]),
    ]);
  }

  Future<void> save({bool strict = false}) async {
    final ok = await (await SharedPreferences.getInstance()).setString(_k, jsonEncode([for (final p in projects) p.toJson()]));
    if (!ok && strict) throw StateError('Could not save projects');
  }
  void changed() { save(); notifyListeners(); }
  Project? byId(String id) => projects.where((p) => p.id == id).firstOrNull;
}

String _d(DateTime d) => fmtDate(d);
String dueText(Project p) {
  if (p.due == null) return 'No due date';
  final days = DateTime(p.due!.year, p.due!.month, p.due!.day).difference(DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day)).inDays;
  return days < 0 ? 'Overdue ${-days} d' : days == 0 ? 'Due today' : 'Due in $days d · ${_d(p.due!)}';
}

// ───────────────────────── Export ─────────────────────────
String _csvCell(String s) => s.contains(RegExp('[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
String projectCsv(Project p) => [
      ['Item', 'Part no', 'Qty', 'Status', 'Supplier', 'RS no', 'Notes'].join(','),
      for (final i in p.items) [i.name, i.partNo, '${i.qty}', i.status, i.supplier, i.rs, i.notes].map(_csvCell).join(','),
    ].join('\n');
String projectText(Project p) => [
      p.name,
      if (p.desc.isNotEmpty) p.desc,
      if (p.due != null) 'Due ${_d(p.due!)}',
      if (p.assets.isNotEmpty) 'Machines: ${p.assets.map((id) => assets.where((a) => a.id == id).map((a) => a.name).firstOrNull ?? id).join(', ')}',
      '',
      for (final i in p.items) '• ${i.qty} × ${i.name}${i.partNo.isEmpty ? '' : ' (${i.partNo})'} [${i.status}]${i.supplier.isEmpty ? '' : ' · ${i.supplier}'}${i.rs.isEmpty ? '' : ' · RS ${i.rs}'}',
      '',
      '${p.items.length} items · ${p.qty} pcs · ${p.count('received')} received',
    ].join('\n');

Future<void> shareProject(BuildContext c, Project p) async {
  final k = await showAppSheet<String>(
      context: c,
      title: 'Share or export',
      builder: (x) => ListView(shrinkWrap: true, children: [
            ListCard(key: const Key('share_text'), icon: Icons.notes, color: AppColors.ref, title: 'Share as text', subtitle: 'Message, email, notes', onTap: () => Navigator.pop(x, 'text')),
            ListCard(key: const Key('share_csv'), icon: Icons.table_chart, color: AppColors.parts, title: 'Export CSV', subtitle: 'Opens in Excel or Sheets', onTap: () => Navigator.pop(x, 'csv')),
            ListCard(icon: Icons.copy, color: AppColors.me, title: 'Copy text', onTap: () => Navigator.pop(x, 'copy')),
            const SizedBox(height: Space.l),
          ]));
  if (k == null || !c.mounted) return;
  try {
    if (k == 'text') await SharePlus.instance.share(ShareParams(text: projectText(p), subject: p.name));
    if (k == 'csv' && c.mounted) {
      await exportBytes(c, Uint8List.fromList(utf8.encode(projectCsv(p))), datedName(p.name, 'csv'), 'text/csv', title: 'Save or share the CSV');
    }
    if (k == 'copy') {
      await ShareClipboard.copy(projectText(p));
      if (c.mounted) snack(c, 'Copied the part list');
    }
  } catch (_) {
    if (c.mounted) snack(c, 'Couldn\'t share on this device');
  }
}

class ShareClipboard {
  static Future<void> copy(String s) => Clipboard.setData(ClipboardData(text: s));
}

// ───────────────────────── Projects list ─────────────────────────
class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({super.key});
  @override
  State<ProjectsScreen> createState() => _ProjectsState();
}

class _ProjectsState extends State<ProjectsScreen> {
  String q = '';
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: ProjectStore.i,
      builder: (c, _) {
        final s = ProjectStore.i;
        final all = s.projects.expand((p) => p.items).toList();
        final list = s.projects.where((p) => q.isEmpty || '${p.name} ${p.desc} ${p.items.map((i) => '${i.name} ${i.partNo}').join(' ')}'.toLowerCase().contains(q)).toList();
        return SelectionHost<String>(builder: (c, sel) {
        sel.prune(s.projects.map((p) => p.id));
        List<Project> picked() => [for (final p in s.projects) if (sel.has(p.id)) p];
        final actions = <SelAction>[
          SelAction('share', 'Share', Icons.share, () async {
            final l = picked();
            final v = await pickOption(c, 'Share ${l.length} project${l.length == 1 ? '' : 's'}', const [Opt('sb_share', 'Share', Icons.share, key: Key('menu_share')), Opt('sb_backup', 'Back up items', Icons.save_alt, sub: 'Save a .blackbook', key: Key('menu_backup'))], color: projColour);
            if (v != null && c.mounted) await handleShareBackup(c, v, () => ShareTarget('project', l.length == 1 ? l.first.name : '${l.length} projects', projects: l, section: 'projects'));
          }),
          SelAction('delete', 'Delete', Icons.delete_outline, () {
            final l = picked();
            final n = l.fold<int>(0, (a, p) => a + p.items.length);
            bulkDelete<String>(c, sel, noun: 'project', count: l.length,
                detail: 'The ${l.length == 1 ? 'project' : 'projects'} and $n item${n == 1 ? '' : 's'} will be deleted. You can undo straight after.',
                run: () async {
                  final at = {for (final p in l) p: s.projects.indexOf(p)};
                  for (final p in l) { s.projects.remove(p); }
                  s.changed();
                  return () {
                    final order = at.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
                    for (final e in order) { s.projects.insert(e.value.clamp(0, s.projects.length), e.key); }
                    s.changed();
                  };
                });
          }, danger: true),
        ];
        return Scaffold(
            bottomNavigationBar: sel.active ? SelectionActionBar(actions: actions) : null,
            appBar: sel.active ? selectionAppBar<String>(c, sel, all: () => [for (final p in list) p.id]) : bar('Project part lists', actions: [ShareBackupMenu(key: const Key('section_menu'), level: ShareLevel.section, section: 'projects', target: () => ShareTarget.section('projects'))]),
            body: ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
              Appear(0,
                  child: HeroHeader(section: true, 
                      eyebrow: 'Projects',
                      title: 'Part lists',
                      subtitle: 'What you need, what\'s ordered, what\'s arrived',
                      icon: Icons.list_alt,
                      color: projColour,
                      stats: [HeroStat('projects', value: s.projects.length), HeroStat('items', value: all.length), HeroStat('to order', value: all.where((i) => i.status == 'needed').length), HeroStat('received', value: all.where((i) => i.status == 'received').length)],
                      bottom: AppSearchField(hint: 'Search projects and items', onChanged: (v) => setState(() => q = v.toLowerCase())))),
              Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.s), child: PrimaryButton('New project', key: const Key('proj_new'), icon: Icons.add, onPressed: () async {
                final p = await editProject(c);
                if (p != null && c.mounted) go(c, ProjectScreen(id: p.id));
              })),
              if (list.isEmpty) const EmptyState('No projects yet', icon: Icons.list_alt),
              for (final p in list) projectCard(c, p, sel: sel),
            ]));
        });
      });
}

final _noSel = ValueNotifier<int>(0);

Widget projectCard(BuildContext c, Project p, {SelectionController<String>? sel}) => ListenableBuilder(
    listenable: sel ?? _noSel,
    builder: (c, _) {
      final selecting = sel?.active ?? false, on = selecting && sel!.has(p.id);
      return _projectCard(c, p, sel, selecting, on);
    });

Widget _projectCard(BuildContext c, Project p, SelectionController<String>? sel, bool selecting, bool on) => Card(
    key: Key('proj_${p.id}'),
    margin: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 5),
    clipBehavior: Clip.antiAlias,
    color: on ? selectedTint(c) : null,
    shape: on ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.m), side: const BorderSide(color: AppColors.accent, width: 2)) : null,
    child: InkWell(
        onTap: selecting ? () => sel!.toggle(p.id) : () => go(c, ProjectScreen(id: p.id)),
        onLongPress: sel == null ? null : selecting ? () => sel.toggle(p.id) : () { selectHaptic(); sel.enter(p.id); },
        child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, Space.m, Space.xs, Space.m),
            child: Row(children: [
              if (selecting) SelectTick(on),
              SizedBox(
                  width: 48,
                  height: 48,
                  child: Stack(alignment: Alignment.center, children: [
                    CircularProgressIndicator(value: p.progress, strokeWidth: 4, color: statusColours['received'], backgroundColor: projColour.withValues(alpha: 0.2)),
                    Text('${(p.progress * 100).round()}%', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                  ])),
              const SizedBox(width: Space.m),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 2),
                Text('${p.items.length} items · ${p.qty} pcs · ${dueText(p)}', style: TextStyle(color: Theme.of(c).colorScheme.onSurfaceVariant, fontSize: 13)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, children: [
                  for (final st in itemStatuses)
                    if (p.count(st) > 0) _miniStatus(st, p.count(st)),
                ]),
              ])),
              selecting ? const SizedBox(width: Space.s) : projectMenu(c, p),
            ]))));

Widget _miniStatus(String st, int n) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(color: statusColours[st]!.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20), border: Border.all(color: statusColours[st]!.withValues(alpha: 0.5))),
    child: Text('$n $st', style: TextStyle(fontSize: 12, color: statusColours[st], fontWeight: FontWeight.w700)));

Widget projectMenu(BuildContext c, Project p, {bool pop = false}) => PopupMenuButton<String>(
    key: Key('proj_menu_${p.id}'),
    onSelected: (k) async {
      final s = ProjectStore.i;
      switch (k) {
        case 'edit': await editProject(c, p: p);
        case 'share': await shareProject(c, p);
        case 'export': await exportDocFlow(c, () => projectExport(p, author: meName.value));
        case 'email': await quickEmail(c, () => projectExport(p, author: meName.value));
        case 'sb_share' || 'sb_backup': await handleShareBackup(c, k, () => ShareTarget.project(p));
        case 'job': await startJobFromProject(c, p);
        case 'delete':
          if (await confirm(c, 'Delete project?', '"${p.name}" and its ${p.items.length} items will be deleted.', 'Delete')) {
            final idx = s.projects.indexOf(p);
            s.projects.remove(p);
            s.changed();
            if (pop && c.mounted) Navigator.pop(c);
            if (c.mounted) {
              ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('Deleted "${p.name}"'), action: SnackBarAction(label: 'Undo', onPressed: () { s.projects.insert(idx, p); s.changed(); })));
            }
          }
      }
    },
    itemBuilder: (_) => [
          const PopupMenuItem(value: 'edit', child: ListTile(leading: Icon(Icons.edit), title: Text('Edit project'))),
          const PopupMenuItem(value: 'job', child: ListTile(leading: Icon(Icons.build), title: Text('Start job from project'))),
          const PopupMenuItem(value: 'export', child: ListTile(leading: Icon(Icons.picture_as_pdf), title: Text('Export PDF / Word / Excel'))),
          const PopupMenuItem(value: 'email', key: Key('proj_quick_email'), child: ListTile(leading: Icon(Icons.forward_to_inbox), title: Text('Quick email'))),
          const PopupMenuItem(value: 'share', child: ListTile(leading: Icon(Icons.ios_share), title: Text('Share CSV / text'))),
          ...shareBackupEntries(),
          const PopupMenuItem(value: 'delete', child: ListTile(leading: Icon(Icons.delete_outline, color: AppColors.danger), title: Text('Delete'))),
        ]);

/// Create or edit a project (name, description, linked machines, due date).
Future<Project?> editProject(BuildContext c, {Project? p}) async {
  final name = TextEditingController(text: p?.name ?? ''), desc = TextEditingController(text: p?.desc ?? '');
  final machines = <String>{...?p?.assets};
  DateTime? due = p?.due;
  final ok = await showAppSheet<bool>(
      context: c,
      size: PanelSize.half, title: p == null ? 'New project' : 'Edit project',
      builder: (x) => StatefulBuilder(
          builder: (x, set) => Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                TextField(key: const Key('proj_name'), controller: name, autofocus: p == null, decoration: const InputDecoration(labelText: 'Project name *', prefixIcon: Icon(Icons.list_alt))),
                const SizedBox(height: Space.m),
                TextField(controller: desc, minLines: 1, maxLines: 4, decoration: const InputDecoration(labelText: 'Description', prefixIcon: Icon(Icons.notes))),
                const SizedBox(height: Space.m),
                Wrap(spacing: Space.s, runSpacing: Space.s, children: [
                  SecondaryButton(due == null ? 'Due date' : 'Due ${_d(due!)}', expand: false, icon: Icons.event, onPressed: () async {
                    final d = await showDatePicker(context: x, initialDate: due ?? DateTime.now().add(const Duration(days: 7)), firstDate: DateTime(2020), lastDate: DateTime(2035));
                    if (d != null) set(() => due = d);
                  }),
                  if (due != null) TertiaryButton('Clear date', onPressed: () => set(() => due = null)),
                  SecondaryButton(machines.isEmpty ? 'Link machines' : '${machines.length} machine${machines.length == 1 ? '' : 's'}', expand: false, icon: Icons.precision_manufacturing, onPressed: () async {
                    final s = await pickAssets(x, machines, title: 'Machines for this project');
                    if (s != null) set(() => machines..clear()..addAll(s));
                  }),
                ]),
                if (machines.isNotEmpty) Padding(padding: const EdgeInsets.only(top: Space.s), child: machineChips(x, machines)),
                const SizedBox(height: Space.l),
                PrimaryButton(p == null ? 'Create project' : 'Save', key: const Key('proj_save'), icon: Icons.check, onPressed: () => name.text.trim().isEmpty ? snack(x, 'Give the project a name') : Navigator.pop(x, true)),
              ]))));
  if (ok != true) return null;
  final s = ProjectStore.i;
  final out = p ?? Project(id: 'PR${DateTime.now().microsecondsSinceEpoch}', name: '');
  out
    ..name = name.text.trim()
    ..desc = desc.text.trim()
    ..due = due;
  out.assets..clear()..addAll(machines);
  if (p == null) s.projects.insert(0, out);
  s.changed();
  return out;
}

// ───────────────────────── Project page ─────────────────────────
class ProjectScreen extends StatefulWidget {
  final String id;
  final double initialScroll;
  const ProjectScreen({super.key, required this.id, this.initialScroll = 0});
  @override
  State<ProjectScreen> createState() => _ProjectScreenState();
}

class _ProjectScreenState extends State<ProjectScreen> {
  String filter = 'all';
  late final sc = ScrollController(initialScrollOffset: widget.initialScroll);
  @override
  void dispose() { sc.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: ProjectStore.i,
      builder: (c, _) {
        final s = ProjectStore.i;
        final p = s.byId(widget.id);
        if (p == null) return Scaffold(appBar: bar('Project'), body: const EmptyState('This project was deleted'));
        final shown = [for (var k = 0; k < p.items.length; k++) if (filter == 'all' || p.items[k].status == filter) k];
        return Scaffold(
            appBar: bar(p.name, actions: [ projectMenu(c, p, pop: true)]),
            body: ListView(controller: sc, padding: const EdgeInsets.only(bottom: Space.xl), children: [
              HeroHeader(
                  eyebrow: 'Project · ${dueText(p)}',
                  title: p.name,
                  subtitle: p.desc.isEmpty ? null : p.desc,
                  icon: Icons.list_alt,
                  color: projColour,
                  stats: [HeroStat('items', value: p.items.length), HeroStat('pcs', value: p.qty), HeroStat('needed', value: p.count('needed')), HeroStat('ordered', value: p.count('ordered')), HeroStat('received', value: p.count('received'))]),
              if (p.assets.isNotEmpty)
                Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, 0), child: InkWell(onTap: () => editProject(c, p: p), child: machineChips(c, p.assets))),
              Padding(
                  padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, 0),
                  child: ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: p.progress, minHeight: 8, color: statusColours['received'], backgroundColor: projColour.withValues(alpha: 0.18)))),
              Padding(
                  padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, 0),
                  child: PrimaryButton('Start job from project', key: const Key('proj_start_job'), icon: Icons.build, onPressed: () => startJobFromProject(c, p))),
              SizedBox(
                  height: 56,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0), children: [
                    for (final f in ['all', ...itemStatuses])
                      Padding(
                          padding: const EdgeInsets.only(right: Space.xs),
                          child: ChoiceChip(
                              avatar: f == 'all' ? null : Icon(statusIcons[f], size: 18, color: statusColours[f]),
                              label: Text(f == 'all' ? 'All ${p.items.length}' : '${f[0].toUpperCase()}${f.substring(1)} ${p.count(f)}'),
                              selected: filter == f,
                              onSelected: (_) => setState(() => filter = f))),
                  ])),
              InformationSection(slots: InfoSlots(extra: p.info), onChanged: () async => ProjectStore.i.changed()),
              SectionCard(
                  key: const Key('proj_items'),
                  icon: Icons.inventory_2,
                  title: 'Items',
                  accent: AppColors.parts,
                  action: AddButton('item', key: const Key('proj_add_item'), color: AppColors.parts, onPressed: () => addProjectItem(c, p)),
                  children: [
                    if (shown.isEmpty) EmptyState(p.items.isEmpty ? 'No items yet. Add from Parts or quick add.' : 'Nothing $filter', icon: Icons.inventory_2),
                    for (final k in shown) _itemTile(c, p, k),
                  ]),
              _linkedJobs(c, p),
            ]));
      });

  Widget _itemTile(BuildContext c, Project p, int k) {
    final it = p.items[k];
    final s = ProjectStore.i;
    final col = statusColours[it.status]!;
    return InkWell(
        key: Key('item_${it.id}'),
        onTap: () => go(c, ProjItemScreen(projectId: p.id, itemId: it.id)),
        child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, Space.s, 0, Space.s),
            child: Row(children: [
              thumbOr(it.thumb, Icons.inventory_2, AppColors.parts, size: 48),
              const SizedBox(width: Space.m),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(it.name, style: const TextStyle(fontWeight: FontWeight.w700), maxLines: 2, overflow: TextOverflow.ellipsis),
                Text([if (it.partNo.isNotEmpty) it.partNo, if (it.supplier.isNotEmpty) it.supplier, if (it.photos.isNotEmpty || it.docs.isNotEmpty) '${it.photos.length + it.docs.length} attached'].join(' · '),
                    style: TextStyle(fontSize: 12.5, color: Theme.of(c).colorScheme.onSurfaceVariant), maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                InkWell(
                    key: Key('status_${it.id}'),
                    borderRadius: BorderRadius.circular(20),
                    onTap: () { it.status = itemStatuses[(itemStatuses.indexOf(it.status) + 1) % 3]; s.changed(); },
                    child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: col.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20), border: Border.all(color: col.withValues(alpha: 0.55))),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(statusIcons[it.status], size: 15, color: col), const SizedBox(width: 4), Text(it.status, style: TextStyle(color: col, fontWeight: FontWeight.w700, fontSize: 12.5))]))),
              ])),
              InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () async {
                    final q = await askQty(c, it.name, it.qty);
                    if (q != null) { it.qty = q; s.changed(); }
                  },
                  child: Container(
                      constraints: const BoxConstraints(minWidth: 52, minHeight: 48),
                      alignment: Alignment.center,
                      child: Text('×${it.qty}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, fontFeatures: AppText.tabular)))),
              PopupMenuButton<String>(
                  key: Key('item_menu_${it.id}'),
                  onSelected: (m) async {
                    switch (m) {
                      case 'edit': go(c, ProjItemScreen(projectId: p.id, itemId: it.id));
                      case 'up': p.items.insert(k - 1, p.items.removeAt(k)); s.changed();
                      case 'down': p.items.insert(k + 1, p.items.removeAt(k)); s.changed();
                      case 'rs': searchRs(it.rs.isNotEmpty && !it.rs.startsWith('DEMO') ? it.rs : '${it.partNo} ${it.name}'.trim());
                      case 'delete':
                        p.items.removeAt(k);
                        s.changed();
                        ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('Removed "${it.name}"'), action: SnackBarAction(label: 'Undo', onPressed: () { p.items.insert(k, it); s.changed(); })));
                    }
                  },
                  itemBuilder: (_) => [
                        const PopupMenuItem(value: 'edit', child: ListTile(leading: Icon(Icons.edit), title: Text('Edit item'))),
                        if (k > 0) const PopupMenuItem(value: 'up', child: ListTile(leading: Icon(Icons.arrow_upward), title: Text('Move up'))),
                        if (k < p.items.length - 1) const PopupMenuItem(value: 'down', child: ListTile(leading: Icon(Icons.arrow_downward), title: Text('Move down'))),
                        const PopupMenuItem(value: 'rs', child: ListTile(leading: Icon(Icons.shopping_cart), title: Text('Search RS'))),
                        const PopupMenuItem(value: 'delete', child: ListTile(leading: Icon(Icons.delete_outline, color: AppColors.danger), title: Text('Remove'))),
                      ]),
            ])));
  }
}

Widget _linkedJobs(BuildContext c, Project p) {
  final col = AppColors.section['Job history'] ?? AppColors.jobs;
  return SectionCard(
      key: const Key('proj_jobs'),
      icon: Icons.build,
      title: 'Jobs from this project',
      accent: col,
      children: [
        if (p.jobIds.isEmpty) const EmptyState('No jobs yet. Use "Start job from project".', icon: Icons.build),
        for (final id in p.jobIds)
          if (jobs.where((j) => j.id == id).firstOrNull case final j?)
            ListCard(
                key: Key('pj_${j.id}'),
                icon: Icons.build,
                color: col,
                title: '${j.id} ${j.title}',
                subtitle: () { final u = usage(j, p); return '${j.date} · ${j.steps.length} step${j.steps.length == 1 ? '' : 's'} · ${u.itemsUsed}/${u.items} items used'; }(),
                onTap: () => go(c, JobScreen(job: j)))
          else
            ListTile(dense: true, leading: const Icon(Icons.history), title: Text(id), subtitle: const Text('Not available: jobs aren\'t saved between app restarts yet')),
      ]);
}

/// Add an item: from Parts (with qty) or quick-add wizard.
Future<void> addProjectItem(BuildContext c, Project p) async {
  final k = await showAppSheet<String>(
      context: c,
      title: 'Add an item',
      builder: (x) => ListView(shrinkWrap: true, children: [
            ListCard(key: const Key('item_from_parts'), icon: Icons.inventory_2, color: AppColors.parts, title: 'From Parts', subtitle: 'Pick a part you already have', onTap: () => Navigator.pop(x, 'parts')),
            ListCard(key: const Key('item_quick'), icon: Icons.bolt, color: AppColors.accent, title: 'Quick add', subtitle: 'Step by step, skip what you don\'t know', onTap: () => Navigator.pop(x, 'quick')),
            const SizedBox(height: Space.l),
          ]));
  if (k == null || !c.mounted) return;
  final s = ProjectStore.i;
  if (k == 'parts') {
    final part = await _pickPart(c);
    if (part == null || !c.mounted) return;
    final q = await askQty(c, part.desc, 1);
    if (q == null) return;
    p.items.add(ProjItem(id: 'I${DateTime.now().microsecondsSinceEpoch}', name: part.desc, partNo: part.partNo, partId: part.id, qty: q, rs: part.rs, supplier: part.location.isEmpty ? 'Stores' : 'Stores · ${part.location}'));
    s.changed();
  } else {
    final it = await Navigator.push<ProjItem>(c, MaterialPageRoute(builder: (_) => const ItemWizard()));
    if (it != null) { p.items.add(it); s.changed(); }
  }
}

Future<PartRec?> _pickPart(BuildContext c) => showAppSheet<PartRec>(
    context: c,
    size: PanelSize.full, title: 'Pick a part',
    builder: (x) {
      var q = '';
      return StatefulBuilder(
          builder: (x, set) => ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(x).size.height * 0.75),
              child: ListView(shrinkWrap: true, children: [
                Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: AppSearchField(hint: 'Part no, description, RS…', onChanged: (v) => set(() => q = v.toLowerCase()))),
                for (final pr in PartsStore.i.parts.where((pr) => q.isEmpty || pr.hay.contains(q)).take(60))
                  ListCard(leading: thumbOr(pr.photos.isEmpty ? null : pr.photos.first.thumb, partIcons[pr.category] ?? Icons.inventory_2, partColours[pr.category] ?? AppColors.parts), color: AppColors.parts, title: pr.partNo, subtitle: pr.desc, onTap: () => Navigator.pop(x, pr)),
                const SizedBox(height: Space.l),
              ])));
    });

/// Quick-add wizard: Name (required) > Part no > Qty > Supplier/RS > Notes > Photo > Review.
class ItemWizard extends StatefulWidget {
  const ItemWizard({super.key});
  @override
  State<ItemWizard> createState() => _ItemWizardState();
}

class _ItemWizardState extends State<ItemWizard> {
  int step = 0;
  final name = TextEditingController(), no = TextEditingController(), supplier = TextEditingController(), rs = TextEditingController(), notes = TextEditingController();
  int qty = 1;
  Photo? photo;
  static const titles = ['What is it?', 'Part number', 'Quantity', 'Supplier / RS', 'Notes', 'Photo', 'Review'];
  int get last => titles.length - 1;
  void next() => setState(() => step++);
  void save() => Navigator.pop(context, ProjItem(id: 'I${DateTime.now().microsecondsSinceEpoch}', name: name.text.trim(), partNo: no.text.trim(), qty: qty, supplier: supplier.text.trim(), rs: rs.text.trim(), notes: notes.text.trim(), photos: [?photo]));

  Widget _body(BuildContext c) => switch (step) {
        0 => TextField(key: const Key('iw_name'), controller: name, autofocus: true, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Item name *', hintText: 'e.g. M6 × 20 cap screw')),
        1 => TextField(controller: no, autofocus: true, decoration: const InputDecoration(labelText: 'Part number', hintText: 'Manufacturer or stores number')),
        2 => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton.filledTonal(iconSize: 32, onPressed: qty > 1 ? () => setState(() => qty--) : null, icon: const Icon(Icons.remove)),
            Padding(padding: const EdgeInsets.symmetric(horizontal: Space.xl), child: Text('$qty', style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w800))),
            IconButton.filledTonal(iconSize: 32, onPressed: () => setState(() => qty++), icon: const Icon(Icons.add)),
          ]),
        3 => Column(children: [
            TextField(controller: supplier, autofocus: true, decoration: const InputDecoration(labelText: 'Supplier', hintText: 'RS, stores, local supplier…')),
            const SizedBox(height: Space.m),
            TextField(controller: rs, decoration: const InputDecoration(labelText: 'RS stock no', hintText: 'e.g. 123-4567')),
          ]),
        4 => TextField(controller: notes, autofocus: true, minLines: 3, maxLines: 6, decoration: const InputDecoration(labelText: 'Notes')),
        5 => Column(children: [
            if (photo != null) SizedBox(height: 200, child: PhotoThumb([photo!], 0, size: double.infinity)),
            const SizedBox(height: Space.m),
            SecondaryButton(photo == null ? 'Add a photo' : 'Change photo', icon: Icons.photo_camera, onPressed: () async {
              final p = await pickPhoto(c);
              if (p != null) setState(() => photo = p);
            }),
          ]),
        _ => Card(
            child: Column(children: [
            for (final r in [('Item', name.text), ('Part no', no.text), ('Qty', '$qty'), ('Supplier', supplier.text), ('RS no', rs.text), ('Notes', notes.text), ('Photo', photo == null ? '' : 'Yes')])
              ListTile(dense: true, title: Text(r.$2.isEmpty ? '—' : r.$2), subtitle: Text(r.$1)),
          ])),
      };

  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: bar('Quick add item'),
      body: ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
        HeroHeader(eyebrow: 'Step ${step + 1} of ${titles.length}', title: titles[step], subtitle: step == 0 ? 'Everything after this can be skipped' : null, icon: Icons.bolt, color: AppColors.parts),
        Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, 0), child: ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: (step + 1) / titles.length, minHeight: 6))),
        Padding(padding: const EdgeInsets.all(Space.l), child: _body(c)),
      ]),
      bottomNavigationBar: SafeArea(
          child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.m),
              child: Row(children: [
                if (step > 0) ...[IconButton.outlined(tooltip: 'Back', onPressed: () => setState(() => step--), icon: const Icon(Icons.arrow_back)), const SizedBox(width: Space.s)],
                if (step > 0 && step < last) ...[Expanded(child: SecondaryButton('Skip', key: const Key('iw_skip'), onPressed: next)), const SizedBox(width: Space.s)],
                Expanded(
                    flex: 2,
                    child: step == last
                        ? PrimaryButton('Add item', key: const Key('iw_save'), icon: Icons.check, onPressed: save)
                        : PrimaryButton('Next', key: const Key('iw_next'), icon: Icons.arrow_forward, onPressed: name.text.trim().isEmpty ? null : next)),
              ]))));
}

/// Item page: details, status, supplier/RS, notes, photos and docs.
class ProjItemScreen extends StatelessWidget {
  final String projectId, itemId;
  const ProjItemScreen({super.key, required this.projectId, required this.itemId});
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: ProjectStore.i,
      builder: (c, _) {
        final s = ProjectStore.i;
        final p = s.byId(projectId);
        final it = p?.items.where((i) => i.id == itemId).firstOrNull;
        if (p == null || it == null) return Scaffold(appBar: bar('Item'), body: const EmptyState('This item was removed'));
        Future<void> edit(String label, String value, void Function(String) set, {int lines = 1}) async {
          final t = TextEditingController(text: value);
          final v = await showPanelDialog<String>(
              context: c,
              builder: (x) => PanelDialog(title: Text(label), content: TextField(controller: t, autofocus: true, minLines: 1, maxLines: lines), actions: [
                    TextButton(onPressed: () => Navigator.pop(x), child: const Text('Cancel')),
                    FilledButton(onPressed: () => Navigator.pop(x, t.text.trim()), child: const Text('Save')),
                  ]));
          if (v != null) { set(v); s.changed(); }
        }

        Widget field(IconData ic, String label, String value, void Function(String) set) => ListTile(leading: Icon(ic), title: Text(value.isEmpty ? '—' : value), subtitle: Text(label), trailing: const Icon(Icons.edit, size: 20), onTap: () => edit(label, value, set));
        return Scaffold(
            appBar: bar(it.name),
            body: ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
              HeroHeader(eyebrow: p.name, title: it.name, subtitle: it.partNo.isEmpty ? null : it.partNo, icon: Icons.inventory_2, color: AppColors.parts, image: it.thumb, stats: [HeroStat('qty', value: it.qty), HeroStat('status', text: it.status), HeroStat('attached', value: it.photos.length + it.docs.length)]),
              Padding(
                  padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, 0),
                  child: SegmentedButton<String>(
                      key: const Key('item_status'),
                      segments: [for (final st in itemStatuses) ButtonSegment(value: st, icon: Icon(statusIcons[st]), label: Text(st))],
                      selected: {it.status},
                      onSelectionChanged: (v) { it.status = v.first; s.changed(); })),
              SectionCard(icon: Icons.info_outline, title: 'Details', accent: AppColors.parts, children: [
                field(Icons.label, 'Item name', it.name, (v) => it.name = v.isEmpty ? it.name : v),
                field(Icons.tag, 'Part number', it.partNo, (v) => it.partNo = v),
                ListTile(leading: const Icon(Icons.numbers), title: Text('${it.qty}'), subtitle: const Text('Quantity'), trailing: const Icon(Icons.edit, size: 20), onTap: () async {
                  final q = await askQty(c, it.name, it.qty);
                  if (q != null) { it.qty = q; s.changed(); }
                }),
                field(Icons.store, 'Supplier', it.supplier, (v) => it.supplier = v),
                field(Icons.shopping_cart, 'RS stock no', it.rs, (v) => it.rs = v),
                if (it.part != null) ListTile(leading: const Icon(Icons.link), title: Text(it.part!.partNo), subtitle: const Text('Linked part (Parts tab)')),
                Padding(
                    padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, Space.m),
                    child: SecondaryButton('Search RS', icon: Icons.open_in_new, onPressed: () => searchRs(it.rs.isNotEmpty && !it.rs.startsWith('DEMO') ? it.rs : '${it.partNo} ${it.name}'.trim()))),
              ]),
              InformationSection(slots: InfoSlots(getNote: () => it.notes, setNote: (v) => it.notes = v, photos: it.photos, docs: it.docs, extra: it.info), onChanged: () async => s.changed()),
            ]));
      });
}


// ───────────────────────── Project → job allocation ─────────────────────────
/// Step part key for a project item: `proj:<projectId>:<itemId>`.
String projKey(String projectId, String itemId) => 'proj:$projectId:$itemId';
bool isProjKey(String k) => k.startsWith('proj:');

ProjItem? projItemFor(String key) {
  if (!isProjKey(key)) return null;
  final p = key.split(':');
  if (p.length < 3) return null;
  return ProjectStore.i.byId(p[1])?.items.where((i) => i.id == p[2]).firstOrNull;
}

/// How many of [it] are allocated to steps of [j].
int allocated(Job j, ProjItem it) => j.projectId == null ? 0 : j.steps.fold(0, (a, s) => a + (s.parts[projKey(j.projectId!, it.id)] ?? 0));
int remaining(Job j, ProjItem it) => (it.qty - allocated(j, it)).clamp(0, it.qty);

/// Usage summary: items with any allocation, item count, pcs allocated, pcs total.
({int itemsUsed, int items, int qtyUsed, int qty}) usage(Job j, Project p) {
  var used = 0, q = 0;
  for (final it in p.items) {
    final a = allocated(j, it).clamp(0, it.qty);
    if (a > 0) used++;
    q += a;
  }
  return (itemsUsed: used, items: p.items.length, qtyUsed: q, qty: p.qty);
}

/// Max quantity a step may hold for [key] (current + what's still free); null = no cap.
int? capFor(Job? j, JobStep s, String key) {
  final it = projItemFor(key);
  if (j == null || it == null) return null;
  return remaining(j, it) + (s.parts[key] ?? 0);
}

Job? jobOfStep(JobStep s) => jobs.where((j) => j.steps.contains(s)).firstOrNull;
Project? projectOf(Job j) => j.projectId == null ? null : ProjectStore.i.byId(j.projectId!);

String _today() {
  final d = DateTime.now();
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

/// Create a job from a project: machine picker (preselected if exactly one), title = project name.
Future<Job?> startJobFromProject(BuildContext c, Project p) async {
  final m = await pickMachine(c, initial: p.assets.length == 1 ? p.assets.first : null, title: 'Job for "${p.name}" · which machine?');
  if (m == null || !c.mounted) return null;
  final j = Job(nextJobId(), m, p.name, '—', _today(), [JobStep('')], projectId: p.id, status: 'open');
  jobs.insert(0, j);
  p.jobIds.insert(0, j.id);
  ProjectStore.i.changed();
  await Navigator.push(c, MaterialPageRoute(builder: (_) => JobScreen(job: j)));
  ProjectStore.i.changed();
  return j;
}

/// Step '+ Add > Part' for project jobs: pick a remaining project item. Returns true if handled,
/// false to fall through to normal Parts / quick add, null if cancelled.
Future<bool?> addFromProject(BuildContext c, Job j, JobStep s) async {
  final p = projectOf(j);
  if (p == null) return false;
  final pick = await showAppSheet<Object>(
      context: c,
      size: PanelSize.full, title: 'Add a part to this step',
      builder: (x) {
        final free = [for (final it in p.items) if (remaining(j, it) > 0) it];
        return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(x).size.height * 0.75),
            child: ListView(shrinkWrap: true, children: [
              SectionLabel('From project list · ${p.name}', icon: Icons.list_alt, color: projColour),
              if (free.isEmpty) const EmptyState('Everything on the project list is allocated', icon: Icons.check_circle),
              for (final it in free)
                ListCard(
                    key: Key('from_proj_${it.id}'),
                    leading: thumbOr(it.thumb, Icons.inventory_2, projColour),
                    color: projColour,
                    title: it.name,
                    subtitle: [if (it.partNo.isNotEmpty) it.partNo, '${remaining(j, it)} of ${it.qty} left'].join(' · '),
                    trailing: Text('${remaining(j, it)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: projColour)),
                    onTap: () => Navigator.pop(x, it)),
              const SectionLabel('Other parts', icon: Icons.inventory_2),
              ListCard(key: const Key('other_parts'), icon: Icons.search, color: AppColors.parts, title: 'Parts list or quick add', subtitle: 'Not on the project list', onTap: () => Navigator.pop(x, 'other')),
              const SizedBox(height: Space.l),
            ]));
      });
  if (pick == null || !c.mounted) return null;
  if (pick == 'other') return false;
  final it = pick as ProjItem;
  final k = projKey(p.id, it.id);
  final cap = remaining(j, it) + (s.parts[k] ?? 0);
  final n = await askQty(c, '${it.name}\n${remaining(j, it)} left on the project list', (s.parts[k] ?? 0) + 1 > cap ? cap : (s.parts[k] ?? 0) + 1, max: cap);
  if (n == null) return null;
  if (n <= 0) { s.parts.remove(k); } else { s.parts[k] = n.clamp(0, cap); }
  return true;
}

/// Job page panel: transferred project items with allocated counts and progress.
Widget projectPartsPanel(BuildContext c, Job j, VoidCallback changed) {
  final p = projectOf(j);
  if (p == null) {
    return const Padding(padding: EdgeInsets.symmetric(horizontal: Space.l), child: Banner2('The linked project was deleted', icon: Icons.link_off));
  }
  final u = usage(j, p);
  return SectionCard(
      key: const Key('proj_parts_panel'),
      icon: Icons.list_alt,
      title: 'Project parts · ${u.itemsUsed}/${u.items} items used',
      accent: projColour,
      menu: [
        MenuAct('Open project', Icons.open_in_new, () => go(c, ProjectScreen(id: p.id))),
        if (j.steps.isNotEmpty) MenuAct('Allocate to step ${j.steps.length}', Icons.add_box, () => StepActions.part(c, j.steps.last, changed, assetId: j.assetId)),
      ],
      children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
            child: Row(children: [
              Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: u.qty == 0 ? 0 : u.qtyUsed / u.qty, minHeight: 8, color: projColour, backgroundColor: projColour.withValues(alpha: 0.18)))),
              const SizedBox(width: Space.s),
              Text('${u.qtyUsed}/${u.qty} pcs', style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: AppText.tabular)),
            ])),
        if (p.items.isEmpty) const EmptyState('The project list is empty', icon: Icons.inventory_2),
        for (final it in p.items)
          ListTile(
              key: Key('pp_${it.id}'),
              dense: true,
              leading: thumbOr(it.thumb, Icons.inventory_2, projColour, size: 40),
              title: Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(decoration: remaining(j, it) == 0 ? TextDecoration.lineThrough : null)),
              subtitle: Text('${allocated(j, it)} allocated · ${remaining(j, it)} left${it.partNo.isEmpty ? '' : ' · ${it.partNo}'}'),
              trailing: _alloc(allocated(j, it).clamp(0, it.qty), it.qty),
              onTap: () => go(c, ProjItemScreen(projectId: p.id, itemId: it.id))),
        Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, Space.m),
            child: SecondaryButton('Finish & update project', key: const Key('finish_proj'), icon: Icons.task_alt, onPressed: () async { await finishProjectJob(c, j); changed(); })),
      ]);
}

Widget _alloc(int a, int q) {
  final done = a >= q && q > 0;
  final col = done ? statusColours['received']! : (a > 0 ? projColour : Colors.grey);
  return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: col.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20), border: Border.all(color: col.withValues(alpha: 0.55))),
      child: Text('$a/$q', style: TextStyle(fontWeight: FontWeight.w800, color: col, fontFeatures: AppText.tabular)));
}

/// Finish: gentle reminder of unused items, and optionally mark used items received/used on the project.
Future<void> finishProjectJob(BuildContext c, Job j) async {
  final p = projectOf(j);
  if (p == null) return;
  final unused = [for (final it in p.items) if (remaining(j, it) > 0) it];
  final used = [for (final it in p.items) if (allocated(j, it) > 0) it];
  var mark = used.isNotEmpty;
  final ok = await showPanelDialog<bool>(
      context: c,
      builder: (x) => StatefulBuilder(
          builder: (x, set) => PanelDialog(
                  title: const Text('Finish job'),
                  content: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(unused.isEmpty ? 'Every item on "${p.name}" has been used.' : 'Still unused on the project list (nothing is changed for these):'),
                    for (final it in unused.take(8)) Padding(padding: const EdgeInsets.only(top: 4), child: Text('• ${remaining(j, it)} × ${it.name}', style: const TextStyle(fontWeight: FontWeight.w600))),
                    if (unused.length > 8) Text('…and ${unused.length - 8} more'),
                    if (used.isNotEmpty) ...[
                      const SizedBox(height: Space.m),
                      CheckboxListTile(
                          key: const Key('mark_used'),
                          contentPadding: EdgeInsets.zero,
                          value: mark,
                          onChanged: (v) => set(() => mark = v ?? false),
                          title: Text('Mark the ${used.length} used item${used.length == 1 ? '' : 's'} as received/used on the project')),
                    ],
                  ])),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Keep working')),
                    FilledButton(key: const Key('finish_ok'), onPressed: () => Navigator.pop(x, true), child: const Text('Finish')),
                  ])));
  if (ok != true) return;
  if (mark) {
    for (final it in used) {
      it.status = 'received';
    }
    ProjectStore.i.changed();
  }
  if (c.mounted) snack(c, mark ? '${used.length} item${used.length == 1 ? '' : 's'} marked received/used on "${p.name}"' : 'Job finished');
}
