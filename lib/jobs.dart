// Jobs: list, job page, steps, step capture and job parts (split out of hub.dart in v2.9-clean).
import 'store.dart' show AppDb;
import 'export_docs.dart' show jobExport, jobsExport;
import 'export_ui.dart';
import 'selection.dart';
import 'me.dart' show meName;
import 'list_filter.dart';
import 'add_content.dart' show ContentKind, InformationSection, InfoSlots, PhotoGroupCard;
import 'package:flutter/material.dart';
import 'trash.dart' show deleteJobStepFlow;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'share_menu.dart';
import 'share_bundle.dart';
import 'main.dart';
import 'ds.dart';
import 'quick_photo.dart' show QuickInboxScreen;
import 'video.dart';
import 'voice.dart';
import 'data.dart';
import 'docs.dart';
import 'projects.dart';
import 'screens.dart';
import 'parts.dart';
import 'ocr.dart';
import 'asset_edit.dart';
import 'hub.dart';
import 'job_run.dart';
import 'safety.dart';

// ---------------- Jobs ----------------
bool _jobHit(Job j, String q) => q.isEmpty ||
    '${j.id} ${j.title} ${j.alarm} ${j.date} ${j.notes} ${jobStatusLabel[j.status]} ${assets.where((a) => j.on(a.id)).map((a) => '${a.name} ${a.make}').join(' ')} ${j.steps.map((s) => '${s.text} ${s.voice.join(' ')} ${s.audio.map((v) => v.transcript).join(' ')} ${s.parts.keys.map(partName).join(' ')} ${s.safety.lines.join(' ')} ${s.safety.actualText}').join(' ')}'.toLowerCase().contains(q);

class JobsScreen extends StatefulWidget {
  const JobsScreen({super.key});
  @override
  State<JobsScreen> createState() => _JobsState();
}

class _JobsState extends State<JobsScreen> {
  String q = '';
  String f = 'all';
  static DateTime? _d(String s) => parseDay(s);
  // v2.36.2: no status filters — a job only shows run progress in run mode
  bool _f(Job j) => switch (f) {
        'week' => (_d(j.date) ?? DateTime(2000)).isAfter(DateTime.now().subtract(const Duration(days: 7))),
        'parts' => jobParts(j).isNotEmpty,
        'photos' => j.photos.isNotEmpty,
        'nomachine' => !assets.any((a) => j.on(a.id)),
        _ => true,
      } && lf.ok('machine', j.machines) && lf.ok('group', {for (final m in j.machines) ...groupsOfAsset(m)});
  final lf = ListFilters.shot ?? ListFilters();
  List<FilterDim> get dims => [FilterDim('group', 'Group', Icons.account_tree, groupOptions()), const FilterDim('machine', 'Machine', Icons.precision_manufacturing)];
  @override
  Widget build(BuildContext c) => SelectionHost<String>(builder: (c, sel) {
    sel.prune(jobs.map((j) => j.id));
    List<Job> picked() => [for (final j in jobs) if (sel.has(j.id)) j];
    void changed() { if (mounted) setState(() {}); }
    final actions = <SelAction>[
      SelAction('share', 'Share', Icons.share, () async {
        final v = await pickOption(c, 'Share ${sel.count} jobs', shareOpts, color: AppColors.jobs);
        if (v != null && c.mounted) await handleShareBackup(c, v, () => jobsTarget(picked()));
      }),
      SelAction('export', 'Export', Icons.picture_as_pdf, () { final l = picked(); exportDocFlow(c, () => jobsExport(l.length == 1 ? 'Job' : 'Jobs', l, author: meName.value)); }),
      SelAction('machines', 'Machines', Icons.precision_manufacturing, () async {
        final l = picked();
        final v = await pickAssets(c, <String>{}, title: 'Add machines to ${l.length} jobs');
        if (v == null || v.isEmpty) return;
        for (final j in l) { j.setMachines([...j.machines, for (final m in v) if (!j.on(m)) m]); }
        await AppDb.i.save();
        sel.exit();
        changed();
        if (c.mounted) snack(c, 'Linked ${v.length} machine${v.length == 1 ? '' : 's'} to ${l.length} job${l.length == 1 ? '' : 's'}');
      }),
      SelAction('delete', 'Delete', Icons.delete_outline, () {
        final l = picked();
        bulkDelete<String>(c, sel, noun: 'job', count: l.length,
            detail: 'Their steps, photos and notes go with them. You can undo straight after, or restore from Settings › Recently deleted for 7 days.',
            run: () async => trashJobsBulk(l), changed: changed);
      }, danger: true),
    ];
    final extras = <SelAction>[
      SelAction('duplicate', 'Duplicate (repeat these jobs)', Icons.repeat, () {
        final l = picked();
        for (final j in l.reversed) { repeatJob(j); }
        sel.exit();
        changed();
        if (c.mounted) snack(c, 'Repeated ${l.length} job${l.length == 1 ? '' : 's'}');
      }),
      if (sel.count == 1) SelAction('options', 'Options for this job', Icons.more_horiz, () { final j = picked().first; sel.exit(); jobOptions(c, j, changed: changed); }),
    ];
    return Scaffold(
      appBar: sel.active ? selectionAppBar<String>(c, sel, all: () => [for (final j in jobs) if (_f(j) && _jobHit(j, q)) j.id], extras: extras) : topBar(c, 'Jobs', addLabel: 'New job', onAdd: () async {
        await newJob(c);
        setState(() {});
      }, menu: ShareBackupMenu(key: const Key('section_menu'), level: ShareLevel.section, section: 'jobs', target: () => ShareTarget.section('jobs'))),
      bottomNavigationBar: sel.active ? SelectionActionBar(actions: actions) : null,
      body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        HeroHeader(section: true, eyebrow: 'Fault & fix history', title: 'Jobs', subtitle: 'Step-by-step records with photos, voice and docs', icon: Icons.build, color: AppColors.jobs, quick: [
          HeroQuick('New job', Icons.add, () async { await newJob(c); if (mounted) setState(() {}); }, key: const Key('hq_new_job')),
          HeroQuick('Quick photos', Icons.photo_camera_back, () => go(c, const QuickInboxScreen()), key: const Key('hq_inbox')),
          HeroQuick('Export list', Icons.picture_as_pdf, () => exportDocFlow(c, () => jobsExport('Jobs', jobs.where((j) => _f(j) && _jobHit(j, q)).toList(), author: meName.value)), key: const Key('hq_export')),
        ], stats: [
          HeroStat('jobs', value: jobs.length),
          HeroStat('photos', value: jobs.fold<int>(0, (a, j) => a + j.photos.length)),
          HeroStat('machines', value: {for (final j in jobs) ...j.machines}.length),
        ], bottom: AppSearchField(key: const Key('jobs_search'), hint: 'Search jobs: alarm, machine, fault, part', onChanged: (v) => setState(() => q = v.trim().toLowerCase()), trailing: [filterButton(c, lf, dims, () => setState(() {}))])),
        FilterBar([
          for (final e in const [('all', 'All', null), ('week', 'Last 7 days', Icons.today), ('parts', 'With parts', Icons.inventory_2), ('photos', 'With photos', Icons.photo), ('nomachine', 'No machine', Icons.link_off)])
            AppFilterChip(e.$2, key: Key('jobf_${e.$1}'), icon: e.$3, count: e.$1 == 'all' ? jobs.length : null, color: AppColors.jobs, selected: f == e.$1, onSelected: (_) => setState(() => f = e.$1)),
        ]),
        activeFilterChips(lf, dims, () => setState(() {})),
        if (jobs.isEmpty) ListEmpty(icon: Icons.build, color: AppColors.jobs, title: 'No jobs yet', hint: 'Log a breakdown or repair with photos, voice notes, steps and parts.', action: 'New job', onAction: () async { await newJob(c); setState(() {}); })
        else if (!jobs.any((j) => _f(j) && _jobHit(j, q))) ListEmpty.noMatch(color: AppColors.jobs, what: 'jobs', onAction: () => setState(() { f = 'all'; lf.clear(); })),
        if (jobs.isNotEmpty) SectionLabel('Jobs', count: jobs.where((j) => _f(j) && _jobHit(j, q)).length),
        for (final j in jobs.where((j) => _f(j) && _jobHit(j, q)))
          ListCard(
              key: Key('job_row_${j.id}'),
              fixed: true,
              selection: sel,
              selectionId: j.id,
              leading: jobThumb(c, j, onChanged: () => setState(() {})),
              color: AppColors.jobs,
              title: '${j.id} ${j.title}',
              subtitle: '${j.date} · ${jobMachineText(j)} · ${j.steps.length} steps${jobParts(j).isEmpty ? '' : ' · ${jobParts(j).length} part${jobParts(j).length == 1 ? '' : 's'}'}',
              tags: jobTags(c, j, () => setState(() {})),
              onLongPress: () => jobOptions(c, j, changed: () { if (mounted) setState(() {}); }),
              trailing: optionsButton(key: Key('card_menu_${j.id}'), tooltip: 'Job options', size: 20, onPressed: () => jobOptions(c, j, changed: () { if (mounted) setState(() {}); })),
              onTap: () async {
                await Navigator.push(c, MaterialPageRoute(builder: (_) => JobScreen(job: j)));
                setState(() {});
              }),
      ]));
  });
}

