import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'main.dart';
import 'ds.dart';
import 'thread_lookup.dart' show ThreadLookupScreen;
import 'blackbook.dart';

class RefTable {
  final String id, category, title, source, notes;
  final bool indicative;
  final List<String> columns;
  final List<List<String>> rows;
  RefTable.fromJson(Map<String, dynamic> j)
      : id = j['id'], category = j['category'], title = j['title'], source = j['source'], notes = j['notes'] ?? '',
        indicative = j['indicative'] ?? false,
        columns = List<String>.from(j['columns']),
        rows = [for (final r in j['rows']) List<String>.from(r)];
  bool matches(String q) {
    final s = q.toLowerCase();
    return title.toLowerCase().contains(s) || category.toLowerCase().contains(s) || rows.any((r) => r.any((c) => c.toLowerCase().contains(s)));
  }
}

class RefLib {
  static List<RefTable> tables = [];
  static List<String> categories = [];
  static final favourites = ValueNotifier<Set<String>>({'metric_coarse', 'bolt_torque', 'motor_flc'});
  static Future<void> load() async {
    if (tables.isNotEmpty) return;
    final idx = jsonDecode(await rootBundle.loadString('assets/reference/index.json')) as List;
    for (final e in idx) {
      categories.add(e['category']);
      final list = jsonDecode(await rootBundle.loadString('assets/reference/${e['file']}')) as List;
      tables.addAll(list.map((t) => RefTable.fromJson(t)));
    }
  }
  static void toggleFav(String id) {
    final s = Set<String>.from(favourites.value);
    s.contains(id) ? s.remove(id) : s.add(id);
    favourites.value = s;
  }
}

const catIcons = {
  'Threads': Icons.hardware, 'Fasteners': Icons.construction, 'Fits & finish': Icons.straighten, 'Materials': Icons.layers,
  'Drills & conversions': Icons.swap_horiz, 'Machining': Icons.precision_manufacturing, 'Bearings & seals': Icons.radio_button_checked,
  'Power transmission': Icons.settings, 'Electrical': Icons.bolt, 'Fluid power': Icons.water_drop, 'Units & maths': Icons.functions, 'Drawing symbols': Icons.architecture,
};

class ReferenceTab extends StatefulWidget {
  const ReferenceTab({super.key, this.embedded = false});
  final bool embedded;
  @override
  State<ReferenceTab> createState() => _RefTabState();
}

class _RefTabState extends State<ReferenceTab> {
  final q = TextEditingController();
  late final Future<void> f = RefLib.load();
  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: widget.embedded ? null : topBar(c, referenceTitle),
      body: FutureBuilder(
          future: f,
          builder: (_, s) {
            if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            final query = q.text.trim();
            return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              HeroHeader(key: const Key('reference_hero'), section: true, quick: [
                HeroQuick('Calculators', Icons.calculate, () => refSub.value = 1, key: const Key('hq_calcs')),
                HeroQuick('Docs', Icons.folder, () => refSub.value = 2, key: const Key('hq_docs')),
                HeroQuick('Thread lookup', Icons.hardware, () => go(c, const ThreadLookupScreen()), key: const Key('hq_thread')),
              ], eyebrow: 'Engineering reference', title: 'Reference tables', subtitle: 'Rebuilt from public standards data, sources cited', icon: Icons.menu_book, color: AppColors.ref, stats: [
                HeroStat('tables', value: RefLib.tables.length),
                HeroStat('categories', value: RefLib.categories.length),
                HeroStat('rows', value: RefLib.tables.fold<int>(0, (a, t) => a + t.rows.length)),
              ], bottom: AppSearchField(key: const Key('ref_search'), controller: q, onChanged: (_) => setState(() {}), hint: 'Search ${RefLib.tables.length} tables: 6204, M10, IP67')),
              if (widget.embedded) const RefSubBar(),
              if (query.isNotEmpty) ...[
                for (final t in RefLib.tables.where((t) => t.matches(query))) tableTile(c, t, highlight: query),
              ] else ...[
                ValueListenableBuilder(
                    valueListenable: RefLib.favourites,
                    builder: (_, fav, _) => fav.isEmpty
                        ? const SizedBox()
                        : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const SectionHeader('Favourites'),
                            for (final t in RefLib.tables.where((t) => fav.contains(t.id))) tableTile(c, t),
                          ])),
                const SectionHeader('Categories'),
                GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    childAspectRatio: 1.9,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    children: [
                      for (final cat in RefLib.categories)
                        Card(
                            margin: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.l), side: BorderSide(color: AppColors.forCategory(cat).withValues(alpha: 0.7), width: 1.5)),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                                onTap: () => go(c, CategoryScreen(category: cat)),
                                child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                                      Icon(catIcons[cat] ?? Icons.table_chart, color: AppColors.forCategory(cat)),
                                      Text(cat, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
                                      Text('${RefLib.tables.where((t) => t.category == cat).length} tables', style: const TextStyle(fontSize: 12)),
                                    ])))),
                    ]),
                const SizedBox(height: 8),
                ListTile(leading: const Icon(Icons.picture_as_pdf), title: const Text('Document library (Ref ▸ Docs)'), trailing: const Icon(Icons.chevron_right), onTap: () => refSub.value = 2),
              ],
            ]);
          }));
}

