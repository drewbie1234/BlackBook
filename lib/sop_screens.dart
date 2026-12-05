// SOP builder, guided run, SOP <-> job conversion and SOP export (split out of screens.dart in v2.9-clean).
import 'export_docs.dart' show ExportDoc, sopExport;
import 'export_ui.dart';
import 'me.dart' show meName;
import 'add_content.dart';
import 'parts.dart' show PartsStore, showPartQuick, partIcons;
import 'share_menu.dart';
import 'share_bundle.dart';
import 'package:flutter/material.dart';
import 'trash.dart';
import 'main.dart';
import 'ds.dart';
import 'data.dart';
import 'projects.dart';
import 'hub.dart';
import 'asset_edit.dart';
import 'store.dart';
import 'screens.dart';
import 'safety.dart';

// 11 SOP capture (real, saved): steps, linked machines, revisions.
class SopCaptureScreen extends StatefulWidget {
  final Job? fromJob;
  final String? title;
  const SopCaptureScreen({super.key, this.fromJob, this.title});
  @override
  State<SopCaptureScreen> createState() => _SopCState();
}

String _todayStr() {
  final d = DateTime.now();
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

/// Create (or reopen) the SOP draft for a job.
Sop sopFromJob(Job j) {
  final existing = sops.values.where((x) => x.fromJob == j.id).firstOrNull;
  if (existing != null) return existing;
  var t = 'SOP: ${j.title}';
  for (var n = 2; sops.containsKey(t); n++) {
    t = 'SOP: ${j.title} ($n)';
  }
  final s = Sop(t, fromJob: j.id, steps: [
    for (final st in j.steps)
      if (st.text.isNotEmpty || st.photos.isNotEmpty || st.parts.isNotEmpty)
        // v2.9: the step's photos, videos, voice notes and docs come with it as step media (were a text summary).
        _withMedia(sopStep(st.text.isEmpty ? 'Step' : st.text), jobStepMedia(st))
          // v2.8: the job's parts come with it (project-list allocations become the real part when linked).
          ..addAll(_partsMap({for (final e in st.parts.entries) if (!isProjKey(e.key)) e.key: e.value else ?projItemFor(e.key)?.partId: e.value}))
          // v2.34: the step's safety plan comes with it (not the recorded actuals)
          ..addAll(_safetyMap(st.safety)),
  ]);
  sops[t] = s;
  if (j.assetId.isNotEmpty) {
    sopLinks.putIfAbsent(t, () => {j.assetId});
    final h = hubFor(j.assetId);
    if (!h.sops.contains(t)) h.sops.add(t);
  }
  return s;
}

Map<String, String> _safetyMap(StepSafety v) { final x = <String, String>{}; setSopSafety(x, v); return x; }

Map<String, String> _withMedia(Map<String, String> s, List<ContentItem> m) { setSopStepMedia(s, m); return s; }

/// v2.9: a job step built from an SOP step carries its parts AND its media.
/// v2.34: …and its description and safety plan (PPE, de-energise, LOTO, torque) — these used to be dropped.
JobStep jobStepFromSop(Map<String, String> st) {
  final m = sopStepMedia(st);
  final d = (st['d'] ?? '').trim();
  return JobStep([st['t'] ?? '', if (d.isNotEmpty) d].where((x) => x.isNotEmpty).join('\n'),
      safety: sopSafety(st).plan(),
      parts: sopStepParts(st),
      photos: mediaPhotos(m),
      clips: [for (final c in m) if (c.clip != null) c.clip!],
      audio: [for (final c in m) if (c.audio != null) c.audio!],
      voice: [for (final c in m) if (c.kind == ContentKind.voice && c.audio == null && c.text.isNotEmpty) c.text],
      docs: [for (final c in m) if (c.kind == ContentKind.doc && c.ref != null) c.ref!]);
}

/// v2.8: Start job → a real job whose steps carry the SOP step parts.
Future<Job?> jobFromSop(BuildContext c, Sop sop, {String? machine, List<JobStep>? steps}) async {
  final linked = sopLinks[sop.title] ?? const <String>{};
  final m = machine ?? (linked.length == 1 ? linked.first : await pickMachine(c, title: 'Job from SOP · which machine?'));
  if (m == null) return null;
  final j = Job(nextJobId(), m, sop.title, '—', _todayStr(), steps ?? [for (final st in sop.steps) jobStepFromSop(st)], status: steps != null ? 'done' : 'open', doneAt: steps != null ? DateTime.now() : null);
  jobs.insert(0, j);
  await AppDb.i.save();
  return j;
}

Future<Map<String, String>?> editSopStep(BuildContext c, Map<String, String> st, {bool isNew = false, String? asset}) async {
  final f = {for (final k in ['t', 'd']) k: TextEditingController(text: st[k] ?? '')};
  final safety = sopSafety(st);
  final media = sopStepMedia(st); // v2.9: photos, video, voice, docs on this step
  final parts = {...sopStepParts(st)}; // v2.9.1: parts edited right here (standard picker + quick-view stepper)
  final r = await showAppSheet<String>(
      context: c,
      title: isNew ? 'New step' : 'Edit step',
      builder: (x) => SingleChildScrollView(child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(key: const Key('sop_step_t'), controller: f['t'], autofocus: isNew, decoration: const InputDecoration(labelText: 'Step title *')),
            const SizedBox(height: Space.s),
            TextField(controller: f['d'], minLines: 2, maxLines: 5, decoration: const InputDecoration(labelText: 'What to do')),
            const SizedBox(height: Space.s),
            // v2.34: one-tap Safety & torque (was three typed fields)
            const Align(alignment: Alignment.centerLeft, child: Padding(padding: EdgeInsets.only(bottom: Space.xs), child: Text('SAFETY & TORQUE', style: AppText.section))),
            StatefulBuilder(builder: (x2, set) => SafetyRow(safety, asset: asset, changed: () => set(() {}))),
            const SizedBox(height: Space.s),
            AddContentSection(key: const Key('sop_step_info'), items: media, title: 'Information', icon: Icons.attach_file, accent: AppColors.section['Notes'],
                kinds: const [ContentKind.photo, ContentKind.video, ContentKind.voice, ContentKind.doc, ContentKind.text]),
            const SizedBox(height: Space.s),
            StatefulBuilder(builder: (x2, set) {
              final col = AppColors.section['Parts']!;
              return SectionCard(
                  key: const Key('sop_step_parts'),
                  icon: Icons.inventory_2,
                  accent: col,
                  title: parts.isEmpty ? 'Parts' : 'Parts · ${parts.length}',
                  action: AddButton('part', key: const Key('sop_step_part_add'), color: col, onPressed: () async {
                    final id = await choosePart(x2);
                    if (id != null) set(() => parts[id] = (parts[id] ?? 0) + 1);
                  }),
                  children: [
                    if (parts.isEmpty) const EmptyState('No parts on this step. Tap + to add one.', icon: Icons.inventory_2),
                    for (final e in parts.entries.toList())
                      if (PartsStore.i.parts.where((p) => p.id == e.key).firstOrNull case final p?)
                        ListTile(
                            key: Key('sop_step_part_${p.id}'),
                            dense: true,
                            title: Text(p.desc, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(p.partNo),
                            leading: Text('${e.value}×', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: col)),
                            trailing: IconButton(key: Key('sop_step_part_rm_${p.id}'), tooltip: 'Remove', icon: const Icon(Icons.close), onPressed: () => set(() => parts.remove(p.id))),
                            onTap: () async {
                              final n = await showPartQuick(x2, p, qty: e.value);
                              if (n != null) set(() => n <= 0 ? parts.remove(p.id) : parts[p.id] = n);
                            }),
                  ]);
            }),
            const SizedBox(height: Space.m),
            Row(children: [
              if (!isNew) ...[Expanded(child: SecondaryButton('Delete', icon: Icons.delete_outline, onPressed: () => Navigator.pop(x, 'delete'))), const SizedBox(width: Space.s)],
              Expanded(flex: 2, child: PrimaryButton(isNew ? 'Add step' : 'Save', key: const Key('sop_step_save'), icon: Icons.check, onPressed: () => f['t']!.text.trim().isEmpty ? null : Navigator.pop(x, 'ok'))),
            ]),
          ]))));
  if (r == 'delete') return {};
  if (r != 'ok') return null;
  final out = {...st, for (final e in f.entries) e.key: e.value.text.trim()};
  setSopSafety(out, safety);
  setSopStepMedia(out, media);
  setSopStepParts(out, parts);
  return out;
}