/// Shared quick-capture actions for one step (used on the job list and the step screen).
class StepActions {
  /// Pick an existing part (or quick-add one with the wizard), then a quantity.
  static Future<void> part(BuildContext c, JobStep s, VoidCallback done, {String? assetId}) async {
    final job = jobOfStep(s);
    if (job?.projectId != null) {
      final r = await addFromProject(c, job!, s);
      if (r != false) { if (r == true) done(); return; }
      if (!c.mounted) return;
    }
    final q = TextEditingController();
    final id = await showAppSheet<String>(
        context: c,
        size: PanelSize.full, title: 'Add a part to this step',
        builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
              final st = PartsStore.i;
              final t = q.text.trim().toLowerCase();
              final list = st.parts.where((p) => t.isEmpty || p.hay.contains(t)).toList()
                ..sort((a, b) => (b.assetIds.contains(assetId) ? 1 : 0).compareTo(a.assetIds.contains(assetId) ? 1 : 0));
              return Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: AppSearchField(controller: q, hint: 'Search parts', onChanged: (_) => set(() {}), trailing: [scanButton(ctx, q, kind: 'partNo', onFilled: () => set(() {}))])),
                ListCard(key: const Key('step_part_new'), icon: Icons.add_box, color: AppColors.parts, title: 'Quick add a new part', subtitle: 'Step-by-step, only the part number is required', onTap: () => Navigator.pop(ctx, '+')),
                Flexible(
                    child: ListView(shrinkWrap: true, children: [
                  for (final p in list.take(60))
                    ListCard(
                        key: Key('step_part_${p.id}'),
                        leading: thumbOr(p.photos.isEmpty ? null : p.photos.first.thumb, partIcons[p.category] ?? Icons.inventory_2, partColours[p.category] ?? AppColors.parts, size: 44),
                        color: partColours[p.category] ?? AppColors.parts,
                        title: p.desc,
                        subtitle: '${p.partNo} · ${p.location}${p.assetIds.contains(assetId) ? ' · fits this machine' : ''}',
                        onTap: () => Navigator.pop(ctx, p.id)),
                ])),
              ]);
            }));
    if (id == null || !c.mounted) return;
    var pid = id;
    if (id == '+') {
      final p = await newPart(c, assetId: assetId);
      if (p == null || !c.mounted) return;
      pid = p.id;
    }
    final n = await askQty(c, PartsStore.i.parts.firstWhere((p) => p.id == pid).desc, s.parts[pid] ?? 1);
    if (n == null) return;
    if (n <= 0) { s.parts.remove(pid); } else { s.parts[pid] = n; }
    done();
  }
  static Future<void> photo(BuildContext c, JobStep s, VoidCallback done) async {
    final p = await pickPhoto(c);
    if (p != null) { s.photos.add(p); done(); }
  }
  static Future<void> voice(BuildContext c, JobStep s, VoidCallback done) async {
    final v = await recordVoice(c);
    if (v != null) { s.audio.add(v); done(); }
  }
  static Future<void> text(BuildContext c, JobStep s, VoidCallback done) async {
    final t = await askText(c, s.text.isEmpty ? 'What did you do?' : 'Add text');
    if (t != null) { s.text = s.text.isEmpty ? t : '${s.text}\n$t'; done(); }
  }
  static Future<void> video(BuildContext c, JobStep s, VoidCallback done) async {
    final k = await pickClip(c);
    if (k != null) { s.clips.add(k); done(); }
  }
  static Future<void> doc(BuildContext c, JobStep s, VoidCallback done) async {
    final d = await pickDoc(c, title: 'Link a document to this step');
    if (d != null) { s.docs.add(d); done(); }
  }
}

/// Compact per-step capture actions: tonal icon buttons (44dp, 56dp on the step screen).
/// First-photo tile for a job (with a +N badge); a tool icon when there are no photos.
Widget jobThumb(BuildContext c, Job j, {double size = 56, VoidCallback? onChanged}) {
  // List-row icon only: tapping the row opens the job (photos enlarge on the job page). See test/photo_audit_test.dart.
  final ps = j.photos;
  if (ps.isEmpty) return SizedBox(width: size, height: size, child: const Icon(Icons.build));
  return Badge(isLabelVisible: ps.length > 1, label: Text('+${ps.length - 1}'), child: thumbOr(ps.first.thumb, Icons.build, AppColors.jobs, size: size));
}