Widget tableTile(BuildContext c, RefTable t, {String? highlight}) => ListCard(
    icon: catIcons[t.category] ?? Icons.table_chart,
    color: AppColors.forCategory(t.category),
    title: t.title,
    subtitle: '${t.category}${t.indicative ? ' · indicative' : ''}${highlight != null ? ' · ${t.rows.where((r) => r.any((x) => x.toLowerCase().contains(highlight.toLowerCase()))).length} matching rows' : ''}',
    onTap: () => go(c, TableScreen(table: t, filter: highlight)));

class CategoryScreen extends StatelessWidget {
  final String category;
  const CategoryScreen({super.key, required this.category});
  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: bar('$referenceTitle › $category'),
      body: ListView(children: [
        HeroHeader(eyebrow: referenceTitle, title: category, icon: catIcons[category] ?? Icons.table_chart, color: AppColors.forCategory(category), stats: [HeroStat('tables', value: RefLib.tables.where((t) => t.category == category).length)]),for (final t in RefLib.tables.where((t) => t.category == category)) tableTile(c, t)]));
}

/// Table zoom 0.6–1.6, remembered on the phone.
final tableZoom = ValueNotifier<double>(1.0);
bool _zoomLoaded = false;
Future<void> loadTableZoom() async {
  if (_zoomLoaded) return;
  _zoomLoaded = true;
  try {
    final p = await SharedPreferences.getInstance();
    tableZoom.value = p.getDouble('fixit_table_zoom') ?? 1.0;
  } catch (_) {}
}
void forceTableZoom(double z) { _zoomLoaded = true; tableZoom.value = z; }
void setTableZoom(double z) {
  tableZoom.value = (z * 20).roundToDouble() / 20 < 0.6 ? 0.6 : ((z * 20).roundToDouble() / 20 > 1.6 ? 1.6 : (z * 20).roundToDouble() / 20);
  SharedPreferences.getInstance().then((p) => p.setDouble('fixit_table_zoom', tableZoom.value)).ignore();
}

class TableScreen extends StatefulWidget {
  final RefTable table;
  final String? filter;
  const TableScreen({super.key, required this.table, this.filter});
  @override
  State<TableScreen> createState() => _TableState();
}

final _num = RegExp(r'^[±+\-−]?\d+([.,]\d+)?(\s?[–/]\s?[+\-−]?\d+([.,]\d+)?)?$');

class _TableState extends State<TableScreen> {
  late final f = TextEditingController(text: widget.filter ?? '');
  final hHead = ScrollController(), hBody = ScrollController();
  bool _sync = false;
  final _ptr = <int, Offset>{};
  double? _pinch0, _zoom0;
  void _pinch() {
    if (_ptr.length != 2) { _pinch0 = null; return; }
    final v = _ptr.values.toList();
    final d = (v[0] - v[1]).distance;
    if (_pinch0 == null) { _pinch0 = d; _zoom0 = tableZoom.value; return; }
    if (_pinch0! > 0) setTableZoom(_zoom0! * d / _pinch0!);
  }
  @override
  void initState() {
    super.initState();
    loadTableZoom();
    void link(ScrollController a, ScrollController b) => a.addListener(() {
          if (_sync || !b.hasClients) return;
          _sync = true;
          b.jumpTo(a.offset.clamp(0, b.position.maxScrollExtent));
          _sync = false;
        });
    link(hBody, hHead);
    link(hHead, hBody);
  }