class _SopCState extends State<SopCaptureScreen> {
  late final Sop sop = widget.fromJob != null ? sopFromJob(widget.fromJob!) : sopFor(widget.title ?? 'Replace EDM ceramic guide');
  Set<String> get linked => sopLinks.putIfAbsent(sop.title, () => {});

  Future<void> _revision(BuildContext c) async {
    final note = await askText(c, 'Save revision v${sop.version}', hint: 'What changed?', ok: 'Save revision');
    if (note == null) return;
    setState(() {
      sop.revisions.add(SopRev(sop.version, _todayStr(), note, [for (final s in sop.steps) Map.of(s)]));
      sop.version++;
    });
    if (c.mounted) snack(c, 'Saved v${sop.version - 1}. Now editing v${sop.version}');
  }

  @override
  Widget build(BuildContext c) {
    final steps = sop.steps;
    Future<void> addStep() async {
      final s = await editSopStep(c, sopStep(''), isNew: true, asset: linked.length == 1 ? linked.first : null);
      if (s != null && s.isNotEmpty) setState(() => steps.add(s));
    }
    Future<void> editStep(int i) async {
      final r = await editSopStep(c, steps[i], asset: linked.length == 1 ? linked.first : null);
      if (r == null || !c.mounted) return;
      if (r.isEmpty) { await deleteSopStepFlow(c, sop, i); if (mounted) setState(() {}); } else { setState(() => steps[i] = r); }
    }
    // v2.35: 'Add to step' on each SOP step: Safety & torque pickers in one tap, or the full editor for media/parts.
    Future<void> addTo(int i) async {
      final asset = linked.length == 1 ? linked.first : null;
      final v = await showAppSheet<String>(context: c, title: 'Add to step ${i + 1}', builder: (x) => Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: addToStepGrid([(Icons.attach_file, 'Photo, voice, doc', AppColors.accent), (Icons.inventory_2, 'Part', const Color(0xFF4DD0E1)), (Icons.edit, 'Edit step', AppColors.sops), if (!sopSafety(steps[i]).isEmpty) (Icons.remove_circle_outline, 'Remove items', AppColors.danger)], (l) => Navigator.pop(x, l))));
      if (v == null || !c.mounted) return;
      if (v == 'Remove items') {
        final s = sopSafety(steps[i]);
        if (await removeSafetyItems(c, s, onUndo: () { setSopSafety(steps[i], s); if (mounted) setState(() {}); AppDb.i.save(); })) { setSopSafety(steps[i], s); setState(() {}); await AppDb.i.save(); }
        return;
      }
      if (safetyAddOptions.any((o) => o.$2 == v)) {
        final s = sopSafety(steps[i]);
        if (await runSafetyAction(c, v, s, asset: asset)) { setSopSafety(steps[i], s); setState(() {}); await AppDb.i.save(); }
        return;
      }
      await editStep(i);
    }
    Future<void> addPart() async {
      if (steps.isEmpty) { snack(c, 'Add a step first'); return; }
      final id = await choosePart(c, assetId: linked.length == 1 ? linked.first : null);
      if (id == null || !c.mounted) return;
      var i = steps.length - 1;
      if (steps.length > 1) {
        final k = await showAppSheet<int>(context: c, title: 'Which step uses ${partLabel(id)}?', builder: (x) => ListView(shrinkWrap: true, children: [
              for (var n = 0; n < steps.length; n++) ListCard(key: Key('sop_part_step_$n'), icon: Icons.format_list_numbered, color: AppColors.sops, title: '${n + 1}. ${steps[n]['t']}', onTap: () => Navigator.pop(x, n)),
              const SizedBox(height: Space.l),
            ]));
        if (k == null) return;
        i = k;
      }
      if (!c.mounted) return;
      final q = await askQty(c, partLabel(id), sopStepParts(steps[i])[id] ?? 1);
      if (q == null) return;
      setState(() { final m = sopStepParts(steps[i]); q <= 0 ? m.remove(id) : m[id] = q; setSopStepParts(steps[i], m); });
      AppDb.i.save();
    }
    Future<void> stepPart(int i, String id) async {
      final q = await askQty(c, partLabel(id), sopStepParts(steps[i])[id] ?? 1);
      if (q == null) return;
      setState(() { final m = sopStepParts(steps[i]); q <= 0 ? m.remove(id) : m[id] = q; setSopStepParts(steps[i], m); });
      AppDb.i.save();
    }
    Future<void> pickM() async {
      final v = await pickAssets(c, linked, title: 'Machines for this SOP');
      if (v != null) setState(() => linked..clear()..addAll(v));
    }
    return Scaffold(
        appBar: bar(sop.fromJob == null ? 'SOP' : 'SOP draft from ${sop.fromJob}', actions: [

          optionsButton(key: const Key('sop_menu'), tooltip: 'SOP options', onPressed: () async {
            final k = await pickOption(c, '${sop.title} options', [
              const Opt('export', 'Export PDF / Word / Excel', Icons.picture_as_pdf),
              const Opt('email', 'Quick email', Icons.forward_to_inbox, key: Key('sop_quick_email')),
              ...shareOpts.skip(1),
              const Opt('delete', 'Delete SOP', Icons.delete_outline, danger: true),
            ], color: AppColors.sops);
            if (k == null || !c.mounted) return;
            if (await handleShareBackup(c, k, () => ShareTarget('sop', sop.title, sops: [sop]))) return;
            if (k == 'export' && c.mounted) return exportSop(c, sop.title, sop.version, sop.steps);
            if (k == 'email' && c.mounted) return quickEmail(c, () => sopDocFor(sop));
            if (k == 'delete' && c.mounted && await deleteSopFlow(c, sop.title) && c.mounted) Navigator.pop(c);
          }),
        ]),
        bottomNavigationBar: BottomActions(
            secondary: SecondaryButton('Add step', key: const Key('sop_add_step'), icon: Icons.add, onPressed: addStep),
            primary: PrimaryButton('Start job', key: const Key('sop_start_job'), icon: Icons.play_arrow, onPressed: steps.isEmpty ? null : () => go(c, SopGuidedScreen(sop: sop)))),
        body: ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
          HeroHeader(eyebrow: 'SOP builder · v${sop.version} · uncontrolled personal draft', title: sop.title, subtitle: 'Edit steps inline, drag to reorder, save revisions as you go', icon: Icons.auto_stories, color: AppColors.sops, image: sopCover(sop), stats: [HeroStat('steps', value: steps.length), HeroStat('machines', value: linked.length), HeroStat('parts', value: sop.parts.values.fold<int>(0, (a, b) => a + b))]),
          SectionCard(
              key: const Key('sop_machines'),
              icon: Icons.precision_manufacturing,
              title: 'Linked machines',
              accent: AppColors.assets,
              action: AddButton('machines', text: 'Link', color: AppColors.assets, onPressed: pickM),
              menu: [MenuAct('Choose machines', Icons.link, pickM), if (linked.isNotEmpty) MenuAct('Unlink all', Icons.link_off, () => setState(linked.clear), danger: true)],
              children: [linked.isEmpty ? const EmptyState('Not linked to any machine yet', icon: Icons.link_off) : Padding(padding: const EdgeInsets.fromLTRB(Space.m, Space.xs, Space.m, Space.s), child: machineChips(c, linked))]),
          SectionCard(key: const Key('sop_steps'), icon: Icons.format_list_numbered, title: 'Steps', accent: AppColors.sops, action: AddButton('step', color: AppColors.sops, onPressed: addStep), menu: [
            MenuAct('Add step', Icons.add, addStep),
            if (steps.isNotEmpty) MenuAct('Start job', Icons.play_arrow, () => go(c, SopGuidedScreen(sop: sop))),
            MenuAct('Export PDF / Word / Excel', Icons.ios_share, () => exportSop(c, sop.title, sop.version, steps)),
            MenuAct('Quick email', Icons.forward_to_inbox, () => quickEmail(c, () => sopDocFor(sop))),
          ], children: [
            if (steps.isEmpty) const EmptyState('No steps yet. Tap Add step.', icon: Icons.format_list_numbered),
            ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false, // long-press to drag; the trailing slot is the inline edit
                onReorderItem: (o, n) => setState(() => steps.insert(n, steps.removeAt(o))),
                children: [
                  for (var i = 0; i < steps.length; i++)
                    ReorderableDelayedDragStartListener(key: ObjectKey(steps[i]), index: i, child: ListTile(
                        leading: CircleAvatar(backgroundColor: AppColors.sops.withValues(alpha: 0.2), child: Text('${i + 1}', style: const TextStyle(color: AppColors.sops, fontWeight: FontWeight.w800))),
                        title: Text(steps[i]['t'] ?? ''),
                        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          if ((steps[i]['d'] ?? '').isNotEmpty) Text(steps[i]['d']!),
                          // v2.34: PPE / de-energise / LOTO / torque symbols
                          if (!sopSafety(steps[i]).isEmpty) Padding(padding: const EdgeInsets.only(top: Space.xs), child: safetyBadges(sopSafety(steps[i]), key: Key('sop_step_badges_$i'))),
                          // v2.8: the step's parts as a slim chip row (tap to change qty / remove)
                          // v2.9: the step's photos and media (Information items) as thumbnails / chips
                          if (sopStepMedia(steps[i]).isNotEmpty) Padding(key: Key('sop_step_media_$i'), padding: const EdgeInsets.only(top: Space.xs), child: StepMediaStrip(sopStepMedia(steps[i]), size: 48)),
                          if (sopStepParts(steps[i]).isNotEmpty)
                            Padding(padding: const EdgeInsets.only(top: Space.xs), child: Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [
                              for (final e in sopStepParts(steps[i]).entries)
                                AppChip('${e.value}× ${partLabel(e.key)}', key: Key('sop_step_part_${i}_${e.key}'), icon: Icons.inventory_2, color: AppColors.section['Parts']!, onTap: () => stepPart(i, e.key)),
                            ])),
                        ]),
                        isThreeLine: sopStepParts(steps[i]).isNotEmpty || sopStepMedia(steps[i]).isNotEmpty || !sopSafety(steps[i]).isEmpty,
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(key: Key('sop_step_add_$i'), tooltip: 'Add to step', icon: const Icon(Icons.add_circle_outline), onPressed: () => addTo(i)),
                          EditButton(key: Key('sop_step_edit_$i'), tooltip: 'Edit step', onPressed: () => editStep(i)),
                        ]),
                        onTap: () => editStep(i))),
                ]),
          ]),
          Builder(builder: (_) {
            final m = sop.parts;
            final col = AppColors.section['Parts']!;
            return SectionCard(
                key: const Key('sop_parts'),
                icon: Icons.inventory_2,
                accent: col,
                title: m.isEmpty ? 'Parts used' : 'Parts used · ${m.length} item${m.length == 1 ? '' : 's'} · qty ${m.values.fold<int>(0, (a, b) => a + b)}',
                action: AddButton('part', key: const Key('sop_parts_add'), color: col, onPressed: addPart),
                menu: [MenuAct('Add part to a step', Icons.add_box, addPart)],
                children: [
                  if (m.isEmpty) const EmptyState('No parts yet. Tap + to add a part to a step.', icon: Icons.inventory_2),
                  for (final e in m.entries)
                    if (PartsStore.i.parts.where((p) => p.id == e.key).firstOrNull case final p?)
                      ListTile(
                          dense: true,
                          leading: thumbOr(p.photos.isEmpty ? null : p.photos.first.thumb, partIcons[p.category] ?? Icons.inventory_2, col, size: 40),
                          title: Text(p.desc, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text('${p.partNo} · step ${[for (var n = 0; n < steps.length; n++) if (sopStepParts(steps[n]).containsKey(p.id)) n + 1].join(', ')}'),
                          trailing: Text('${e.value}×', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: col)),
                          onTap: () => showPartQuick(c, p)),
                ]);
          }),
          InformationSection(slots: InfoSlots(extra: sop.info), assetId: linked.length == 1 ? linked.first : null, onChanged: () async { setState(() {}); await AppDb.i.save(); }),
          SectionCard(
              key: const Key('sop_revisions'),
              icon: Icons.history,
              title: 'Revisions · editing v${sop.version}',
              accent: AppColors.section['Notes'],
              menu: [MenuAct('Save revision v${sop.version}', Icons.save, () => _revision(c)), MenuAct('Export PDF / Word / Excel', Icons.ios_share, () => exportSop(c, sop.title, sop.version, steps))],
              children: [
                if (sop.revisions.isEmpty) const EmptyState('No saved revisions yet', icon: Icons.history),
                for (final r in sop.revisions.reversed)
                  ListTile(
                      leading: CircleAvatar(radius: 18, child: Text('v${r.version}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800))),
                      title: Text(r.note.isEmpty ? 'Revision ${r.version}' : r.note),
                      subtitle: Text('${r.date} · ${r.steps.length} steps'),
                      trailing: TextButton(
                          onPressed: () async {
                            if (await confirm(c, 'Restore v${r.version}?', 'The current steps are replaced by the v${r.version} steps. Save a revision first if you want to keep them.', 'Restore')) {
                              setState(() => steps..clear()..addAll([for (final s in r.steps) Map.of(s)]));
                            }
                          },
                          child: const Text('Restore'))),
              ]),
          Padding(
              padding: const EdgeInsets.fromLTRB(Space.s, 0, Space.s, 0),
              child: Align(alignment: Alignment.centerLeft, child: TertiaryButton('Export PDF / Word / Excel', key: const Key('sop_export'), icon: Icons.ios_share, onPressed: () => exportSop(c, sop.title, sop.version, steps)))),
        ]));
  }
}