Widget mediaChips(JobStep s, {VoidCallback? onChanged}) => Wrap(spacing: 6, runSpacing: 4, children: [
      for (var i = 0; i < s.photos.length; i++) PhotoThumb(s.photos, i, size: 64, onChanged: onChanged),
      for (final k in s.clips) ClipThumb(k, size: 64),
      for (final v in s.voice) AppChip(v.split(' · ').first, icon: Icons.mic, color: AppColors.accent),
      for (final v in s.audio) SizedBox(width: 360, child: VoicePlayer(v)),
      for (final d in s.docs) Builder(builder: (c) => AppChip(d, key: Key('doc_chip_$d'), icon: Icons.picture_as_pdf, color: Colors.lightBlueAccent, onTap: () => openDoc(c, d))),
      for (final g in s.info.where((i) => i.kind == ContentKind.group)) SizedBox(width: 360, child: PhotoGroupCard(g, size: 64)), // v2.10 filed Quick photo
    ]);

class JobScreen extends StatefulWidget {
  final Job job;
  const JobScreen({super.key, required this.job});
  @override
  State<JobScreen> createState() => _JobState();
}

class _JobState extends State<JobScreen> {
  void r() => setState(() {});

  Future<void> _addStep(BuildContext c) async {
    final j = widget.job;
    setState(() => j.steps.add(JobStep('')));
    await Navigator.push(c, MaterialPageRoute(builder: (_) => StepCaptureScreen(job: j, index: j.steps.length - 1)));
    r();
  }

  Future<void> _changeMachine() async {
    final j = widget.job;
    if (await pickJobMachines(context, j)) setState(() {});
  }

  Future<void> _edit() async { if (await editJob(context, widget.job)) r(); }

  Future<void> _openMachine(BuildContext c) async {
    final j = widget.job;
    final id = await showPanel<String>(context: c, useRootNavigator: true, title: 'Open a machine', builder: (x) => ListView(shrinkWrap: true, children: [
          for (final a in assets.where((a) => j.on(a.id))) ListCard(key: Key('open_m_${a.id}'), icon: assetType(a).$2, color: AppColors.assets, title: a.name, subtitle: a.area, onTap: () => Navigator.pop(x, a.id)),
        ]));
    if (id != null && c.mounted) go(c, AssetScreen(asset: assets.firstWhere((a) => a.id == id)));
  }

  Future<void> _delete() async {
    if (await deleteJob(context, widget.job) && mounted) Navigator.pop(context);
  }

  Future<void> _options(BuildContext c) async {
    final j = widget.job;
    await jobOptions(c, j, onPage: true, changed: r, delete: _delete);
  }

  @override
  Widget build(BuildContext c) {
    final j = widget.job;
    final a = assets.where((x) => x.id == j.assetId).firstOrNull;
    return Scaffold(
        bottomNavigationBar: BottomActions(
            // v2.36.2: no Finish/Reopen status — Run is on the hero; Repeat stays here
            secondary: SecondaryButton('Repeat', key: const Key('job_repeat'), icon: Icons.repeat, onPressed: () async {
              final n = repeatJob(j); r();
              if (c.mounted) await Navigator.push(c, MaterialPageRoute(builder: (_) => JobScreen(job: n)));
            }),
            primary: PrimaryButton('Add step', key: const Key('add_step'), icon: Icons.add, onPressed: () => _addStep(c))),
        appBar: bar(j.id, actions: [
          optionsButton(key: const Key('job_menu'), tooltip: 'Job options', onPressed: () => _options(c)),
        ]),
        body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          HeroHeader(
              eyebrow: '${j.date} · alarm ${j.alarm}', // v2.36.2: status only appears in run mode
              title: j.title,
              icon: Icons.build,
              color: AppColors.jobs,
              thumbPhotos: j.photos.isEmpty ? null : j.photos,
              actions: [HeroAction(Icons.play_circle, 'Run', onPressed: () async { await Navigator.push(c, MaterialPageRoute(builder: (_) => JobRunScreen(job: j))); r(); }), if (a != null) HeroAction(Icons.open_in_new, j.machines.length > 1 ? 'Open machines' : 'Open machine', onPressed: () => j.machines.length > 1 ? _openMachine(c) : go(c, AssetScreen(asset: a)))],
              stats: [HeroStat('steps', value: j.steps.length), HeroStat('photos', value: j.photos.length), HeroStat('voice', value: j.steps.fold<int>(0, (x, s) => x + s.voice.length + s.audio.length)), HeroStat('parts', value: jobParts(j).values.fold<int>(0, (a, b) => a + b))],
              bottom: Align(
                  alignment: Alignment.centerLeft,
                  child: ActionChip(
                      key: const Key('job_machine_chip'),
                      avatar: Icon(a == null ? Icons.do_not_disturb_alt : assetType(a).$2, size: 18, color: Colors.white),
                      label: Text(a == null ? 'No machine · tap to link' : j.machines.length > 1 ? '${jobMachineText(j)} · tap to change' : '${a.name} · ${a.area}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      backgroundColor: Colors.black38,
                      side: const BorderSide(color: Colors.white38),
                      shape: const StadiumBorder(),
                      onPressed: _changeMachine))),
          if (projectOf(j) case final p?)
            Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0),
                child: Align(
                    alignment: Alignment.centerLeft,
                    child: ActionChip(
                        key: const Key('job_project_chip'),
                        avatar: const Icon(Icons.list_alt, size: 18, color: projColour),
                        label: Text('Project · ${p.name}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        side: BorderSide(color: projColour.withValues(alpha: 0.6)),
                        backgroundColor: projColour.withValues(alpha: 0.12),
                        shape: const StadiumBorder(),
                        onPressed: () => go(c, ProjectScreen(id: p.id))))),
          if (j.projectId != null) projectPartsPanel(c, j, r),
          jobPartsSummary(c, j, r),
          SectionCard(key: const Key('job_steps'), icon: Icons.format_list_numbered, title: 'Steps (${j.steps.length})', accent: AppColors.jobs, action: AddButton('step', color: AppColors.jobs, onPressed: () => _addStep(c)), menu: [
            MenuAct('Add step', Icons.add, () => _addStep(c)),
            MenuAct('Run job', Icons.play_circle, () async { await Navigator.push(c, MaterialPageRoute(builder: (_) => JobRunScreen(job: j))); r(); }),
            MenuAct('Repeat this job', Icons.repeat, () async { final n = repeatJob(j); await Navigator.push(c, MaterialPageRoute(builder: (_) => JobScreen(job: n))); r(); }),
            MenuAct('Edit job details', Icons.edit, _edit),
          ], children: [
            if (j.steps.isEmpty) const EmptyState('No steps yet. Tap Add step.', icon: Icons.format_list_numbered),
            for (var i = 0; i < j.steps.length; i++) StepTile(key: ValueKey(j.steps[i]), job: j, index: i, onChanged: r),
          ]),
          InformationSection(slots: InfoSlots(getNote: () => j.notes, setNote: (v) => j.notes = v, extra: j.info), assetId: j.assetId, onChanged: () async { r(); await AppDb.i.save(); }),
        ]));
  }
}

