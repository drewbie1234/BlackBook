// Global search across assets, jobs, SOPs, parts, calculators and reference (split out of main.dart in v2.9-clean).
import 'package:flutter/material.dart';
import 'screens.dart';
import 'hub.dart';
import 'ds.dart';
import 'data.dart';
import 'docs.dart';
import 'calcs.dart';
import 'reference.dart';
import 'parts.dart';
import 'main.dart';

Future<void> go2(BuildContext c, Widget w) => Navigator.push(c, MaterialPageRoute(builder: (_) => w));

class GlobalSearch extends StatefulWidget {
  const GlobalSearch({super.key, this.initial = ''});
  final String initial;
  @override
  State<GlobalSearch> createState() => _GSState();
}

class _GSState extends State<GlobalSearch> {
  late final q = TextEditingController(text: widget.initial);
  late final Future<void> f = RefLib.load();
  @override
  Widget build(BuildContext c) {
    final s = q.text.trim().toLowerCase();
    Widget head(String t) => SectionLabel(t);
    return Scaffold(
        appBar: bar('Search'),
        body: FutureBuilder(
            future: f,
            builder: (_, _) {
              final field = AppSearchField(key: const Key('search_field'), controller: q, autofocus: widget.initial.isEmpty, hint: 'Search everything: M8, 6205, 207016…', onChanged: (_) => setState(() {}));
              if (s.isEmpty) {
                return ListView(children: [
                  const HeroHeader(eyebrow: 'Everything, offline', title: 'Search', subtitle: 'Machines, jobs, alarm codes, parts, tables and calculators', icon: Icons.search, color: AppColors.search),
                  field,
                  head('TRY'),
                  Wrap(spacing: 8, children: [
                    for (final e in ['M8', '6204', '207016', 'IP67', 'H7', 'EN24', 'motor', 'cylinder'])
                      Padding(padding: const EdgeInsets.only(left: 8), child: ActionChip(label: Text(e), onPressed: () => setState(() => q.text = e))),
                  ]),
                ]);
              }
              final alarms = jobs.where((j) => j.alarm.toLowerCase().contains(s)).toList();
              final js = jobs.where((j) => '${j.id} ${j.title} ${j.steps.map((x) => '${x.text} ${x.voice.join(' ')}').join(' ')}'.toLowerCase().contains(s)).toList();
              final hubHits = <List<dynamic>>[for (final a in assets) for (final e in [...hubFor(a.id).parts.map((p) => 'Part: ${p.name}'), ...hubFor(a.id).notes.map((n) => 'Note: $n'), ...DocStore.i.titlesFor(a.id).map((n) => 'Manual: $n'), ]) if (e.toLowerCase().contains(s)) [a, e]];
              final as_ = assets.where((a) => '${a.tag} ${a.name} ${a.make} ${a.control} ${a.area}'.toLowerCase().contains(s)).toList();
              final ts = RefLib.tables.where((t) => t.matches(s)).toList();
              final ps = PartsStore.i.parts.where((p) => p.hay.contains(s)).toList();
              final cs = calcs.where((k) => '${k.name} ${k.group} ${k.formula}'.toLowerCase().contains(s)).toList();
              final thread = RegExp(r'^m\d').hasMatch(s);
              return ListView(children: [
                field,
                if (thread) ...[head('QUICK LOOKUP'), ListTile(leading: const Icon(Icons.hardware), title: Text('${q.text.toUpperCase()} thread, tap drill and torque'), onTap: () => go(c, const ThreadLookupScreen()))],
                if (alarms.isNotEmpty) ...[head('ALARM CODES'), for (final j in alarms) ListCard(icon: Icons.error, color: AppColors.danger, title: '${j.alarm} · ${j.title}', subtitle: 'Fault & fix history', onTap: () => go(c, JobScreen(job: j)))],
                if (as_.isNotEmpty) ...[head('ASSETS'), for (final a in as_) ListCard(icon: Icons.precision_manufacturing, color: AppColors.assets, title: '${a.make} ${a.name}', subtitle: [a.area, a.tag].where((x) => x.isNotEmpty).join(' · '), onTap: () => go(c, AssetScreen(asset: a)))],
                if (hubHits.isNotEmpty) ...[head('ON ASSET PAGES'), for (final h in hubHits) ListCard(icon: Icons.hub, color: AppColors.section['Notes']!, title: h[1] as String, subtitle: (h[0] as Asset).name, onTap: () => go(c, AssetScreen(asset: h[0] as Asset)))],
                if (ps.isNotEmpty) ...[head('PARTS (${ps.length})'), for (final p in ps.take(8)) partTile(c, p)],
                if (js.isNotEmpty) ...[head('JOBS'), for (final j in js) ListCard(leading: jobThumb(c, j, size: 40), color: AppColors.jobs, title: '${j.id} ${j.title}', subtitle: j.date, onTap: () => go(c, JobScreen(job: j)))],
                if (ts.isNotEmpty) ...[head('REFERENCE (${ts.length})'), for (final t in ts) tableTile(c, t, highlight: s)],
                if (cs.isNotEmpty) ...[head('CALCULATORS'), for (final k in cs) ListCard(icon: Icons.calculate, color: AppColors.calcs, title: k.name, subtitle: k.group, onTap: () => go(c, CalcScreen(calc: k)))],
                head('ONLINE'),
                ListCard(icon: Icons.shopping_cart, color: AppColors.ref, title: 'Search RS for "${q.text}"', subtitle: 'Opens in the browser', onTap: () => searchRs(q.text)),
              ]);
            }));
  }
}
