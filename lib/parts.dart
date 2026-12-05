// Black Book parts: one searchable list across imported and hand-added parts.
// A part links to one or more assets; asset pages show their linked parts.
import 'share_bundle.dart';
import 'list_filter.dart';
import 'export_docs.dart' show partsExport;
import 'export_ui.dart';
import 'me.dart' show meName;
import 'projects.dart' show ProjectStore;
import 'add_content.dart';
import 'share_menu.dart';
import 'selection.dart';
import 'asset_edit.dart' show pickAssets;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'store.dart' show AppDb;
import 'main.dart';
import 'ds.dart';
import 'data.dart';
import 'hub.dart';
import 'screens.dart';
import 'part_wizard.dart';
export 'part_wizard.dart';

class PartRec {
  final String id;
  String partNo, desc, maker, rs, location, category, source;
  final Set<String> assetIds;
  final List<String> notes;
  final List<Photo> photos;
  final List<ContentItem> info;
  /// v2.35 optional stock you keep yourself: on hand and the reorder level.
  int? stock, minStock;
  bool get needsReorder => stock != null && minStock != null && stock! <= minStock!;
  PartRec(this.id, this.partNo, this.desc, this.maker, this.rs, this.location, this.category, {this.source = 'DEMO CSV', Set<String>? assets, List<String>? notes, List<Photo>? photos, List<ContentItem>? info, this.stock, this.minStock})
      : info = info ?? [], assetIds = assets ?? {}, notes = notes ?? [], photos = photos ?? [];
  String get hay => '$partNo $desc $maker $rs $location $category'.toLowerCase();
}

const partCategories = ['Bearings', 'Filters', 'Sensors', 'Electrical', 'Fuses', 'Belts & drives', 'Pneumatics', 'Hydraulics', 'Consumables', 'Seals'];
const partIcons = <String, IconData>{
  'Bearings': Icons.radio_button_checked, 'Filters': Icons.filter_alt, 'Sensors': Icons.sensors, 'Electrical': Icons.electrical_services, 'Fuses': Icons.power,
  'Belts & drives': Icons.settings, 'Pneumatics': Icons.air, 'Hydraulics': Icons.water_drop, 'Consumables': Icons.inventory_2, 'Seals': Icons.circle_outlined,
};
const partColours = <String, Color>{
  'Bearings': Color(0xFF9575CD), 'Filters': Color(0xFF4DD0E1), 'Sensors': Color(0xFF81C784), 'Electrical': Color(0xFFFFD54F), 'Fuses': Color(0xFFFF8A65),
  'Belts & drives': Color(0xFF90A4AE), 'Pneumatics': Color(0xFF64B5F6), 'Hydraulics': Color(0xFF4FC3F7), 'Consumables': Color(0xFFA1887F), 'Seals': Color(0xFFF06292),
};

class PartsStore extends ChangeNotifier {
  static final i = PartsStore();
  final parts = <PartRec>[..._seed()];
  void changed() => notifyListeners();
  List<PartRec> forAsset(String id) => parts.where((p) => p.assetIds.contains(id)).toList();
  PartRec add(PartRec p) { parts.insert(0, p); notifyListeners(); return p; }
}