/// Creates a job: machine first (picker, preselected from an asset page), then the title.
Future<Job?> newJob(BuildContext c, {String? machine, bool askMachine = true}) async {
  final j = await newJobQuiet(c, machine: machine, askMachine: askMachine);
  if (j == null || !c.mounted) return j;
  await Navigator.push(c, MaterialPageRoute(builder: (_) => JobScreen(job: j)));
  return j;
}

/// Machine, then fault/task; creates an open job without opening it.
Future<Job?> newJobQuiet(BuildContext c, {String? machine, bool askMachine = true}) async {
  final m = askMachine || machine == null ? await pickMachine(c, initial: machine, title: 'New job · which machine?') : machine;
  if (m == null || !c.mounted) return null;
  final t = await askText(c, 'New job: fault or task', hint: 'e.g. Spindle alarm 700123 after warm-up');
  if (t == null || !c.mounted) return null;
  final j = Job(nextJobId(), m, t, '—', _today(), [JobStep('')], status: 'open');
  jobs.insert(0, j);
  AppDb.i.save();
  return j;
}

/// Compact step card: number badge, full-width text, ⋯ menu, media row, part chips, one '+ Add' pill.
class StepTile extends StatelessWidget {
  final Job job;
  final int index;
  final VoidCallback onChanged;
  const StepTile({super.key, required this.job, required this.index, required this.onChanged});

  @override
  Widget build(BuildContext c) => ValueListenableBuilder<int>(valueListenable: safetyUndone, builder: (c, _, _) => _build(c));