  @override
  void dispose() {
    hHead.dispose();
    hBody.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final t = widget.table;
    final cat = AppColors.forCategory(t.category);
    final q = f.text.trim().toLowerCase();
    final rows = q.isEmpty || t.title.toLowerCase().contains(q) ? t.rows : t.rows.where((r) => r.any((x) => x.toLowerCase().contains(q))).toList();
    final scheme = Theme.of(c).colorScheme;
    return AnimatedBuilder(
        animation: Listenable.merge([tableZoom, glove]),
        builder: (_, _) {
          final z = tableZoom.value;
          final fs = (glove.value ? 17.0 : 15.0) * z;
          final charW = fs * 0.58;
          final baseH = (glove.value ? 60.0 : 50.0) * (0.35 + 0.65 * z);
          final lineH = fs * 1.35;
          final numeric = [
            for (var ci = 0; ci < t.columns.length; ci++)
              t.rows.where((r) => ci < r.length && _num.hasMatch(r[ci].trim())).length >= t.rows.length * 0.6
          ];
          final widths = [
            for (var ci = 0; ci < t.columns.length; ci++)
              (([t.columns[ci].length + 2, ...t.rows.map((r) => ci < r.length ? r[ci].length : 0)].reduce((a, b) => a > b ? a : b)) * charW + 28 * z).clamp((ci == 0 ? 76.0 : 64.0) * z, (ci == 0 ? 150.0 : 240.0) * z)
          ];
          double rowH(List<String> r) {
            var lines = 1;
            for (var ci = 0; ci < t.columns.length; ci++) {
              final len = ci < r.length ? r[ci].length : 0;
              final l = ((len * charW) / (widths[ci] - 24 * z)).ceil();
              if (l > lines) lines = l;
            }
            return baseH + (lines.clamp(1, 5) - 1) * lineH;
          }
          final heights = [for (final r in rows) rowH(r)];
          final headH = (glove.value ? 60.0 : 48.0) * (0.4 + 0.6 * z);

          Widget cell(String text, int ci, {bool head = false, required double h}) {
            final style = TextStyle(
                fontSize: head ? fs - 1 : fs,
                fontWeight: head || ci == 0 ? FontWeight.w700 : FontWeight.w400,
                color: head ? Colors.black : scheme.onSurface,
                fontFeatures: numeric[ci] ? AppText.tabular : null);
            return Container(
                width: widths[ci],
                height: h,
                padding: EdgeInsets.symmetric(horizontal: 12 * z),
                alignment: numeric[ci] ? Alignment.centerRight : Alignment.centerLeft,
                child: head ? Text(text, style: style, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: numeric[ci] ? TextAlign.right : TextAlign.left) : _hl(text, q, style, numeric[ci]));
          }

          Widget rowWrap(int ri, Widget child) => Material(
              color: ri.isOdd ? scheme.onSurface.withValues(alpha: 0.06) : Colors.transparent,
              child: InkWell(onTap: () => _detail(c, t, rows[ri]), child: child));

          final headerColour = cat.withValues(alpha: 0.95);
          return Scaffold(
              appBar: bar(t.title, actions: [
                ValueListenableBuilder(
                    valueListenable: RefLib.favourites,
                    builder: (_, fav, _) => IconButton(tooltip: 'Favourite', icon: Icon(fav.contains(t.id) ? Icons.star : Icons.star_border, color: AppColors.accent), onPressed: () => RefLib.toggleFav(t.id))),
              ]),
              body: Listener(
                onPointerDown: (e) { _ptr[e.pointer] = e.position; _pinch(); },
                onPointerMove: (e) { if (_ptr.containsKey(e.pointer)) { _ptr[e.pointer] = e.position; _pinch(); } },
                onPointerUp: (e) { _ptr.remove(e.pointer); _pinch0 = null; },
                onPointerCancel: (e) { _ptr.remove(e.pointer); _pinch0 = null; },
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(height: 4, color: cat),
                Padding(
                    padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, 0),
                    child: Wrap(spacing: Space.s, runSpacing: Space.xs, children: [
                      AppChip('$referenceTitle › ${t.category}', icon: catIcons[t.category], color: cat),
                      if (t.indicative) const AppChip('INDICATIVE', icon: Icons.warning_amber, color: AppColors.warn) else const AppChip('Published values', icon: Icons.verified, color: Colors.lightGreen),
                      AppChip('Source', icon: Icons.menu_book, onTap: () => _source(c, t)),
                    ])),
                Padding(
                    padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.s),
                    child: Row(children: [
                      Expanded(
                          child: TextField(
                              controller: f,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(hintText: 'Filter rows', prefixIcon: const Icon(Icons.filter_list), isDense: true, suffixIcon: q.isEmpty ? null : IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(f.clear))))),
                      const SizedBox(width: Space.s),
                      IconButton.filledTonal(key: const Key('zoom_out'), tooltip: 'Zoom out', onPressed: z <= 0.6 ? null : () => setTableZoom(z - 0.1), icon: const Icon(Icons.zoom_out)),
                      InkWell(
                          key: const Key('zoom_reset'),
                          onTap: () => setTableZoom(1),
                          customBorder: const StadiumBorder(),
                          child: SizedBox(width: 56, height: 48, child: Center(child: Text('${(z * 100).round()}%', style: TextStyle(fontWeight: FontWeight.w800, color: z == 1 ? scheme.outline : AppColors.accent, fontFeatures: AppText.tabular))))),
                      IconButton.filledTonal(key: const Key('zoom_in'), tooltip: 'Zoom in', onPressed: z >= 1.6 ? null : () => setTableZoom(z + 0.1), icon: const Icon(Icons.zoom_in)),
                      if (z != 1) IconButton(tooltip: 'Reset zoom', onPressed: () => setTableZoom(1), icon: const Icon(Icons.restart_alt)),
                    ])),
                Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xs), child: Text('${rows.length} of ${t.rows.length} rows · tap a row for details · pinch to zoom', style: TextStyle(fontSize: 12, color: scheme.outline))),
                // Sticky header: frozen first cell + synced horizontal scroll.
                Container(
                    color: headerColour,
                    child: Row(children: [
                      cell(t.columns.first, 0, head: true, h: headH),
                      Expanded(
                          child: SingleChildScrollView(
                              controller: hHead,
                              scrollDirection: Axis.horizontal,
                              child: Row(children: [for (var ci = 1; ci < t.columns.length; ci++) cell(t.columns[ci], ci, head: true, h: headH)]))),
                    ])),
                Expanded(
                    child: rows.isEmpty
                        ? const EmptyState('No rows match the filter', icon: Icons.search_off)
                        : SingleChildScrollView(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              // Frozen first column
                              DecoratedBox(
                                  decoration: BoxDecoration(border: Border(right: BorderSide(color: cat.withValues(alpha: 0.6), width: 2))),
                                  child: Column(children: [for (var ri = 0; ri < rows.length; ri++) rowWrap(ri, cell(rows[ri].first, 0, h: heights[ri]))])),
                              Expanded(
                                  child: SingleChildScrollView(
                                      controller: hBody,
                                      scrollDirection: Axis.horizontal,
                                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                        for (var ri = 0; ri < rows.length; ri++)
                                          rowWrap(ri, Row(children: [for (var ci = 1; ci < t.columns.length; ci++) cell(ci < rows[ri].length ? rows[ri][ci] : '', ci, h: heights[ri])])),
                                      ]))),
                            ]),
                            if (t.notes.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, 0), child: Text('Note: ${t.notes}')),
                            Padding(padding: const EdgeInsets.all(Space.l), child: Text('Source: ${t.source}', style: const TextStyle(fontStyle: FontStyle.italic))),
                            const SizedBox(height: 80),
                          ]))),
              ])));
        });
  }

  Widget _hl(String text, String q, TextStyle style, bool numeric) {
    if (q.isEmpty) return Text(text, style: style, textAlign: numeric ? TextAlign.right : TextAlign.left);
    final lo = text.toLowerCase();
    final spans = <TextSpan>[];
    var i = 0;
    while (true) {
      final j = lo.indexOf(q, i);
      if (j < 0) {
        spans.add(TextSpan(text: text.substring(i)));
        break;
      }
      if (j > i) spans.add(TextSpan(text: text.substring(i, j)));
      spans.add(TextSpan(text: text.substring(j, j + q.length), style: const TextStyle(backgroundColor: AppColors.accent, color: Colors.black, fontWeight: FontWeight.w800)));
      i = j + q.length;
    }
    return Text.rich(TextSpan(style: style, children: spans), textAlign: numeric ? TextAlign.right : TextAlign.left);
  }

  void _source(BuildContext c, RefTable t) => showAppSheet(
      context: c,
      builder: (_) => Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xl),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('SOURCE', style: AppText.section),
            const SizedBox(height: Space.s),
            Text(t.source),
            if (t.indicative) ...[const SizedBox(height: Space.m), const Banner2('Indicative only – check the standard or the maker\'s data.')],
          ])));

  void _detail(BuildContext c, RefTable t, List<String> r) {
    void copy(String v) {
      Clipboard.setData(ClipboardData(text: v));
      ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('Copied: $v'), duration: const Duration(seconds: 1)));
    }
    showAppSheet(
        context: c,
        isScrollControlled: true,
        builder: (_) => SafeArea(
            child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.75),
                child: ListView(shrinkWrap: true, children: [
                  Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: Text(r.first, style: Theme.of(c).textTheme.headlineSmall)),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: Space.l), child: Text(t.title, style: TextStyle(color: AppColors.forCategory(t.category)))),
                  for (var ci = 0; ci < t.columns.length; ci++)
                    ListTile(
                        title: Text(ci < r.length ? r[ci] : '', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                        subtitle: Text(t.columns[ci]),
                        trailing: IconButton(tooltip: 'Copy', icon: const Icon(Icons.copy), onPressed: () => copy(ci < r.length ? r[ci] : ''))),
                  Padding(
                      padding: const EdgeInsets.all(Space.l),
                      child: SecondaryButton('Copy whole row', icon: Icons.content_copy, onPressed: () => copy([for (var ci = 0; ci < t.columns.length; ci++) '${t.columns[ci]}: ${ci < r.length ? r[ci] : ''}'].join('\n')))),
                ]))));
  }
}