// 30 realistic DEMO parts. Part and RS numbers are placeholders, not real stock numbers.
List<PartRec> _seed() {
  const g1 = ['DEMO-A101', 'DEMO-A102', 'DEMO-C2G1', 'DEMO-C2G2', 'DEMO-C2G3', 'DEMO-C3G1', 'DEMO-C3G2', 'DEMO-C3G3', 'DEMO-C4G1', 'DEMO-C4G2', 'DEMO-C4G3'];
  const wash = ['DEMO-A105', 'DEMO-A106', 'DEMO-C2W1', 'DEMO-C2W2', 'DEMO-C3W1', 'DEMO-C3W2', 'DEMO-C4W1', 'DEMO-C4W2'];
  const edm = ['DEMO-A002', 'DEMO-E2', 'DEMO-E3'];
  const old = ['DEMO-A001', 'DEMO-CG2', 'DEMO-CG3', 'DEMO-CG4'];
  const laser = ['DEMO-A004', 'DEMO-L2'];
  const gantry = ['DEMO-A003', 'DEMO-C4R1'];
  var n = 0;
  PartRec p(String no, String d, String m, String cat, String loc, Iterable<String> a, {String note = ''}) =>
      PartRec('P${(++n).toString().padLeft(3, '0')}', no, '$d (DEMO)', m, 'DEMO-${(100 + n * 37).toString().padLeft(3, '0')}-${(1000 + n * 113) % 10000}', loc, cat, assets: a.toSet(), notes: note.isEmpty ? [] : [note]);
  final l = [
    p('6204-2RS', 'Deep groove ball bearing 20×47×14, sealed', 'SKF', 'Bearings', 'Stores A1-03', wash, note: 'Wash pump motor DE bearing'),
    p('6205-2Z', 'Deep groove ball bearing 25×52×15, shielded', 'SKF', 'Bearings', 'Stores A1-04', [...old]),
    p('6306-2RS', 'Deep groove ball bearing 30×72×19', 'FAG', 'Bearings', 'Stores A1-07', ['DEMO-CG3', 'DEMO-CG4']),
    p('7014-ACD/P4A', 'Angular contact spindle bearing (matched pair)', 'SKF', 'Bearings', 'Spindle cabinet', g1.take(4), note: 'Order as matched pair only'),
    p('UCP205', 'Pillow block bearing unit 25 mm', 'NSK', 'Bearings', 'Stores A2-01', ['DEMO-A004', 'DEMO-L2']),
    p('HC-10-25', 'Coolant filter bag 25 µm', 'Generic', 'Filters', 'Cell store shelf 2', [...g1], note: 'Change weekly or at 1.5 bar ΔP'),
    p('WS-FLT-100', 'Wash station filter cartridge 100 µm', 'Generic', 'Filters', 'Cell store shelf 3', wash),
    p('EDM-RES-12', 'Deionising resin cartridge 12 l', 'Generic', 'Filters', 'EDM bay', edm),
    p('AF30-03', 'Air filter element 5 µm', 'SMC', 'Filters', 'Stores B1-02', [...gantry, 'DEMO-A107']),
    p('HF-10-HP', 'Hydraulic return filter 10 µm', 'Parker', 'Filters', 'Stores B1-05', old),
    p('IFM-IE5287', 'Inductive proximity sensor M12 PNP NO', 'ifm', 'Sensors', 'Stores C1-01', [...wash, 'DEMO-A107']),
    p('IFM-IG5594', 'Inductive proximity sensor M18 PNP NO', 'ifm', 'Sensors', 'Stores C1-02', g1.take(6)),
    p('SICK-WL12', 'Photoelectric retro-reflective sensor', 'SICK', 'Sensors', 'Stores C1-04', [...gantry]),
    p('PT-0-10B', 'Pressure transmitter 0–10 bar 4–20 mA', 'WIKA', 'Sensors', 'Stores C1-06', [...wash, ...edm]),
    p('PT100-6X150', 'PT100 probe 6×150 mm, 3-wire', 'Generic', 'Sensors', 'Stores C1-08', [...g1.take(3), ...laser]),
    p('3RT2015-1BB41', 'Contactor 7 A AC-3, 24 V DC coil', 'Siemens', 'Electrical', 'Stores D1-01', [...wash, ...old]),
    p('3RT2026-1BB40', 'Contactor 25 A AC-3, 24 V DC coil', 'Siemens', 'Electrical', 'Stores D1-02', old),
    p('3RV2011-1JA10', 'Motor protection breaker 7–10 A', 'Siemens', 'Electrical', 'Stores D1-04', [...wash, 'DEMO-CG3'], note: 'Set to motor FLC'),
    p('PSU-24-10', '24 V DC power supply 10 A DIN rail', 'Phoenix Contact', 'Electrical', 'Stores D2-01', [...laser, ...gantry]),
    p('RLY-2CO-24', 'Interface relay 2 C/O 24 V DC with base', 'Finder', 'Electrical', 'Stores D2-03', [...edm, ...wash]),
    p('BS88-32A', 'Fuse BS88 32 A gG', 'Eaton', 'Fuses', 'Stores D3-01', old),
    p('10X38-6A', 'Cartridge fuse 10×38 6 A gG', 'Mersen', 'Fuses', 'Stores D3-02', [...edm, ...laser]),
    p('20MM-2A-T', 'Glass fuse 20 mm 2 A time-lag', 'Littelfuse', 'Fuses', 'Stores D3-03', [...g1.take(4), 'DEMO-A103']),
    p('SPZ-1000', 'V-belt SPZ 1000 Lw', 'Gates', 'Belts & drives', 'Stores E1-01', old),
    p('HTD-8M-1200-30', 'Timing belt HTD 8M 1200 × 30 mm', 'Gates', 'Belts & drives', 'Stores E1-03', gantry, note: 'Z axis drive belt'),
    p('VUVG-L14-M52', 'Solenoid valve 5/2 monostable 24 V', 'Festo', 'Pneumatics', 'Stores F1-01', [...wash, 'DEMO-A107']),
    p('SY5120-5DZ', 'Solenoid valve 5/2 single, 24 V DC', 'SMC', 'Pneumatics', 'Stores F1-02', gantry),
    p('KQ2L06-01', 'Push-fit elbow 6 mm × G1/8', 'SMC', 'Pneumatics', 'Stores F1-05', [...wash, ...gantry]),
    p('OR-30X3-NBR', 'O-ring 30 × 3 NBR 70', 'Generic', 'Seals', 'Stores G1-01', [...wash, ...old]),
    p('EDM-GUIDE-05', 'Ceramic guide 0.5 mm', 'Demo', 'Consumables', 'EDM bay drawer 1', edm, note: 'Check bore with pin gauge'),
    p('EDM-TUBE-05', 'Brass tube electrode 0.5 mm × 400', 'Generic', 'Consumables', 'EDM bay drawer 2', edm),
    p('WHL-400-50', 'Grinding wheel 400×50×127 (DEMO spec)', 'Generic', 'Consumables', 'Wheel store', [...old, ...g1.take(2)]),
  ];
  for (final x in l) {
    final f = _partPhoto[x.partNo];
    if (f != null) x.photos.add(Photo(asset: 'assets/parts/$f.jpg', label: 'DEMO photo'));
  }
  return l;
}

/// DEMO part photos (Wikimedia Commons, public domain / CC0 – see docs/demo-image-credits.md).
const _partPhoto = {
  '6204-2RS': 'bearing', '6205-2Z': 'bearing', '6306-2RS': 'bearing_b', '7014-ACD/P4A': 'bearing_b', 'UCP205': 'bearing',
  'HC-10-25': 'filter', 'WS-FLT-100': 'filter', 'EDM-RES-12': 'filter', 'AF30-03': 'filter', 'HF-10-HP': 'filter',
  '3RT2015-1BB41': 'contactor', '3RT2026-1BB40': 'contactor_b', '3RV2011-1JA10': 'contactor_b', 'RLY-2CO-24': 'relay',
  'BS88-32A': 'fuse', '10X38-6A': 'fuse', '20MM-2A-T': 'fuse', 'SPZ-1000': 'chain', 'HTD-8M-1200-30': 'gear',
  'VUVG-L14-M52': 'solenoid', 'SY5120-5DZ': 'solenoid', 'KQ2L06-01': 'fitting', 'OR-30X3-NBR': 'oring', 'WHL-400-50': 'wheel',
};

// ---------------- Parts tab ----------------
class PartsTab extends StatefulWidget {
  const PartsTab({super.key});
  @override
  State<PartsTab> createState() => _PartsTabState();
}