  Widget _build(BuildContext c) {
    final j = job, i = index, s = j.steps[i];
    const col = AppColors.jobs;
    final scheme = Theme.of(c).colorScheme;
    final partCol = AppColors.section['Parts']!;
    Future<void> open() async {
      await Navigator.push(c, MaterialPageRoute(builder: (_) => StepCaptureScreen(job: j, index: i)));
      onChanged();
    }
    Future<void> remove(String what, VoidCallback undoable, VoidCallback restore) async {
      if (!await confirm(c, 'Remove $what?', 'You can undo straight after.', 'Remove')) return;
      undoable();
      onChanged();
      if (!c.mounted) return;
      ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('${what[0].toUpperCase()}${what.substring(1)} removed'), action: SnackBarAction(label: 'Undo', onPressed: () { restore(); onChanged(); })));
    }
    final media = <Widget>[
      for (var k = 0; k < s.photos.length; k++)
        GestureDetector(
            key: Key('step${i}_photo$k'),
            onLongPress: () { final p = s.photos[k]; remove('photo', () => s.photos.remove(p), () => s.photos.insert(k.clamp(0, s.photos.length), p)); },
            child: PhotoThumb(s.photos, k, size: 56, onChanged: onChanged)),
      for (var k = 0; k < s.clips.length; k++)
        Padding(
            key: Key('step${i}_video$k'),
            padding: const EdgeInsets.all(3),
            child: ClipThumb(s.clips[k], size: 56, onLongPress: () { final v = s.clips[k]; remove('video', () => s.clips.remove(v), () => s.clips.insert(k.clamp(0, s.clips.length), v)); })),
    ];
    Future<void> editText() async {
      final t = await askText(c, 'Step ${i + 1}', initial: s.text, ok: 'Save', label: 'What was done');
      if (t != null) { s.text = t; onChanged(); }
    }
    // v2.6: a row inside the job's Steps container, styled like SOP steps (number badge, text, inline edit).
    return Container(
        decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: .5)))),
        padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.xs, Space.s),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                CircleAvatar(backgroundColor: col.withValues(alpha: 0.2), child: Text('${i + 1}', style: const TextStyle(color: col, fontWeight: FontWeight.w800))),
                const SizedBox(width: Space.m),
                Expanded(
                    child: InkWell(
                        key: Key('step_text_$i'),
                        onTap: open,
                        child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Text(s.text.isEmpty ? 'Tap to describe this step…' : s.text, style: TextStyle(fontSize: 15, height: 1.3, fontStyle: s.text.isEmpty ? FontStyle.italic : null, color: s.text.isEmpty ? scheme.outline : null))))),
                EditButton(key: Key('step_edit_$i'), tooltip: 'Edit step text', onPressed: editText),
                // v2.34: step options on a slide-up panel (was a pop-up menu)
                IconButton(
                    key: Key('step_menu_$i'),
                    tooltip: 'Step options',
                    icon: const Icon(Icons.more_horiz, size: 20),
                    style: IconButton.styleFrom(visualDensity: VisualDensity.compact, minimumSize: const Size(44, 44)),
                    onPressed: () async {
                      final v = await showPanel<String>(context: c, useRootNavigator: true, title: 'Step ${i + 1}', builder: (x) => ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: Space.l), children: [
                            ListCard(key: const Key('step_opt_edit'), icon: Icons.edit, color: col, title: 'Edit text', onTap: () => Navigator.pop(x, 'edit')),
                            ListCard(key: const Key('step_opt_open'), icon: Icons.open_in_full, color: col, title: 'Open step', subtitle: 'Photos, safety, torque, parts', onTap: () => Navigator.pop(x, 'open')),
                            if (i > 0) ListCard(key: const Key('step_opt_up'), icon: Icons.arrow_upward, color: col, title: 'Move up', onTap: () => Navigator.pop(x, 'up')),
                            if (i < j.steps.length - 1) ListCard(key: const Key('step_opt_down'), icon: Icons.arrow_downward, color: col, title: 'Move down', onTap: () => Navigator.pop(x, 'down')),
                            if (!s.safety.isEmpty) ListCard(key: const Key('step_opt_safety_rm'), icon: Icons.health_and_safety, color: col, title: 'Remove safety items', subtitle: 'PPE, de-energise, LOTO or torque', onTap: () => Navigator.pop(x, 'safety_rm')),
                            if (s.text.isNotEmpty) ListCard(key: const Key('step_opt_clear'), icon: Icons.format_clear, color: col, title: 'Clear step text', onTap: () => Navigator.pop(x, 'clear')),
                            ListCard(key: const Key('step_opt_delete'), icon: Icons.delete_outline, color: AppColors.danger, title: 'Delete step', onTap: () => Navigator.pop(x, 'delete')),
                          ]));
                      if (!c.mounted) return;
                      switch (v) {
                        case 'edit': await editText();
                        case 'open': await open();
                        case 'up': j.steps.insert(i - 1, j.steps.removeAt(i)); onChanged();
                        case 'down': j.steps.insert(i + 1, j.steps.removeAt(i)); onChanged();
                        case 'safety_rm': if (await removeSafetyItems(c, s.safety)) { onChanged(); AppDb.i.save(); }
                        case 'clear': final old = s.text; remove('step text', () => s.text = '', () => s.text = old);
                        case 'delete': if (await deleteJobStepFlow(c, j, i)) onChanged();
                      }
                    }),
              ]),
              // v2.34: PPE / de-energise / LOTO / torque symbols
              if (!s.safety.isEmpty) Padding(padding: const EdgeInsets.only(left: 52, top: 2), child: safetyBadges(s.safety, key: Key('step${i}_badges'), run: s.done)),
              // v2.9.1: a Wrap (not a fixed-height horizontal list) so the shared PhotoThumb can enlarge in place.
              if (media.isNotEmpty) Padding(key: Key('step${i}_media'), padding: const EdgeInsets.only(left: 52, top: 4), child: Wrap(children: media)),
              for (var k = 0; k < s.audio.length; k++)
                Padding(
                    key: Key('step${i}_audio$k'),
                    padding: const EdgeInsets.only(left: 52, top: 2),
                    child: VoicePlayer(s.audio[k],
                        onEdit: () async {
                          final t = await askText(c, 'Edit transcript', initial: s.audio[k].transcript, ok: 'Save');
                          if (t != null) { s.audio[k].transcript = t; onChanged(); }
                        },
                        trailing: IconButton(tooltip: 'Remove voice note', icon: const Icon(Icons.close, size: 18), onPressed: () { final v = s.audio[k]; remove('voice note', () => s.audio.remove(v), () => s.audio.insert(k.clamp(0, s.audio.length), v)); }))),
              if (s.voice.isNotEmpty || s.docs.isNotEmpty || s.parts.isNotEmpty)
                Padding(
                    padding: const EdgeInsets.only(left: 52, top: 4, right: Space.s),
                    child: Wrap(spacing: 6, runSpacing: 4, children: [
                      for (final v in [...s.voice])
                        InputChip(visualDensity: VisualDensity.compact, avatar: const Icon(Icons.mic, size: 16), label: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 220), child: Text(v.split(' · ').first, overflow: TextOverflow.ellipsis)), onDeleted: () => remove('voice note', () => s.voice.remove(v), () => s.voice.add(v))),
                      for (final d in [...s.docs])
                        InputChip(visualDensity: VisualDensity.compact, avatar: const Icon(Icons.picture_as_pdf, size: 16), label: Text(d), onPressed: () => openDoc(c, d), onDeleted: () => remove('document link', () => s.docs.remove(d), () => s.docs.add(d))),
                      for (final e in [...s.parts.entries])
                        InputChip(
                            key: Key('step${i}_part_${e.key}'),
                            visualDensity: VisualDensity.compact,
                            backgroundColor: partCol.withValues(alpha: 0.14),
                            side: BorderSide(color: partCol.withValues(alpha: 0.5)),
                            avatar: Icon(Icons.inventory_2, size: 16, color: partCol),
                            label: Text('${e.value}× ${partName(e.key)}', overflow: TextOverflow.ellipsis),
                            onPressed: () async {
                              final n = await askQty(c, partName(e.key), e.value, max: capFor(jobOfStep(s), s, e.key));
                              if (n == null) return;
                              n <= 0 ? s.parts.remove(e.key) : s.parts[e.key] = n;
                              onChanged();
                            },
                            onDeleted: () => remove('part', () => s.parts.remove(e.key), () => s.parts[e.key] = e.value)),
                    ])),
              Padding(
                  padding: const EdgeInsets.only(left: 46),
                  child: Align(alignment: Alignment.centerLeft, child: AddButton('to step ${i + 1}', color: col, onPressed: () => addToStep(c, s, onChanged, assetId: j.assetId)))),
            ]));
  }
}

/// '+ Add' sheet for a step: Photo, Voice, Text, Video, Doc, Part.
Future<void> addToStep(BuildContext c, JobStep s, VoidCallback done, {String? assetId}) async {
  final v = await showAppSheet<String>(
      context: c,
      title: 'Add to this step',
      builder: (ctx) => Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: addToStepGrid(stepAddOptions, (l) => Navigator.pop(ctx, l))));
  if (v == null || !c.mounted) return;
  await runStepAction(c, v, s, done, assetId: assetId);
}

Future<void> runStepAction(BuildContext c, String v, JobStep s, VoidCallback done, {String? assetId}) async {
  if (safetyAddOptions.any((o) => o.$2 == v)) {
    if (await runSafetyAction(c, v, s.safety, asset: assetId)) { done(); }
    return;
  }
  switch (v) {
    case 'Photo': await StepActions.photo(c, s, done);
    case 'Voice': await StepActions.voice(c, s, done);
    case 'Text': await StepActions.text(c, s, done);
    case 'Video': StepActions.video(c, s, done);
    case 'Doc': await StepActions.doc(c, s, done);
    default: await StepActions.part(c, s, done, assetId: assetId);
  }
}

class StepCaptureScreen extends StatefulWidget {
  final Job job;
  final int index;
  const StepCaptureScreen({super.key, required this.job, required this.index});
  @override
  State<StepCaptureScreen> createState() => _StepState();
}