// 12 SOP guided
class SopGuidedScreen extends StatefulWidget {
  final Sop sop;
  /// Tests: skip the machine question.
  final String? machine;
  const SopGuidedScreen({super.key, required this.sop, this.machine});
  @override
  State<SopGuidedScreen> createState() => _SopGState();
}

/// v2.34 run mode: a start summary (machine, all PPE, de-energise, isolation points, torque), then each step with its
/// ticks kept when you go back, LOTO / de-energise ticks gating Next, torque actuals recorded, and Finish logging a job
/// that carries all of it. The machine is chosen at the start.
class _SopGState extends State<SopGuidedScreen> {
  int i = -1; // -1 = start summary
  late final steps = widget.sop.steps;
  late final run = [for (final st in steps) jobStepFromSop(st)];
  late String? machine = widget.machine ?? (() { final l = sopLinks[widget.sop.title] ?? const <String>{}; return l.length == 1 ? l.first : null; })();

  Future<void> _pickMachine(BuildContext c) async {
    final m = await pickMachine(c, initial: machine, title: 'Which machine is this job on?');
    if (m != null) setState(() => machine = m);
  }

  Widget _summary(BuildContext c) {
    final all = [for (final r in run) r.safety];
    final ppe = <String>{for (final s in all) ...s.ppe};
    final de = <String>{for (final s in all) ...s.de};
    final loto = <String>{for (final s in all) ...s.loto};
    final tq = [for (var n = 0; n < all.length; n++) if (all[n].torque != null) 'Step ${n + 1}: ${all[n].torque!.text}'];
    final tt = Theme.of(c).textTheme;
    return ListView(key: const Key('run_summary'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
      HeroHeader(eyebrow: 'Before you start · ${steps.length} steps', title: widget.sop.title, icon: Icons.play_circle, color: AppColors.sops, stats: [HeroStat('steps', value: steps.length), HeroStat('PPE', value: ppe.length), HeroStat('isolation points', value: loto.length)]),
      const Banner2('Always follow your site\'s own isolation, lock-out/tag-out and permit-to-work procedures. This guide does not replace them.', color: AppColors.danger),
      SectionCard(key: const Key('run_machine'), icon: Icons.precision_manufacturing, title: 'Machine', accent: AppColors.assets, children: [
        ListTile(title: Text(machine == null ? 'Choose the machine' : machineLabel(machine!)), trailing: TextButton(key: const Key('run_pick_machine'), onPressed: () => _pickMachine(c), child: Text(machine == null ? 'Choose' : 'Change')), onTap: () => _pickMachine(c)),
      ]),
      SectionCard(key: const Key('run_safety'), icon: Icons.health_and_safety, title: 'Safety for this job', accent: colPpe, children: [
        Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (ppe.isEmpty && de.isEmpty && loto.isEmpty && tq.isEmpty) Text('No PPE, isolation or torque recorded on this SOP. Follow site procedure.', style: tt.bodyMedium),
          if (ppe.isNotEmpty) ...[const Text('PPE', style: AppText.section), Wrap(spacing: 6, runSpacing: 6, children: [for (final p in ppe) Chip(avatar: Icon(ppeItem(p).icon, size: 18, color: colPpe), label: Text(ppeLabel(p)))]), const SizedBox(height: Space.s)],
          if (de.isNotEmpty) ...[const Text('DE-ENERGISE', style: AppText.section), Text(de.join(' · ')), const SizedBox(height: Space.s)],
          if (loto.isNotEmpty) ...[const Text('ISOLATION POINTS', style: AppText.section), for (final l in loto) Row(children: [const Icon(Icons.lock, size: 16, color: colLoto), const SizedBox(width: 6), Expanded(child: Text(l))]), const SizedBox(height: Space.s)],
          if (tq.isNotEmpty) ...[const Text('TORQUE', style: AppText.section), for (final t in tq) Text(t)],
        ])),
      ]),
    ]);
  }

  Widget _step(BuildContext c) {
    final s = steps[i], r = run[i], sf = r.safety;
    return ListView(key: Key('run_step_$i'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
      HeroHeader(eyebrow: 'Step ${i + 1} of ${steps.length}', title: s['t'] ?? '', icon: Icons.play_circle, color: AppColors.sops, bottom: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (!sf.isEmpty) Padding(padding: const EdgeInsets.only(bottom: Space.s), child: safetyBadges(sf, run: true)),
        ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: (i + 1) / steps.length, minHeight: 6, color: Colors.white, backgroundColor: Colors.black26)),
      ])),
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.l),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: Space.m),
            if ((s['d'] ?? '').isNotEmpty) Text(s['d']!, style: Theme.of(c).textTheme.titleMedium),
            if (mediaPhotos(sopStepMedia(s)).isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: SizedBox(height: 180, child: PhotoThumb(mediaPhotos(sopStepMedia(s)), 0, size: double.infinity, badge: mediaPhotos(sopStepMedia(s)).length > 1 ? '+${mediaPhotos(sopStepMedia(s)).length - 1}' : null))),
            if (sopStepMedia(s).any((m) => m.photo == null)) StepMediaStrip([for (final m in sopStepMedia(s)) if (m.photo == null) m]),
          ])),
      if (sf.ppe.isNotEmpty) ListTile(key: const Key('run_ppe'), leading: const Icon(Icons.masks, color: colPpe), title: Wrap(spacing: 6, runSpacing: 4, children: [for (final p in sf.ppe) Chip(visualDensity: VisualDensity.compact, avatar: Icon(ppeItem(p).icon, size: 16, color: colPpe), label: Text(ppeLabel(p)))])),
      if (sf.de.isNotEmpty) CheckboxListTile(key: const Key('run_de'), secondary: const Icon(Icons.bolt, color: colDe), activeColor: colDe, value: sf.deDone, onChanged: (v) => setState(() => sf.deDone = v == true), title: Text('De-energised: ${sf.deText}')),
      if (sf.loto.isNotEmpty) ...[
        const Padding(padding: EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0), child: Text('ISOLATION · TICK EACH POINT', style: AppText.section)),
        for (final l in sf.loto) CheckboxListTile(key: Key('run_loto_$l'), secondary: const Icon(Icons.lock, color: colLoto), activeColor: colLoto, value: sf.lotoDone.contains(l), onChanged: (v) => setState(() => v == true ? sf.lotoDone.add(l) : sf.lotoDone.remove(l)), title: Text(l)),
      ],
      if (sf.torque != null) TorqueActuals(sf, changed: () => setState(() {})),
      CheckboxListTile(key: const Key('run_done'), value: r.done, onChanged: (v) => setState(() => r.done = v == true), title: const Text('Step complete')),
      if (!sf.ticked) const Padding(padding: EdgeInsets.fromLTRB(Space.l, 0, Space.l, 0), child: Text('Next unlocks when every isolation point is ticked.', key: Key('run_gate_note'), style: TextStyle(fontSize: 12))),
    ]);
  }

  @override
  Widget build(BuildContext c) {
    if (steps.isEmpty) return Scaffold(appBar: bar('Start job'), body: const EmptyState('This SOP has no steps yet', icon: Icons.format_list_numbered));
    final last = i == steps.length - 1;
    final gate = i >= 0 && !run[i].safety.ticked;
    return Scaffold(
        appBar: bar(i < 0 ? 'Start job' : 'Step ${i + 1}/${steps.length}'),
        // v2.34: a short slide + fade between steps
        body: AnimatedSwitcher(duration: const Duration(milliseconds: 220), transitionBuilder: (w, an) => FadeTransition(opacity: an, child: SlideTransition(position: Tween(begin: const Offset(0, .03), end: Offset.zero).animate(an), child: w)), child: KeyedSubtree(key: ValueKey(i), child: i < 0 ? _summary(c) : _step(c))),
        bottomNavigationBar: SafeArea(child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Expanded(child: SecondaryButton(i <= 0 ? 'Summary' : 'Previous', key: const Key('run_prev'), icon: Icons.arrow_upward, onPressed: i < 0 ? null : () => setState(() => i--))),
              const SizedBox(width: Space.s),
              Expanded(
                  flex: 2,
                  child: PrimaryButton(i < 0 ? 'Start' : last ? 'Finish job' : 'Next step', key: const Key('run_next'), icon: last ? Icons.check : Icons.arrow_downward,
                      onPressed: (i < 0 && machine == null) || gate ? null : () async {
                        if (i < 0) return setState(() => i = 0);
                        run[i].done = true;
                        if (!last) return setState(() => i++);
                        // logs the job with everything recorded here: ticks, torque actuals, done steps
                        final j = await jobFromSop(c, widget.sop, machine: machine, steps: run);
                        if (!c.mounted || j == null) return;
                        Navigator.pushReplacement(c, MaterialPageRoute(builder: (_) => JobScreen(job: j)));
                      })),
            ]))));
  }
}

/// v2.8.1: real PDF / Word (.docx) / Excel (.xlsx) with header block, numbered step table (photo, parts, notes),
/// parts list, safety/isolation, linked docs and revision history (lib/export_docs.dart).
Future<ExportDoc> sopDocFor(Sop s) => sopExport(s, machines: sopLinks[s.title] ?? {for (final a in assets) if (hubs[a.id]?.sops.contains(s.title) ?? false) a.id}, author: meName.value);

Future<void> exportSop(BuildContext c, String title, int version, List<Map<String, String>> steps) => exportDocFlow(c, () => sopDocFor(sopFor(title)));

/// Removes an SOP everywhere (its record, machine links and hub entries) and keeps it 7 days in Recently deleted.
void deleteSop(String title) => trashSop(title);

Map<String, String> _partsMap(Map<String, int> m) { final x = <String, String>{}; setSopStepParts(x, m); return x; }


ImageProvider? sopCover(Sop s) {
  final st = s.steps.where((x) => x['img'] != null).firstOrNull;
  return st == null ? null : demo(st['img']!, st['t']).thumb;
}