class _PartsTabState extends State<PartsTab> {
  final q = TextEditingController();
  String? cat;
  bool linkedOnly = false, rsOnly = false;
  final st = PartsStore.i;
  final f = ListFilters.shot ?? ListFilters();
  List<FilterDim> get dims => [
        const FilterDim('machine', 'Machine', Icons.precision_manufacturing),
        FilterDim('job', 'Used in a job', Icons.build, {for (final j in jobs) if (j.steps.any((s) => s.parts.isNotEmpty)) j.id: '${j.id} ${j.title}'}),
        FilterDim('project', 'In project', Icons.list_alt, {for (final p in ProjectStore.i.projects) p.id: p.name}),
        FilterDim('category', 'Category', Icons.category, {for (final k in partCategories) k: k}),
      ];
  bool reorderOnly = false;

  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: st,
      builder: (_, _) {
        final s = q.text.trim().toLowerCase();
        final list = st.parts.where((p) => (s.isEmpty || p.hay.contains(s)) && (cat == null || p.category == cat) && (!linkedOnly || p.assetIds.isNotEmpty) && (!rsOnly || p.rs.isNotEmpty) && (!reorderOnly || p.needsReorder) && f.ok('category', [p.category]) && f.ok('machine', p.assetIds) && f.ok('job', jobsUsingPart(p.id)) && f.ok('project', [for (final pr in ProjectStore.i.projects) if (pr.items.any((i) => i.partId == p.id)) pr.id])).toList();
        return SelectionHost<String>(builder: (c, sel) {
        sel.prune(st.parts.map((p) => p.id));
        List<PartRec> picked() => [for (final p in st.parts) if (sel.has(p.id))  p];
        final actions = <SelAction>[
          SelAction('share', 'Share', Icons.share, () async {
            final v = await pickOption(c, 'Share ${sel.count} parts', shareOpts, color: AppColors.parts);
            if (v != null && c.mounted) await handleShareBackup(c, v, () => partsTarget(picked()));
          }),
          SelAction('export', 'Export', Icons.picture_as_pdf, () { final l = picked(); exportDocFlow(c, () => partsExport(l.length == 1 ? l.first.partNo : 'Selected parts', l, author: meName.value)); }),
          SelAction('link', 'Link machine', Icons.link, () async {
            final l = picked();
            final v = await pickAssets(c, <String>{}, title: 'Link machines to ${l.length} parts');
            if (v == null || v.isEmpty) return;
            for (final p in l) { p.assetIds.addAll(v.where((a) => !p.assetIds.contains(a))); }
            st.changed();
            await AppDb.i.save();
            sel.exit();
            if (c.mounted) snack(c, 'Linked ${v.length} machine${v.length == 1 ? '' : 's'} to ${l.length} part${l.length == 1 ? '' : 's'}');
          }),
          SelAction('delete', 'Delete', Icons.delete_outline, () {
            final l = picked();
            final inSops = l.where((p) => sopStepsUsingPart(p.id) > 0).length;
            bulkDelete<String>(c, sel, noun: 'part', count: l.length,
                detail: 'They are removed from Parts and unlinked from their machines. Jobs that used them keep their quantities.${inSops == 0 ? '' : ' $inSops ${inSops == 1 ? 'is' : 'are'} listed on SOP steps, which will show a missing part.'} You can undo straight after, or restore from Settings › Recently deleted for 7 days.',
                run: () async => trashPartsBulk(l));
          }, danger: true),
        ];
        final extras = <SelAction>[
          if (sel.count == 1) SelAction('options', 'Options for this part', Icons.more_horiz, () { final p = picked().first; sel.exit(); partOptions(c, p); }),
          if (sel.count == 1) SelAction('quick', 'Quick actions (use on a job, copy, RS)', Icons.bolt, () { final p = picked().first; sel.exit(); partActions(c, p); }),
        ];
        return Scaffold(
            bottomNavigationBar: sel.active ? SelectionActionBar(actions: actions) : null,
            appBar: sel.active ? selectionAppBar<String>(c, sel, all: () => [for (final p in list) p.id], extras: extras) : topBar(c, 'Parts', menu: cat == null ? ShareBackupMenu(key: const Key('section_menu'), level: ShareLevel.section, section: 'parts', target: () => ShareTarget.section('parts')) : ShareBackupMenu(key: const Key('section_menu'), level: ShareLevel.group, section: 'parts', tooltip: 'Category: share & backup', target: () => ShareTarget.partCategory(cat!)), addLabel: 'Add part', onAdd: () async {
                final p = await newPart(c);
                if (p != null && c.mounted) go(c, PartScreen(part: p));
              }, more: [
                BarAction('export', 'Export this list (PDF / Word / Excel)', Icons.picture_as_pdf, () => exportDocFlow(c, () => partsExport(cat ?? (f.isEmpty ? 'All parts' : 'Parts (filtered)'), list, author: meName.value))),
                BarAction('email', 'Quick email this list', Icons.forward_to_inbox, () => quickEmail(c, () => partsExport(cat ?? (f.isEmpty ? 'All parts' : 'Parts (filtered)'), list, author: meName.value))),
                BarAction('csv', 'Import parts CSV', Icons.upload_file, () => go(c, const PartsImportScreen())),
              ]),
            body: Column(children: [
              HeroHeader(section: true, eyebrow: 'Stores & spares', title: 'Parts', subtitle: 'Your imported and hand-added parts, linked to machines', icon: Icons.inventory_2, color: AppColors.parts, quick: [
                HeroQuick('Add part', Icons.add, () async { final p = await newPart(c); if (p != null && c.mounted) go(c, PartScreen(part: p)); }, key: const Key('hq_new_part')),
                HeroQuick('Import CSV', Icons.upload_file, () => go(c, const PartsImportScreen()), key: const Key('hq_csv')),
                HeroQuick('Export list', Icons.picture_as_pdf, () => exportDocFlow(c, () => partsExport(cat ?? (f.isEmpty ? 'All parts' : 'Parts (filtered)'), list, author: meName.value)), key: const Key('hq_export')),
              ], stats: [
                HeroStat('parts', value: st.parts.length),
                HeroStat('linked', value: st.parts.where((p) => p.assetIds.isNotEmpty).length),
                HeroStat('categories', value: st.parts.map((p) => p.category).toSet().length),
              ], bottom: AppSearchField(key: const Key('parts_search'), controller: q, onChanged: (_) => setState(() {}), hint: 'Part no, description, maker, RS, location', trailing: [filterButton(c, f, dims, () => setState(() {}))])),
              FilterBar([
                AppFilterChip('All', key: const Key('partf_all'), count: st.parts.length, color: AppColors.parts, selected: cat == null && !linkedOnly && !rsOnly && !reorderOnly, onSelected: (_) => setState(() { reorderOnly = false; cat = null; linkedOnly = false; rsOnly = false; })),
                AppFilterChip('Linked to a machine', color: AppColors.parts, selected: linkedOnly, onSelected: (v) => setState(() => linkedOnly = v)),
                AppFilterChip('Has RS no', color: AppColors.parts, selected: rsOnly, onSelected: (v) => setState(() => rsOnly = v)),
                AppFilterChip('Needs reorder', key: const Key('partf_reorder'), icon: Icons.production_quantity_limits, count: st.parts.where((p) => p.needsReorder).length, color: const Color(0xFFFF8A65), selected: reorderOnly, onSelected: (v) => setState(() => reorderOnly = v)),
              ]),
              activeFilterChips(f, dims, () => setState(() {})),
              Expanded(
                  child: list.isEmpty
                      ? (st.parts.isEmpty
                          ? ListEmpty(icon: Icons.inventory_2, color: AppColors.parts, title: 'No parts yet', hint: 'Add parts by hand or import your stores CSV.', action: 'Add part', onAction: () async { final p = await newPart(c); if (p != null && c.mounted) go(c, PartScreen(part: p)); })
                          : ListEmpty.noMatch(color: AppColors.parts, what: 'parts', onAction: () => setState(() { reorderOnly = false; cat = null; linkedOnly = false; rsOnly = false; q.clear(); f.clear(); })))
                      : ListView.builder(padding: const EdgeInsets.only(bottom: Space.xl), itemCount: list.length + 1, itemBuilder: (_, i) => i == 0 ? SectionLabel('Parts', count: list.length) : partTile(c, list[i - 1], fixed: true, sel: sel))),
            ]));
        });
      });
}