class _StepState extends State<StepCaptureScreen> {
  late final s = widget.job.steps[widget.index];
  late final t = TextEditingController(text: s.text);
  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: bar('${widget.job.id} › Step ${widget.index + 1}'),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        TextField(
            controller: t,
            minLines: 2,
            maxLines: 5,
            style: const TextStyle(fontSize: 18),
            onChanged: (v) => s.text = v,
            decoration: const InputDecoration(labelText: 'What did you do / find?')),
        const SizedBox(height: 12),
        // v2.34: one-tap Safety & torque (new steps start blank)
        const SectionLabel('Safety & torque', icon: Icons.health_and_safety, color: colPpe),
        const SizedBox(height: Space.xs),
        SafetyRow(s.safety, asset: widget.job.assetId.isEmpty ? null : widget.job.assetId, changed: () { setState(() {}); AppDb.i.save(); }),
        if (s.safety.torque != null) Padding(padding: const EdgeInsets.only(top: Space.s), child: TorqueActuals(s.safety, changed: () { setState(() {}); AppDb.i.save(); })),
        const SizedBox(height: 16),
        const SectionLabel('Add to this step – any mix', icon: Icons.add_circle_outline, color: AppColors.jobs),
        const SizedBox(height: Space.xs),
        AddActionGrid(key: const Key('step_capture_grid'), options: stepAddOptions, onPick: (l) => runStepAction(c, l, s, () => setState(() => t.text = s.text), assetId: widget.job.assetId)),
        const SizedBox(height: 16),
        // v2.34: counts as chips (was a line of text)
        Wrap(key: const Key('step_counts'), spacing: 6, runSpacing: 6, children: [
          for (final (n, l, ic) in [(s.photos.length, 'photo', Icons.photo), (s.videos, 'video', Icons.videocam), (s.voice.length + s.audio.length, 'voice note', Icons.mic), (s.docs.length, 'document', Icons.picture_as_pdf)])
            if (n > 0) AppChip('$n $l${n == 1 ? '' : 's'}', icon: ic, color: AppColors.jobs),
        ]),
        const SizedBox(height: 8),
        mediaChips(s, onChanged: () => setState(() {})),
        stepParts(c, s, () => setState(() {})),
        for (final v in s.voice) ListTile(leading: const Icon(Icons.graphic_eq), title: Text(v)),
        for (final v in s.audio) Padding(padding: const EdgeInsets.symmetric(horizontal: Space.m), child: VoicePlayer(v)),
      ]),
      bottomNavigationBar: Padding(
          padding: const EdgeInsets.all(12),
          child: PrimaryButton('Done', icon: Icons.check, onPressed: () => Navigator.pop(c))));
}


/// Quantity stepper dialog. 0 removes the part.
Future<int?> askQty(BuildContext c, String what, int start, {int? max}) {
  var n = start;
  // v2.34: a slide-up panel (was a dialog)
  return showPanel<int>(
      context: c,
      useRootNavigator: true,
      title: 'Quantity used',
      builder: (d) => StatefulBuilder(
          builder: (d, set) => Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(what, textAlign: TextAlign.center),
                    const SizedBox(height: Space.m),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      IconButton.filledTonal(tooltip: 'Less', iconSize: 28, onPressed: n > 0 ? () => set(() => n--) : null, icon: const Icon(Icons.remove)),
                      SizedBox(width: 72, child: Text('$n', key: const Key('qty'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900, fontFeatures: AppText.tabular))),
                      IconButton.filledTonal(tooltip: 'More', iconSize: 28, onPressed: max != null && n >= max ? null : () => set(() => n++), icon: const Icon(Icons.add)),
                    ]),
                    Wrap(spacing: 6, children: [for (final q in [1, 2, 5, 10]) if (max == null || q <= max) ActionChip(label: Text('$q'), onPressed: () => set(() => n = q))]),
                    if (max != null) Padding(padding: const EdgeInsets.only(top: Space.xs), child: Text('Max $max from the project list', style: const TextStyle(fontSize: 12))),
                    const SizedBox(height: Space.m),
                    Row(children: [
                      Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel'))),
                      const SizedBox(width: Space.s),
                      Expanded(flex: 2, child: FilledButton(key: const Key('qty_ok'), onPressed: () => Navigator.pop(d, n), child: Text(n == 0 ? 'Remove' : 'Save'))),
                    ]),
                  ]))));
}

/// All parts used on a job: part id -> total quantity.
Map<String, int> jobParts(Job j) {
  final m = <String, int>{};
  for (final s in j.steps) {
    for (final e in s.parts.entries) { m[e.key] = (m[e.key] ?? 0) + e.value; }
  }
  return m;
}

PartRec? _part(String id) {
  final pid = isProjKey(id) ? projItemFor(id)?.partId : id;
  return pid == null ? null : PartsStore.i.parts.where((p) => p.id == pid).firstOrNull;
}
String partName(String k) => projItemFor(k)?.name ?? _part(k)?.desc ?? (isProjKey(k) ? 'Project item (removed)' : k);
String partNumber(String k) => projItemFor(k)?.partNo ?? _part(k)?.partNo ?? '';

/// Parts box on a step; only shown when the step has parts.
Widget stepParts(BuildContext c, JobStep s, VoidCallback changed) {
  if (s.parts.isEmpty) return const SizedBox.shrink();
  final col = AppColors.section['Parts']!;
  return Container(
      key: const Key('step_parts'),
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(color: col.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(Radii.m), border: Border.all(color: col.withValues(alpha: 0.45))),
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [Icon(Icons.inventory_2, size: 16, color: col), const SizedBox(width: 6), Text('PARTS USED · ${s.parts.values.fold(0, (a, b) => a + b)}', style: TextStyle(color: col, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1))]),
        for (final e in s.parts.entries)
          InkWell(
              // v2.9: tap = quick view with a quantity stepper (long-press still types a number)
              onTap: () async {
                final p = _part(e.key);
                if (p == null) return;
                final n = await showPartQuick(c, p, qty: e.value, max: capFor(jobOfStep(s), s, e.key));
                if (n == null) return;
                if (n <= 0) { s.parts.remove(e.key); } else { s.parts[e.key] = n; }
                changed();
              },
              onLongPress: () async {
                final n = await askQty(c, partName(e.key), e.value, max: capFor(jobOfStep(s), s, e.key));
                if (n == null) return;
                if (n <= 0) { s.parts.remove(e.key); } else { s.parts[e.key] = n; }
                changed();
              },
              child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    SizedBox(width: 40, child: Text('${e.value}×', style: TextStyle(fontWeight: FontWeight.w900, color: col, fontFeatures: AppText.tabular))),
                    Expanded(child: Text(partName(e.key), maxLines: 1, overflow: TextOverflow.ellipsis)),
                    Text(partNumber(e.key), style: TextStyle(fontSize: 12, color: Theme.of(c).colorScheme.outline)),
                    const SizedBox(width: 6),
                  ]))),
      ]));
}

