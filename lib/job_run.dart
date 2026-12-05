// v2.36 Run mode for any job (was SOP guided mode): a start summary with all the safety, then one step at a time.
// Ticks, LOTO/de-energise gates and torque actuals are recorded on the job itself; Finish marks it done.
import 'package:flutter/material.dart';
import 'asset_edit.dart';
import 'data.dart';
import 'ds.dart';
import 'hub.dart';
import 'jobs.dart' show setJobStatus;
import 'safety.dart';
import 'screens.dart';
import 'store.dart' show AppDb;
import 'main.dart';

class JobRunScreen extends StatefulWidget {
  final Job job;
  const JobRunScreen({super.key, required this.job});
  @override
  State<JobRunScreen> createState() => _RunState();
}

/// v2.34 run mode: a start summary (machine, all PPE, de-energise, isolation points, torque), then each step with its
/// ticks kept when you go back, LOTO / de-energise ticks gating Next, torque actuals recorded, and Finish logging a job
/// that carries all of it. The machine is chosen at the start.
class _RunState extends State<JobRunScreen> {
  int i = -1; // -1 = start summary
  late final run = widget.job.steps;
  late final steps = run;
  late String? machine = widget.job.machines.isEmpty ? null : widget.job.machines.first;

  Future<void> _pickMachine(BuildContext c) async {
    final m = await pickMachine(c, initial: machine, title: 'Which machine is this job on?');
    if (m != null) setState(() { machine = m; if (!widget.job.on(m)) widget.job.setMachines([m, ...widget.job.machines]); });
  }

  Widget _summary(BuildContext c) {
    final all = [for (final r in run) r.safety];
    final ppe = <String>{for (final s in all) ...s.ppe};
    final de = <String>{for (final s in all) ...s.de};
    final loto = <String>{for (final s in all) ...s.loto};
    final tq = [for (var n = 0; n < all.length; n++) if (all[n].torque != null) 'Step ${n + 1}: ${all[n].torque!.text}'];
    final tt = Theme.of(c).textTheme;
    return ListView(key: const Key('run_summary'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
      HeroHeader(eyebrow: 'Before you start · ${steps.length} steps', title: widget.job.title, icon: Icons.play_circle, color: AppColors.jobs, stats: [HeroStat('steps', value: steps.length), HeroStat('PPE', value: ppe.length), HeroStat('isolation points', value: loto.length)]),
      const Banner2('Always follow your site\'s own isolation, lock-out/tag-out and permit-to-work procedures. This guide does not replace them.', color: AppColors.danger),
      SectionCard(key: const Key('run_machine'), icon: Icons.precision_manufacturing, title: 'Machine', accent: AppColors.assets, children: [
        ListTile(title: Text(machine == null ? 'Choose the machine' : machineLabel(machine!)), trailing: TextButton(key: const Key('run_pick_machine'), onPressed: () => _pickMachine(c), child: Text(machine == null ? 'Choose' : 'Change')), onTap: () => _pickMachine(c)),
      ]),
      SectionCard(key: const Key('run_safety'), icon: Icons.health_and_safety, title: 'Safety for this job', accent: colPpe, children: [
        Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (ppe.isEmpty && de.isEmpty && loto.isEmpty && tq.isEmpty) Text('No PPE, isolation or torque recorded on this job. Follow site procedure.', style: tt.bodyMedium),
          if (ppe.isNotEmpty) ...[const Text('PPE', style: AppText.section), Wrap(spacing: 6, runSpacing: 6, children: [for (final p in ppe) Chip(avatar: Icon(ppeItem(p).icon, size: 18, color: colPpe), label: Text(ppeLabel(p)))]), const SizedBox(height: Space.s)],
          if (de.isNotEmpty) ...[const Text('DE-ENERGISE', style: AppText.section), Text(de.join(' · ')), const SizedBox(height: Space.s)],
          if (loto.isNotEmpty) ...[const Text('ISOLATION POINTS', style: AppText.section), for (final l in loto) Row(children: [const Icon(Icons.lock, size: 16, color: colLoto), const SizedBox(width: 6), Expanded(child: Text(l))]), const SizedBox(height: Space.s)],
          if (tq.isNotEmpty) ...[const Text('TORQUE', style: AppText.section), for (final t in tq) Text(t)],
        ])),
      ]),
    ]);
  }

  Widget _step(BuildContext c) {
    final r = run[i], sf = r.safety;
    final lines = r.text.split('\n');
    return ListView(key: Key('run_step_$i'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
      HeroHeader(eyebrow: 'Step ${i + 1} of ${steps.length}', title: lines.first.isEmpty ? 'Step ${i + 1}' : lines.first, icon: Icons.play_circle, color: AppColors.jobs, bottom: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (!sf.isEmpty) Padding(padding: const EdgeInsets.only(bottom: Space.s), child: safetyBadges(sf, run: true)),
        ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: (i + 1) / steps.length, minHeight: 6, color: Colors.white, backgroundColor: Colors.black26)),
      ])),
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.l),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: Space.m),
            if (lines.length > 1) Text(lines.skip(1).join('\n'), style: Theme.of(c).textTheme.titleMedium),
            if (r.photos.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: SizedBox(height: 180, child: PhotoThumb(r.photos, 0, size: double.infinity))),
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
    if (steps.isEmpty) return Scaffold(appBar: bar('Run job'), body: const EmptyState('This job has no steps yet. Add a step first.', icon: Icons.format_list_numbered));
    final last = i == steps.length - 1;
    final gate = i >= 0 && !run[i].safety.ticked;
    return Scaffold(
        appBar: bar(i < 0 ? 'Run job' : 'Step ${i + 1}/${steps.length}'),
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
                      onPressed: gate ? null : () async {
                        if (i < 0) { if (widget.job.status == 'new') setJobStatus(widget.job, 'open'); AppDb.i.save(); return setState(() => i = 0); }
                        run[i].done = true;
                        if (!last) return setState(() => i++);
                        setJobStatus(widget.job, 'done');
                        await AppDb.i.save();
                        if (!c.mounted) return;
                        Navigator.pop(c);
                        snack(c, '${widget.job.id} done');
                      })),
            ]))));
  }
}