/// v2.39: several parts at once (multi-select Share).
ShareTarget partsTarget(List<PartRec> ps) => ShareTarget('part', ps.length == 1 ? '${ps.first.partNo} ${ps.first.desc}' : '${ps.length} parts', parts: ps);

/// v2.39: delete several parts the way a single delete does (SOP steps left as they are); returns the undo.
Future<Future<void> Function()> trashPartsBulk(List<PartRec> ps) async {
  final at = {for (final p in ps) p: PartsStore.i.parts.indexOf(p)};
  final trashed = <TrashItem>[];
  for (final p in ps) {
    PartsStore.i.parts.remove(p);
    final t = TrashItem(DateTime.now(), part: p);
    Trash.i.add(t);
    trashed.add(t);
  }
  PartsStore.i.changed();
  await AppDb.i.save();
  return () async {
    final order = at.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    for (final e in order) { PartsStore.i.parts.insert(e.value.clamp(0, PartsStore.i.parts.length), e.key); }
    for (final t in trashed) { Trash.i.remove(t); }
    PartsStore.i.changed();
    await AppDb.i.save();
  };
}

Widget partTile(BuildContext c, PartRec p, {Widget? trailing, bool fixed = false, SelectionController<String>? sel}) {
  final col = partColours[p.category] ?? AppColors.accent;
  return ListCard(
      fixed: fixed,
      selection: sel,
      selectionId: p.id,
      key: Key('part_${p.id}'),
      leading: thumbOr(p.photos.isEmpty ? null : p.photos.first.thumb, partIcons[p.category] ?? Icons.inventory_2, col, size: 48),
      icon: partIcons[p.category] ?? Icons.inventory_2,
      color: col,
      title: p.desc,
      subtitle: '${p.partNo} · ${p.maker} · ${p.location}${p.assetIds.isEmpty ? '' : ' · ${p.assetIds.length} machine${p.assetIds.length == 1 ? '' : 's'}'}',
      tags: [
        if (p.needsReorder) RowTag('Reorder · ${p.stock} left', const Color(0xFFFF8A65), key: Key('part_tag_reorder_${p.id}'), icon: Icons.production_quantity_limits)
        else if (p.stock != null) RowTag('${p.stock} in stock', const Color(0xFF81C784), icon: Icons.inventory),
      ],
      onLongPress: () => partActions(c, p),
      trailing: trailing ?? optionsButton(key: Key('card_menu_${p.id}'), tooltip: 'Part options', size: 20, onPressed: () => partOptions(c, p)),
      onTap: () => go(c, PartScreen(part: p)));
}

/// Step-by-step add-part wizard.
Future<PartRec?> newPart(BuildContext c, {String? assetId}) => Navigator.push<PartRec>(c, MaterialPageRoute(builder: (_) => PartWizard(assetId: assetId)));

/// Pick a part to link to an asset (or add a new one). Returns null if cancelled.
Future<void> linkPart(BuildContext c, String assetId) async {
  final st = PartsStore.i;
  final v = await showAppSheet<String>(
      context: c,
      size: PanelSize.full, title: 'Link a part',
      builder: (_) {
        var q = '';
        return StatefulBuilder(builder: (x, set) => ListView(key: const Key('panel_list'), children: [
              Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: AppSearchField(hint: 'Part no, description, RS…', onChanged: (v) => set(() => q = v.toLowerCase()))),
              ListCard(key: const Key('link_part_new'), icon: Icons.add_box, color: AppColors.accent, title: 'New part…', subtitle: 'Step-by-step, only the part number is required', onTap: () => Navigator.pop(x, '+')),
              ListCard(icon: Icons.upload_file, color: AppColors.ref, title: 'Import a parts CSV', subtitle: 'Map your stores columns', onTap: () => Navigator.pop(x, 'csv')),
              const SectionLabel('Parts', icon: Icons.inventory_2),
              for (final p in st.parts.where((p) => !p.assetIds.contains(assetId) && (q.isEmpty || p.hay.contains(q))).take(80))
                ListCard(leading: thumbOr(p.photos.isEmpty ? null : p.photos.first.thumb, partIcons[p.category] ?? Icons.inventory_2, partColours[p.category] ?? AppColors.parts, size: 44), color: partColours[p.category] ?? AppColors.parts, title: p.desc, subtitle: '${p.partNo} · ${p.location}', onTap: () => Navigator.pop(x, p.id)),
              const SizedBox(height: Space.l),
            ]));
      });
  if (v == null || !c.mounted) return;
  if (v == 'csv') return go(c, const PartsImportScreen());
  if (v == '+') { await newPart(c, assetId: assetId); return; }
  st.parts.firstWhere((p) => p.id == v).assetIds.add(assetId);
  st.changed();
}