/// Parts summary at the top of a job.
Widget jobPartsSummary(BuildContext c, Job j, [VoidCallback? changed]) {
  final m = {for (final e in jobParts(j).entries) if (!isProjKey(e.key)) e.key: e.value};
  final qty = m.values.fold(0, (a, b) => a + b);
  final col = AppColors.section['Parts']!;
  return SectionCard(
      key: const Key('job_parts'),
      icon: Icons.inventory_2,
      accent: col,
      title: m.isEmpty ? 'Parts used' : 'Parts used · ${m.length} item${m.length == 1 ? '' : 's'} · qty $qty',
      // v2.8: the standard plain + (accent colour) left of the ⋯ adds a part to the latest step.
      action: AddButton('part', key: const Key('job_parts_add'), color: col, onPressed: () => _addJobPart(c, j, changed)),
      menu: [
        MenuAct(j.steps.isEmpty ? 'Add part' : 'Add part to step ${j.steps.length}', Icons.add_box, () => _addJobPart(c, j, changed)),
        MenuAct('Copy parts list', Icons.copy, () {
          Clipboard.setData(ClipboardData(text: [for (final e in m.entries) '${e.value}× ${partName(e.key)}'].join('\n')));
          snack(c, 'Parts list copied');
        }),
      ],
      children: [
        if (m.isEmpty) const EmptyState('No parts used yet. Tap + to add one to the latest step.', icon: Icons.inventory_2),
        for (final e in m.entries)
          if (_part(e.key) case final p?)
            ListTile(
                dense: true,
                leading: thumbOr(p.photos.isEmpty ? null : p.photos.first.thumb, partIcons[p.category] ?? Icons.inventory_2, col, size: 40),
                title: Text(p.desc, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${p.partNo} · ${p.location}'),
                trailing: Text('${e.value}×', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: col)),
                onTap: () async {
                  // stepper when the part sits on exactly one step; otherwise view-only (edit it on the step)
                  final on = [for (final st in j.steps) if (st.parts.containsKey(p.id)) st];
                  final n = await showPartQuick(c, p, qty: on.length == 1 ? on.first.parts[p.id] : null, max: on.length == 1 ? capFor(j, on.first, p.id) : null);
                  if (n == null || on.length != 1) return;
                  if (n <= 0) { on.first.parts.remove(p.id); } else { on.first.parts[p.id] = n; }
                  changed?.call();
                  await AppDb.i.save();
                }),
      ]);
}


Future<void> _addJobPart(BuildContext c, Job j, VoidCallback? changed) async {
  if (j.steps.isEmpty) j.steps.add(JobStep(''));
  await StepActions.part(c, j.steps.last, changed ?? () {}, assetId: j.assetId);
}

/// v2.39: several jobs at once (multi-select Share).
ShareTarget jobsTarget(List<Job> js) => js.length == 1 ? jobTarget(js.first) : ShareTarget('job', '${js.length} jobs', jobs: js,
    parts: PartsStore.i.parts.where((p) => js.any((j) => j.steps.any((s) => s.parts.containsKey(p.id)))).toList(),
    docs: <DocRec>{for (final j in js) for (final s in j.steps) for (final d in s.docs) ?DocStore.i.byRef(d)}.toList());

/// v2.39: delete several jobs the way a single delete does (to Recently deleted); returns the undo that puts them all back.
Future<Future<void> Function()> trashJobsBulk(List<Job> js) async {
  final at = {for (final j in js) j: jobs.indexOf(j)};
  final trashed = <TrashItem>[];
  for (final j in js) {
    jobs.remove(j);
    final t = TrashItem(DateTime.now(), job: j);
    Trash.i.add(t);
    trashed.add(t);
  }
  await AppDb.i.save();
  return () async {
    final order = at.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    for (final e in order) { jobs.insert(e.value.clamp(0, jobs.length), e.key); }
    for (final t in trashed) { Trash.i.remove(t); }
    await AppDb.i.save();
  };
}

ShareTarget jobTarget(Job j) => ShareTarget('job', '${j.id} ${j.title}', jobs: [j], parts: PartsStore.i.parts.where((p) => j.steps.any((s) => s.parts.containsKey(p.id))).toList(), docs: [for (final s in j.steps) for (final d in s.docs) ?DocStore.i.byRef(d)]);

String _today() {
  final n = DateTime.now();
  return '${n.day.toString().padLeft(2, '0')}/${n.month.toString().padLeft(2, '0')}/${n.year}';
}



// ---------------- v2.35 job actions (shared by the list, the long-press panel and the job page) ----------------
void setJobStatus(Job j, String st) {
  j.status = st;
  j.doneAt = st == 'done' ? DateTime.now() : null;
  AppDb.i.save();
}

Color jobStatusColour(String st) => switch (st) { 'new' => const Color(0xFFB0BEC5), 'open' => const Color(0xFFFFB74D), 'waiting' => const Color(0xFF64B5F6), _ => const Color(0xFF81C784) };

/// Status, progress, safety and "pick machine" tags for a job row.
List<Widget> jobTags(BuildContext c, Job j, VoidCallback changed) {
  final hasMachine = assets.any((a) => j.on(a.id));
  final loto = j.steps.fold<int>(0, (n, s) => n + s.safety.loto.length);
  final tq = j.steps.map((s) => s.safety.torque).whereType<Torque>().firstOrNull;
  // v2.36.2: no status tag on the card — progress only while running the job
  return [
    if (loto > 0) RowTag('LOTO $loto', colLoto, icon: Icons.lock),
    if (tq != null) RowTag(tq.nmText, colTq, icon: Icons.build_circle),
    if (!hasMachine)
      RowTag('Pick machine', const Color(0xFFFFD54F), key: Key('job_tag_machine_${j.id}'), icon: Icons.warning_amber, onTap: () async {
        if (await pickJobMachines(c, j)) changed();
      }),
  ];
}

/// Edit title, date (calendar), alarm and notes. A typed date that isn't real is flagged, never silently dropped.
Future<bool> editJob(BuildContext context, Job j) async {
  final f = {'Title': TextEditingController(text: j.title), 'Alarm code': TextEditingController(text: j.alarm == '—' ? '' : j.alarm), 'Notes': TextEditingController(text: j.notes)};
  final date = TextEditingController(text: j.date);
  String? err;
  void Function(void Function())? setP;
  final ok = await showPanel<bool>(
      context: context,
      useRootNavigator: true,
      size: PanelSize.half, title: 'Edit ${j.id}',
      footer: (ctx) => PanelFooter(ok: 'Save changes', onOk: () {
            if (parseDay(date.text) == null) return setP?.call(() => err = 'Not a real date. Use dd/mm/yyyy or tap the calendar.');
            Navigator.pop(ctx, true);
          }),
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) { setP = set; return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
            Padding(padding: const EdgeInsets.only(bottom: Space.m), child: TextField(key: const Key('job_Title'), controller: f['Title'], maxLines: 2, minLines: 1, decoration: const InputDecoration(labelText: 'Title'))),
            Padding(
                padding: const EdgeInsets.only(bottom: Space.m),
                child: TextField(
                    key: const Key('job_Date'),
                    controller: date,
                    keyboardType: TextInputType.datetime,
                    onChanged: (_) => set(() => err = null),
                    decoration: InputDecoration(
                        labelText: 'Date (dd/mm/yyyy)',
                        errorText: err,
                        suffixIcon: IconButton(
                            key: const Key('job_date_pick'),
                            tooltip: 'Pick a date',
                            icon: const Icon(Icons.calendar_month),
                            onPressed: () async {
                              final d = await pickDay(ctx, parseDay(date.text) ?? DateTime.now());
                              if (d != null) set(() { date.text = dayText(d); err = null; });
                            })))),
            Padding(padding: const EdgeInsets.only(bottom: Space.m), child: TextField(key: const Key('job_Alarm'), controller: f['Alarm code'], decoration: InputDecoration(labelText: 'Alarm code', suffixIcon: scanButton(ctx, f['Alarm code']!, kind: 'partNo')))),
            Padding(padding: const EdgeInsets.only(bottom: Space.m), child: TextField(key: const Key('job_Notes'), controller: f['Notes'], minLines: 3, maxLines: 6, decoration: const InputDecoration(labelText: 'Notes'))),
          ]); }));
  if (ok != true) return false;
  if (f['Title']!.text.trim().isNotEmpty) j.title = f['Title']!.text.trim();
  j.date = dayText(parseDay(date.text)!);
  j.alarm = f['Alarm code']!.text.trim().isEmpty ? '—' : f['Alarm code']!.text.trim();
  j.notes = f['Notes']!.text.trim();
  await AppDb.i.save();
  return true;
}

/// Calendar on a slide-up panel.
Future<DateTime?> pickDay(BuildContext c, DateTime initial) => showPanel<DateTime>(
    context: c,
    useRootNavigator: true,
    size: PanelSize.half,
    title: 'Pick a date',
    builder: (x) => CalendarDatePicker(key: const Key('job_calendar'), initialDate: initial, firstDate: DateTime(2000), lastDate: DateTime(2100), onDateChanged: (d) => Navigator.pop(x, d)));

/// Delete with confirm; the job goes to Recently deleted (7 days) as well as the undo bar.
Future<bool> deleteJob(BuildContext c, Job j) async {
  final ok = await confirm(c, 'Delete ${j.id}?', '${j.title}\n${j.steps.length} steps, ${j.photos.length} photos. You can undo straight after, or restore it from Settings › Recently deleted for 7 days.', 'Delete');
  if (!ok || !c.mounted) return false;
  final i = jobs.indexOf(j);
  jobs.remove(j);
  final t = TrashItem(DateTime.now(), job: j);
  Trash.i.add(t);
  AppDb.i.save();
  final m = ScaffoldMessenger.of(c);
  m.showSnackBar(SnackBar(content: Text('${j.id} deleted'), duration: const Duration(seconds: 6), action: SnackBarAction(label: 'Undo', onPressed: () { Trash.i.remove(t); jobs.insert(i.clamp(0, jobs.length), j); AppDb.i.save(); })));
  return true;
}

/// Repeat a job with independent editable records and no completion/safety ticks.
Job repeatJob(Job src) {
  // v2.36: the way to reuse a job: same steps, safety, parts, photos, media and info; nothing ticked
  final j = Job(nextJobId(), src.assetId, machines: [...src.machines], src.title, src.alarm, _today(), [
    for (final s in src.steps) JobStep(s.text, parts: {...s.parts}, safety: s.safety.plan(), photos: [for (final p in s.photos) p.copy()], clips: [for (final k in s.clips) k.copy()], audio: [for (final a in s.audio) a.copy()], voice: [...s.voice], docs: [...s.docs], info: [for (final item in s.info) item.copy()]),
  ], status: 'new', info: [for (final item in src.info) item.copy()], notes: src.notes);
  jobs.insert(0, j);
  AppDb.i.save();
  return j;
}

/// Last job on a machine (newest first in [jobs]).
Job? lastJobOn(String assetId) => jobs.where((j) => j.on(assetId)).firstOrNull;

/// v2.35.1: machine names for a job row / hero ("A, B +2").
String jobMachineText(Job j, {int show = 2}) {
  final n = [for (final id in j.machines) assets.where((a) => a.id == id).firstOrNull?.name ?? id];
  if (n.isEmpty) return 'No machine';
  return n.length <= show ? n.join(', ') : '${n.take(show).join(', ')} +${n.length - show}';
}

/// Multi-select machines for a job (it then shows on each machine's history). True if changed.
Future<bool> pickJobMachines(BuildContext c, Job j) async {
  final v = await pickAssets(c, {...j.machines}, title: 'Machines for ${j.id}');
  if (v == null) return false;
  final keep = [for (final m in j.machines) if (v.contains(m)) m, for (final m in v) if (!j.on(m)) m];
  j.setMachines(keep);
  await AppDb.i.save();
  return true;
}

/// The one job options panel (⋯ on the page, long-press on a row).
Future<void> jobOptions(BuildContext c, Job j, {bool onPage = false, required VoidCallback changed, Future<void> Function()? delete}) async {
  final v = await pickOption(c, '${j.id} options', [
    const Opt('edit', 'Edit title, date, alarm', Icons.edit),
    const Opt('machine', 'Machines', Icons.precision_manufacturing, sub: 'Link one or more machines'),
    const Opt('repeat', 'Repeat this job', Icons.repeat, sub: 'A fresh copy with nothing ticked'),
    const Opt('run', 'Run job', Icons.play_circle, sub: 'Safety first, then one step at a time'),
    const Opt('export', 'Export PDF / Word / Excel', Icons.picture_as_pdf),
    const Opt('email', 'Quick email', Icons.forward_to_inbox, key: Key('job_quick_email')),
    ...shareOpts,
    const Opt('delete', 'Delete job', Icons.delete_outline, danger: true),
  ], color: AppColors.jobs);
  if (v == null || !c.mounted) return;
  if (await handleShareBackup(c, v, () => jobTarget(j))) return;
  if (!c.mounted) return;
  switch (v) {
    case 'edit': if (await editJob(c, j)) changed();
    case 'machine':
      if (await pickJobMachines(c, j)) changed();
    case 'repeat':
      final n = repeatJob(j);
      changed();
      if (c.mounted) await Navigator.push(c, MaterialPageRoute(builder: (_) => JobScreen(job: n)));
      changed();
    case 'run': await Navigator.push(c, MaterialPageRoute(builder: (_) => JobRunScreen(job: j))); changed();
    case 'export': exportDocFlow(c, () => jobExport(j, author: meName.value));
    case 'email': quickEmail(c, () => jobExport(j, author: meName.value));
    case 'delete':
      if (delete != null) { await delete(); } else if (await deleteJob(c, j)) { changed(); }
  }
}