// ---------------- Part detail ----------------
class PartScreen extends StatelessWidget {
  final PartRec part;
  const PartScreen({super.key, required this.part});
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: PartsStore.i,
      builder: (_, _) {
        final p = part;
        final col = partColours[p.category] ?? AppColors.accent;
        Widget field(String l, String v, {String? key}) => ListTile(
            dense: true,
            title: Text(l, style: AppText.section),
            subtitle: Text(v.isEmpty ? '—' : v, style: const TextStyle(fontSize: 16)),
            trailing: EditButton(tooltip: 'Edit $l', onPressed: () async {
              if (key == 'stock') { await editStock(c, p); return; }
              final t = await askText(c, 'Edit $l', initial: v, ok: 'Save', scan: const {'no': 'partNo', 'rs': 'partNo', 'loc': 'location', 'maker': 'text'}[key]);
              if (t == null) return;
              switch (key) {
                case 'no': p.partNo = t;
                case 'maker': p.maker = t;
                case 'rs': p.rs = t;
                case 'loc': p.location = t;
              }
              PartsStore.i.changed();
            }));
        final linked = assets.where((a) => p.assetIds.contains(a.id)).toList();
        void rs() => searchRs(p.rs.isNotEmpty && !p.rs.startsWith('DEMO') ? p.rs : '${p.partNo} ${p.maker}');
        Future<void> link() => linkMachines(c, p);
        return Scaffold(
            bottomNavigationBar: BottomActions(
                secondary: SecondaryButton('Link machine', key: const Key('part_link'), icon: Icons.link, onPressed: link),
                primary: PrimaryButton('Search RS', key: const Key('part_rs'), icon: Icons.shopping_cart, onPressed: rs)),
            appBar: bar(p.partNo, actions: [
              optionsButton(key: const Key('part_menu'), tooltip: 'Part options', onPressed: () => partOptions(c, p, onPage: true)),
            ]),
            body: ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
              HeroHeader(
                  eyebrow: '${p.category} · ${p.source}',
                  title: p.desc,
                  subtitle: '${p.partNo} · ${p.maker} · ${p.location}',
                  icon: partIcons[p.category] ?? Icons.inventory_2,
                  color: col,
                  image: p.photos.isEmpty ? null : p.photos.first.cover,
                  stats: [HeroStat('machines', value: p.assetIds.length), HeroStat('jobs', value: jobsUsingPart(p.id).length), HeroStat('photos', value: p.photos.length)]),
              SectionCard(icon: Icons.info_outline, title: 'Details', accent: col, action: AddButton('details', key: const Key('part_edit_all'), text: 'Edit all', color: col, onPressed: () => editPart(c, p)), menu: [MenuAct('Edit all details', Icons.edit, () => editPart(c, p)), MenuAct('Search RS', Icons.shopping_cart, rs)], children: [
                field('Part number', p.partNo, key: 'no'),
                field('Manufacturer', p.maker, key: 'maker'),
                field('RS stock no', p.rs, key: 'rs'),
                field('Location (your field)', p.location, key: 'loc'),
                field('Stock · reorder at', p.stock == null ? '' : '${p.stock} on hand${p.minStock == null ? '' : ' · reorder at ${p.minStock}'}${p.needsReorder ? ' · NEEDS REORDER' : ''}', key: 'stock'),
              ]),
              SectionCard(icon: Icons.precision_manufacturing, title: 'Linked machines (${linked.length})', accent: col, action: AddButton('machine', text: 'Link', onPressed: link), menu: [MenuAct('Link machine', Icons.link, link), if (linked.isNotEmpty) MenuAct('Unlink all', Icons.link_off, () { p.assetIds.clear(); PartsStore.i.changed(); }, danger: true)], children: linked.isEmpty ? [const EmptyState('Not linked to any machine')] : [
                for (final a in linked)
                  ListTile(
                      title: Text('${a.make} ${a.name}'),
                      subtitle: Text([a.area, a.tag].where((x) => x.isNotEmpty).join(' · ')),
                      onTap: () => go(c, AssetScreen(asset: a)),
                      trailing: IconButton(tooltip: 'Unlink', icon: const Icon(Icons.link_off), onPressed: () { p.assetIds.remove(a.id); PartsStore.i.changed(); })),
              ]),
              // v2.36: jobs that use this part (on any step)
              Builder(builder: (_) {
                final used = [for (final id in jobsUsingPart(p.id)) jobs.firstWhere((j) => j.id == id)];
                return SectionCard(key: const Key('part_jobs'), icon: Icons.build, title: 'Used in jobs (${used.length})', accent: AppColors.jobs, children: used.isEmpty ? [const EmptyState('No job uses this part yet', icon: Icons.build)] : [
                  for (final j in used) ListTile(leading: const Icon(Icons.build), title: Text('${j.id} ${j.title}'), subtitle: Text('qty ${j.steps.fold<int>(0, (a, s) => a + (s.parts[p.id] ?? 0))} · ${j.steps.where((s) => s.parts.containsKey(p.id)).length} step(s)'), onTap: () => go(c, JobScreen(job: j))),
                ]);
              }),
              InformationSection(slots: InfoSlots(notes: p.notes, photos: p.photos, extra: p.info), onChanged: () async => PartsStore.i.changed()),
            ]));
      });
}

// ---------------- Parts CSV import (DEMO flow) ----------------
class PartsImportScreen extends StatefulWidget {
  const PartsImportScreen({super.key});
  @override
  State<PartsImportScreen> createState() => _PIState();
}

class _PIState extends State<PartsImportScreen> {
  int step = 0;
  final map = {'Stock Code': 'Part number', 'Item Description': 'Description', 'Mfr': 'Manufacturer', 'RS No': 'RS stock no', 'Bin': 'Location', 'Used On': 'Linked machines (asset IDs)', 'Qty': '(keep as extra field)'};
  static const roles = ['Part number', 'Description', 'Manufacturer', 'RS stock no', 'Location', 'Linked machines (asset IDs)', 'Category', '(keep as extra field)', '(ignore)'];
  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: bar('Import parts ${step + 1}/2'),
      body: step == 0
          ? ListView(children: [
              const ListTile(leading: Icon(Icons.insert_drive_file), title: Text('stores-demo.csv'), subtitle: Text('3 rows · 7 columns · your own headers')),
              const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 4), child: Text('MAP YOUR COLUMNS', style: AppText.section)),
              for (final e in map.entries)
                ListTile(
                    title: Text(e.key, style: const TextStyle(fontWeight: FontWeight.w700)),
                    trailing: DropdownButton<String>(value: e.value, items: [for (final r in roles) DropdownMenuItem(value: r, child: Text(r, style: const TextStyle(fontSize: 13)))], onChanged: (v) => setState(() => map[e.key] = v!))),
            ])
          : ListView(children: const [
              Padding(padding: EdgeInsets.all(12), child: Text('Preview (nothing applied yet):')),
              ListTile(leading: Icon(Icons.add_circle, color: Colors.green), title: Text('3 new parts'), subtitle: Text('Thermal overload relay · Limit switch roller · Coolant pump seal kit')),
              ListTile(leading: Icon(Icons.link, color: Colors.lightBlueAccent), title: Text('5 machine links from "Used On"')),
              ListTile(leading: Icon(Icons.change_circle, color: AppColors.accent), title: Text('Re-import matches on Part number: changed rows show before → after')),
            ]),
      bottomNavigationBar: Padding(
          padding: const EdgeInsets.all(12),
          child: PrimaryButton(step == 0 ? 'Preview' : 'Apply import', icon: step == 0 ? Icons.preview : Icons.check, onPressed: () {
            if (step == 0) return setState(() => step = 1);
            final st = PartsStore.i;
            final t = DateTime.now().millisecondsSinceEpoch;
            st.add(PartRec('I${t}a', '3RU2116-1JB0', 'Thermal overload relay 7–10 A (DEMO)', 'Siemens', '', 'Stores D1-05', 'Electrical', source: 'stores-demo.csv', assets: {'DEMO-CG3', 'DEMO-CG4'}));
            st.add(PartRec('I${t}b', 'XCKJ10511', 'Limit switch, roller lever (DEMO)', 'Telemecanique', '', 'Stores C2-01', 'Sensors', source: 'stores-demo.csv', assets: {'DEMO-A004'}));
            st.add(PartRec('I${t}c', 'CP-SEAL-KIT', 'Coolant pump seal kit (DEMO)', 'Grundfos', '', 'Stores G1-04', 'Seals', source: 'stores-demo.csv', assets: {'DEMO-A101', 'DEMO-A102'}));
            snack(c, 'DEMO: 3 parts imported');
            Navigator.pop(c);
          })));
}


/// Edit a part's text fields in a sheet.
Future<void> editPart(BuildContext c, PartRec p) async {
  final f = {'Part number': TextEditingController(text: p.partNo), 'Description': TextEditingController(text: p.desc), 'Manufacturer': TextEditingController(text: p.maker), 'RS number': TextEditingController(text: p.rs), 'Location': TextEditingController(text: p.location)};
  final stock = TextEditingController(text: p.stock?.toString() ?? ''), min = TextEditingController(text: p.minStock?.toString() ?? '');
  var cat = partCategories.contains(p.category) ? p.category : partCategories.last;
  final ok = await showPanel<bool>(
      context: c,
      useRootNavigator: true,
      size: PanelSize.full,
      title: 'Edit ${p.partNo}',
      builder: (x) => StatefulBuilder(builder: (x, set) => ListView(key: const Key('part_edit_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
            for (final e in f.entries) Padding(padding: const EdgeInsets.only(bottom: Space.m), child: TextField(key: Key('pe_${e.key}'), controller: e.value, decoration: InputDecoration(labelText: e.key))),
            const Padding(padding: EdgeInsets.only(bottom: Space.s), child: Text('CATEGORY', style: AppText.section)),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final k in partCategories) ChoiceChip(key: Key('pe_cat_$k'), avatar: Icon(partIcons[k], size: 16), label: Text(k), selected: cat == k, onSelected: (_) => set(() => cat = k)),
            ]),
            const SizedBox(height: Space.m),
            const Padding(padding: EdgeInsets.only(bottom: Space.s), child: Text('STOCK (OPTIONAL, YOUR OWN COUNT)', style: AppText.section)),
            Row(children: [
              Expanded(child: TextField(key: const Key('pe_stock'), controller: stock, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'On hand'))),
              const SizedBox(width: Space.m),
              Expanded(child: TextField(key: const Key('pe_min'), controller: min, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Reorder at'))),
            ]),
          ])),
      footer: (x) => PrimaryButton('Save changes', key: const Key('pe_save'), icon: Icons.check, onPressed: () => Navigator.pop(x, true)));
  if (ok != true) return;
  if (f['Part number']!.text.trim().isNotEmpty) p.partNo = f['Part number']!.text.trim();
  p..desc = f['Description']!.text.trim()..maker = f['Manufacturer']!.text.trim()..rs = f['RS number']!.text.trim()..location = f['Location']!.text.trim()..category = cat;
  p..stock = int.tryParse(stock.text.trim())..minStock = int.tryParse(min.text.trim());
  PartsStore.i.changed();
  AppDb.i.save();
}

/// v2.35: stock on hand and reorder level, with − / + steppers.
Future<void> editStock(BuildContext c, PartRec p) async {
  var n = p.stock ?? 0, m = p.minStock ?? 1;
  Widget stepper(String l, String k, int v, void Function(int) on) => Row(children: [
        Expanded(child: Text(l, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
        IconButton.filledTonal(key: Key('${k}_minus'), onPressed: () => on((v - 1).clamp(0, 99999)), icon: const Icon(Icons.remove)),
        SizedBox(width: 64, child: Text('$v', key: Key('${k}_value'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900))),
        IconButton.filledTonal(key: Key('${k}_plus'), onPressed: () => on(v + 1), icon: const Icon(Icons.add)),
      ]);
  final ok = await showPanel<String>(
      context: c,
      useRootNavigator: true,
      title: 'Stock · ${p.partNo}',
      builder: (x) => StatefulBuilder(builder: (x, set) => Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m), child: Column(mainAxisSize: MainAxisSize.min, children: [
            stepper('On hand', 'stock', n, (v) => set(() => n = v)),
            const SizedBox(height: Space.m),
            stepper('Reorder at', 'min', m, (v) => set(() => m = v)),
          ]))),
      footer: (x) => Row(children: [
            Expanded(child: SecondaryButton('Not tracked', key: const Key('stock_clear'), onPressed: () => Navigator.pop(x, 'clear'))),
            const SizedBox(width: Space.m),
            Expanded(child: PrimaryButton('Save', key: const Key('stock_ok'), icon: Icons.check, onPressed: () => Navigator.pop(x, 'ok'))),
          ]));
  if (ok == null) return;
  if (ok == 'clear') { p..stock = null..minStock = null; } else { p..stock = n..minStock = m; }
  PartsStore.i.changed();
  AppDb.i.save();
}

/// v2.35: SOP steps that list this part.
int sopStepsUsingPart(String id) => [for (final t in allSopTitles()) for (final st in sopFor(t).steps) if (sopStepParts(st).containsKey(id)) 1].length;

/// Delete with confirm. Warns about SOP steps that list it and offers to remove it from them; goes to Recently deleted.
Future<bool> deletePart(BuildContext c, PartRec p) async {
  final n = sopStepsUsingPart(p.id);
  String? v;
  if (n == 0) {
    v = await confirm(c, 'Delete part?', '"${p.partNo}" will be removed from Parts and unlinked from its machines. Jobs that used it keep their quantities. You can restore it from Settings › Recently deleted for 7 days.', 'Delete') ? 'keep' : null;
  } else {
    v = await pickOption(c, 'Delete ${p.partNo}?', [
      Opt('unlink', 'Delete and remove from SOPs', Icons.link_off, sub: 'It is listed on $n SOP step${n == 1 ? '' : 's'}', danger: true),
      const Opt('keep', 'Delete, leave SOP steps as they are', Icons.delete_outline, sub: 'SOP steps will show it as a missing part', danger: true),
    ]);
  }
  if (v == null || !c.mounted) return false;
  final removed = <(Map<String, String>, int)>[];
  if (v == 'unlink') {
    for (final t in allSopTitles()) {
      for (final st in sopFor(t).steps) {
        final m = sopStepParts(st);
        if (m.containsKey(p.id)) { removed.add((st, m[p.id]!)); m.remove(p.id); setSopStepParts(st, m); }
      }
    }
  }
  final idx = PartsStore.i.parts.indexOf(p);
  PartsStore.i.parts.remove(p);
  final t = TrashItem(DateTime.now(), part: p);
  Trash.i.add(t);
  PartsStore.i.changed();
  AppDb.i.save();
  if (c.mounted) {
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('Deleted ${p.partNo}'), action: SnackBarAction(label: 'Undo', onPressed: () {
      Trash.i.remove(t);
      PartsStore.i.parts.insert(idx.clamp(0, PartsStore.i.parts.length), p);
      for (final (st, q) in removed) { final m = sopStepParts(st); m[p.id] = q; setSopStepParts(st, m); }
      PartsStore.i.changed();
      AppDb.i.save();
    })));
  }
  return true;
}

/// ⋯ options panel for a part (page and list row).
Future<void> partOptions(BuildContext c, PartRec p, {bool onPage = false}) async {
  final v = await pickOption(c, '${p.partNo} options', [
    const Opt('edit', 'Edit details', Icons.edit),
    const Opt('stock', 'Stock & reorder level', Icons.inventory),
    const Opt('link', 'Link machine', Icons.link),
    const Opt('copy', 'Copy part number', Icons.copy),
    ...shareOpts,
    const Opt('delete', 'Delete part', Icons.delete_outline, danger: true),
  ], color: AppColors.parts);
  if (v == null || !c.mounted) return;
  if (await handleShareBackup(c, v, () => ShareTarget('part', '${p.partNo} ${p.desc}', parts: [p]))) return;
  if (!c.mounted) return;
  switch (v) {
    case 'edit': await editPart(c, p);
    case 'stock': await editStock(c, p);
    case 'link': await linkMachines(c, p);
    case 'copy': await Clipboard.setData(ClipboardData(text: p.partNo)); if (c.mounted) snack(c, 'Copied ${p.partNo}');
    case 'delete': if (await deletePart(c, p) && onPage && c.mounted) Navigator.pop(c);
  }
}

Future<void> linkMachines(BuildContext c, PartRec p) async {
  final v = await pickAssets(c, Set.of(p.assetIds), title: 'Link machines to ${p.partNo}');
  if (v != null) { p.assetIds..clear()..addAll(v); PartsStore.i.changed(); AppDb.i.save(); }
}

/// v2.35 long-press quick panel: the four everyday actions without opening the part.
Future<void> partActions(BuildContext c, PartRec p) async {
  final fits = assets.where((a) => p.assetIds.contains(a.id)).map((a) => a.name).toList();
  const col = AppColors.parts;
  Widget btn(String k, String l, IconData i, {bool primary = false}) => Builder(builder: (x) => primary
      ? PrimaryButton(l, key: Key('pq_$k'), icon: i, onPressed: () => Navigator.pop(x, k))
      : SecondaryButton(l, key: Key('pq_$k'), icon: i, onPressed: () => Navigator.pop(x, k)));
  final v = await showPanel<String>(
      context: c,
      useRootNavigator: true,
      title: p.desc,
      builder: (x) => Padding(
          key: const Key('part_actions'),
          padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${p.partNo} · ${p.location}${fits.isEmpty ? '' : ' · fits ${fits.take(3).join(', ')}${fits.length > 3 ? ' +${fits.length - 3}' : ''}'}', style: TextStyle(color: Theme.of(x).colorScheme.onSurfaceVariant)),
            if (p.needsReorder) Padding(padding: const EdgeInsets.only(top: Space.s), child: RowTag('Needs reorder · ${p.stock} left', const Color(0xFFFF8A65), icon: Icons.production_quantity_limits)),
            const SizedBox(height: Space.m),
            Row(children: [Expanded(child: btn('job', 'Use on a job', Icons.add_task)), const SizedBox(width: Space.s), Expanded(child: btn('copy', 'Copy part no', Icons.copy))]),
            const SizedBox(height: Space.s),
            Row(children: [Expanded(child: btn('link', 'Link machine', Icons.link)), const SizedBox(width: Space.s), Expanded(child: btn('rs', 'Search RS', Icons.shopping_cart, primary: true))]),
            const SizedBox(height: Space.s),
            Center(child: TextButton(key: const Key('pq_open'), onPressed: () => Navigator.pop(x, 'open'), child: const Text('Open full details', style: TextStyle(color: col)))),
          ])));
  if (v == null || !c.mounted) return;
  switch (v) {
    case 'job': await usePartOnJob(c, p);
    case 'copy': await Clipboard.setData(ClipboardData(text: p.partNo)); if (c.mounted) snack(c, 'Copied ${p.partNo}');
    case 'link': await linkMachines(c, p);
    case 'rs': searchRs(p.rs.isNotEmpty && !p.rs.startsWith('DEMO') ? p.rs : '${p.partNo} ${p.maker}');
    case 'open': go(c, PartScreen(part: p));
  }
}

/// Add this part to an open job (its last step), or start a new job on a machine it fits.
Future<void> usePartOnJob(BuildContext c, PartRec p) async {
  final open = jobs.where((j) => j.isOpen).toList();
  final v = await showPanel<String>(
      context: c,
      useRootNavigator: true,
      size: PanelSize.half,
      title: 'Use ${p.partNo} on…',
      builder: (x) => ListView(key: const Key('use_part_panel'), shrinkWrap: true, children: [
            ListCard(key: const Key('use_part_new'), icon: Icons.add, color: AppColors.jobs, title: 'New job', subtitle: 'Pick the machine, then the fault', onTap: () => Navigator.pop(x, '+')),
            if (open.isEmpty) const EmptyState('No open jobs', icon: Icons.build),
            for (final j in open) ListCard(key: Key('use_part_${j.id}'), icon: Icons.build, color: AppColors.jobs, title: '${j.id} ${j.title}', subtitle: '${j.date} · ${jobStatusLabel[j.status]}', onTap: () => Navigator.pop(x, j.id)),
          ]));
  if (v == null || !c.mounted) return;
  Job? j;
  if (v == '+') {
    j = await newJobQuiet(c, machine: p.assetIds.firstOrNull);
  } else {
    j = jobs.firstWhere((x) => x.id == v);
  }
  if (j == null || !c.mounted) return;
  if (j.steps.isEmpty) j.steps.add(JobStep(''));
  final s = j.steps.last;
  s.parts[p.id] = (s.parts[p.id] ?? 0) + 1;
  await AppDb.i.save();
  if (c.mounted) snack(c, 'Added 1× ${p.partNo} to ${j.id}');
}

/// v2.36: ids of jobs with this part on any step.
List<String> jobsUsingPart(String id) => [for (final j in jobs) if (j.steps.any((s) => s.parts.containsKey(id))) j.id];


/// v2.9 part quick-view: a HALF panel with the part's photo and key details, an optional quantity stepper
/// and "Open part". Returns the new quantity (0 = remove) or null when unchanged / view-only.
Future<int?> showPartQuick(BuildContext c, PartRec p, {int? qty, int? max}) async {
  var q = qty ?? 0;
  final col = AppColors.section['Parts']!;
  final r = await showPanel<int>(
      context: c,
      title: p.desc,
      size: PanelSize.half,
      builder: (x) => StatefulBuilder(
          builder: (x, set) => SingleChildScrollView(key: const Key('part_quick'), padding: const EdgeInsets.all(Space.m), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (p.photos.isNotEmpty) PhotoThumb(p.photos, 0, size: 96) else thumbOr(null, partIcons[p.category] ?? Icons.inventory_2, col, size: 96),
                  const SizedBox(width: Space.m),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.partNo, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    if (p.maker.isNotEmpty) Text(p.maker),
                    if (p.location.isNotEmpty) Text('Location: ${p.location}'),
                    if (p.rs.isNotEmpty) Text('RS: ${p.rs}'),
                    Text(p.category, style: TextStyle(color: Theme.of(x).colorScheme.outline)),
                  ])),
                ]),
                if (qty != null) ...[
                  const SizedBox(height: Space.l),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    IconButton.filledTonal(key: const Key('part_qty_minus'), iconSize: 32, tooltip: 'Less', onPressed: q > 0 ? () => set(() => q--) : null, icon: const Icon(Icons.remove)),
                    SizedBox(width: 96, child: Text('$q', key: const Key('part_qty_value'), textAlign: TextAlign.center, style: TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: col))),
                    IconButton.filledTonal(key: const Key('part_qty_plus'), iconSize: 32, tooltip: 'More', onPressed: max == null || q < max ? () => set(() => q++) : null, icon: const Icon(Icons.add)),
                  ]),
                  if (max != null) Center(child: Text('Up to $max', style: TextStyle(color: Theme.of(x).colorScheme.outline))),
                  if (q == 0) const Center(child: Text('0 removes it from this step')),
                ],
              ]))),
      footer: (x) => Row(children: [
            Expanded(child: OutlinedButton.icon(key: const Key('part_quick_open'), onPressed: () { Navigator.pop(x); go(c, PartScreen(part: p)); }, icon: const Icon(Icons.open_in_new), label: oneLine('Open part'))),
            const SizedBox(width: Space.m),
            Expanded(child: FilledButton(key: const Key('part_quick_done'), onPressed: () => Navigator.pop(x, q), child: const Text('Done'))),
          ]));
  if (qty == null || r == null || r == qty) return null;
  return r;
}
