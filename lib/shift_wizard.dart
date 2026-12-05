part of 'shift.dart';

class ShiftWizard extends StatefulWidget {
  final ShiftPattern? start;
  final int initialStep;
  const ShiftWizard({super.key, this.start, this.initialStep = 0});
  @override
  State<ShiftWizard> createState() => _WizardState();
}

class _WizardState extends State<ShiftWizard> {
  late int step = widget.initialStep;
  late ShiftPattern p = widget.start?.copy() ?? ShiftPattern('My shift pattern', 28, defaultTypes(), [], du(DateTime.now()), 1);
  late final lenCtl = TextEditingController(text: '${p.length}');
  late final nameCtl = TextEditingController(text: p.name);
  static const titles = ['Cycle length', 'Shift types', 'Build the order', 'Position on the calendar', 'Review and save'];

  bool get ok => switch (step) {
        0 => p.length >= 1 && p.length <= 84,
        1 => p.types.any((t) => t.off) && p.types.any((t) => !t.off),
        2 => p.total == p.length && p.blocks.isNotEmpty,
        _ => true,
      };

  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: bar('Shift pattern › ${step + 1}/5', actions: [
        if (widget.start != null && step < 4)
          TextButton.icon(
              key: const Key('wiz_save_now'),
              onPressed: p.total == p.length && p.types.any((t) => t.off) ? () {
                ShiftStore.i.pattern = p;
                ShiftStore.i.save();
                ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('Shift pattern saved')));
                Navigator.pop(c);
              } : null,
              icon: const Icon(Icons.check),
              label: const Text('Save')),
      ]),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, 0),
            child: Row(children: [
              for (var i = 0; i < 5; i++)
                Expanded(child: Container(height: 6, margin: const EdgeInsets.symmetric(horizontal: 2), decoration: BoxDecoration(color: i <= step ? AppColors.accent : Colors.white24, borderRadius: BorderRadius.circular(3)))),
            ])),
        HeroHeader(eyebrow: 'Shift pattern · step ${step + 1} of 5', title: titles[step], subtitle: '${p.length}-day cycle · ${p.total} days placed', icon: Icons.edit_calendar, color: AppColors.shift),
        Expanded(child: [_s1, _s2, _s3, _s4, _s5][step](c)),
        SafeArea(
            top: false,
            child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.s),
                child: Row(children: [
                  if (step > 0) Expanded(flex: 2, child: SecondaryButton('Back', icon: Icons.arrow_back, onPressed: () => setState(() => step--))),
                  if (step > 0) const SizedBox(width: Space.s),
                  Expanded(
                      flex: 3,
                      child: PrimaryButton(step == 4 ? 'Save pattern' : 'Next',
                          icon: step == 4 ? Icons.check : Icons.arrow_forward,
                          onPressed: !ok
                              ? null
                              : () {
                                  if (step < 4) return setState(() => step++);
                                  p.name = nameCtl.text.trim().isEmpty ? 'My shift pattern' : nameCtl.text.trim();
                                  ShiftStore.i.pattern = p;
                                  ShiftStore.i.save();
                                  ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('Shift pattern saved')));
                                  Navigator.pop(c);
                                })),
                ]))),
      ]));

  void _setLen(int v) => setState(() {
        p.length = v.clamp(1, 84);
        lenCtl.text = '${p.length}';
      });

  Widget _s1(BuildContext c) => ListView(padding: const EdgeInsets.only(bottom: Space.l), children: [
        SectionCard(icon: Icons.repeat, title: 'How many days before your rota repeats?', children: [
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.l),
              child: Row(children: [
                IconButton.filledTonal(iconSize: 32, onPressed: () => _setLen(p.length - 1), icon: const Icon(Icons.remove)),
                Expanded(
                    child: TextField(
                        key: const Key('cycle_len'),
                        controller: lenCtl,
                        textAlign: TextAlign.center,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800),
                        decoration: const InputDecoration(suffixText: 'days'),
                        onChanged: (v) => setState(() => p.length = (int.tryParse(v) ?? 0).clamp(0, 84)))),
                IconButton.filledTonal(iconSize: 32, onPressed: () => _setLen(p.length + 1), icon: const Icon(Icons.add)),
              ])),
          const Padding(padding: EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0), child: Text('Count every day in one full cycle, rest days included. For example 3+3+3+2+3+3+3+8 = 28.')),
        ]),
        const SectionHeader('Or start from a preset'),
        for (final pr in presets)
          AppTile(
              icon: Icons.auto_awesome,
              title: pr.name,
              subtitle: '${pr.length} days · ${pr.info}',
              onTap: () => setState(() {
                    p = fromPreset(pr, anchor: p.anchor);
                    nameCtl.text = pr.name;
                    lenCtl.text = '${p.length}';
                    step = 1;
                  })),
      ]);

  Widget _s2(BuildContext c) => ListView(padding: const EdgeInsets.only(bottom: Space.l), children: [
        const Padding(padding: EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0), child: Text('Name each kind of shift and set its colour and times. If a shift ends at or before its start time, it crosses midnight.')),
        for (final t in p.types)
          SectionCard(
              key: ObjectKey(t),
              icon: Icons.circle,
              accent: t.c,
              title: t.name,
              action: p.types.length > 2 && !p.blocks.any((b) => b.type == t.id) ? IconButton(tooltip: 'Remove', icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => p.types.remove(t))) : null,
              children: [
                Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.l),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      TextFormField(initialValue: t.name, decoration: const InputDecoration(labelText: 'Name'), onChanged: (v) => setState(() => t.name = v.isEmpty ? '?' : v)),
                      const SizedBox(height: Space.s),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final col in palette)
                          InkWell(
                              onTap: () => setState(() => t.color = col),
                              child: Container(width: 36, height: 36, decoration: BoxDecoration(color: Color(col), shape: BoxShape.circle, border: Border.all(color: t.color == col ? Colors.white : Colors.transparent, width: 3)))),
                      ]),
                      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Rest day (no hours)'), value: t.off, onChanged: (v) => setState(() => t.off = v)),
                      if (!t.off)
                        Row(children: [
                          Expanded(child: SecondaryButton('Start ${t.start}', icon: Icons.schedule, onPressed: () => _time(c, t, true))),
                          const SizedBox(width: Space.s),
                          Expanded(child: SecondaryButton('End ${t.end}', icon: Icons.schedule, onPressed: () => _time(c, t, false))),
                        ]),
                      if (!t.off)
                        Padding(
                            padding: const EdgeInsets.only(top: Space.s),
                            child: AppChip(t.crosses ? 'Crosses midnight · ${fmtH(t.nominalHours)}, ends next day' : 'Same day · ${fmtH(t.nominalHours)}',
                                icon: t.crosses ? Icons.nights_stay : Icons.wb_sunny, color: t.crosses ? Colors.indigoAccent : AppColors.accent)),
                    ])),
              ]),
        Padding(
            padding: const EdgeInsets.all(Space.m),
            child: SecondaryButton('Add shift type', icon: Icons.add, onPressed: () => setState(() => p.types.insert(p.types.length - 1, ShiftType('T${DateTime.now().millisecondsSinceEpoch}', 'New shift', palette[(p.types.length + 3) % 9], '08:00', '16:00'))))),
      ]);

  Future<void> _time(BuildContext c, ShiftType t, bool start) async {
    final cur = start ? t.start : t.end;
    final r = await showTimePicker(context: c, initialTime: TimeOfDay(hour: hm(cur) ~/ 60, minute: hm(cur) % 60), builder: (ctx, w) => MediaQuery(data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true), child: w!));
    if (r == null) return;
    setState(() {
      final v = '${two(r.hour)}:${two(r.minute)}';
      start ? t.start = v : t.end = v;
    });
  }

  Widget _s3(BuildContext c) {
    final diff = p.length - p.total;
    final match = diff == 0;
    return ListView(padding: const EdgeInsets.only(bottom: Space.l), children: [
      Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.l), side: BorderSide(color: match ? Colors.lightGreen : AppColors.warn, width: 2)),
          child: Padding(
              padding: const EdgeInsets.all(Space.m),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(match ? Icons.check_circle : Icons.error_outline, color: match ? Colors.lightGreen : AppColors.warn),
                  const SizedBox(width: Space.s),
                  Text('${p.total} / ${p.length} days', key: const Key('running_total'), style: Theme.of(c).textTheme.headlineSmall!.copyWith(fontWeight: FontWeight.w800)),
                  const Spacer(),
                  Text(match ? 'Matches' : diff > 0 ? '$diff to add' : '${-diff} too many', style: TextStyle(fontWeight: FontWeight.w700, color: match ? Colors.lightGreen : AppColors.warn)),
                ]),
                const SizedBox(height: Space.s),
                if (p.blocks.isNotEmpty) cycleStrip(p) else const EmptyState('Add your first block below'),
                if (p.blocks.isNotEmpty) Padding(padding: const EdgeInsets.only(top: Space.s), child: Text(p.summary, style: const TextStyle(fontSize: 12))),
                if (!match && p.blocks.isNotEmpty && p.blocks.last.count + diff >= 1)
                  Padding(
                      padding: const EdgeInsets.only(top: Space.s),
                      child: SecondaryButton('Auto-adjust last block to ${p.blocks.last.count + diff} ${p.type(p.blocks.last.type).name}', icon: Icons.auto_fix_high, onPressed: () => setState(() => p.blocks.last.count += diff))),
              ]))),
      for (var i = 0; i < p.blocks.length; i++)
        Card(
            key: ObjectKey(p.blocks[i]),
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: Space.xs),
                child: Row(children: [
                  Column(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(tooltip: 'Move up', visualDensity: VisualDensity.compact, onPressed: i == 0 ? null : () => setState(() => p.blocks.insert(i - 1, p.blocks.removeAt(i))), icon: const Icon(Icons.keyboard_arrow_up)),
                    IconButton(tooltip: 'Move down', visualDensity: VisualDensity.compact, onPressed: i == p.blocks.length - 1 ? null : () => setState(() => p.blocks.insert(i + 1, p.blocks.removeAt(i))), icon: const Icon(Icons.keyboard_arrow_down)),
                  ]),
                  Expanded(
                      child: DropdownButtonFormField<String>(
                          initialValue: p.blocks[i].type,
                          isExpanded: true,
                          decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10)),
                          items: [for (final t in p.types) DropdownMenuItem(value: t.id, child: Row(children: [swatch(t), const SizedBox(width: 6), Flexible(child: Text(t.name, overflow: TextOverflow.ellipsis))]))],
                          onChanged: (v) => setState(() => p.blocks[i].type = v!))),
                  IconButton.filledTonal(tooltip: 'One less', onPressed: p.blocks[i].count > 1 ? () => setState(() => p.blocks[i].count--) : null, icon: const Icon(Icons.remove)),
                  SizedBox(width: 30, child: Text('${p.blocks[i].count}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
                  IconButton.filledTonal(tooltip: 'One more', onPressed: () => setState(() => p.blocks[i].count++), icon: const Icon(Icons.add)),
                  IconButton(tooltip: 'Remove block', onPressed: () => setState(() => p.blocks.removeAt(i)), icon: const Icon(Icons.close)),
                ]))),
      const SectionHeader('Add a block'),
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.m),
          child: Wrap(spacing: Space.s, runSpacing: Space.s, children: [
            for (final t in p.types)
              ActionChip(
                  key: Key('addblock_${t.id}'),
                  avatar: swatch(t),
                  label: Text('+ ${t.name}'),
                  onPressed: () => setState(() => p.blocks.add(Block(t.id, (diff > 0 && diff < 3) ? diff : (t.off ? 2 : 3))))),
          ])),
      if (!match) const Padding(padding: EdgeInsets.all(Space.l), child: Text('Next unlocks when the blocks add up to exactly the cycle length.')),
    ]);
  }

  Widget _s4(BuildContext c) {
    final ds = p.days;
    final weekStart = p.anchor.subtract(Duration(days: p.anchor.weekday - 1));
    final today = du(DateTime.now());
    final starts = <(int, Block)>[];
    var acc = 0;
    for (final b in p.blocks) {
      starts.add((acc + 1, b));
      acc += b.count;
    }
    return ListView(padding: const EdgeInsets.only(bottom: Space.l), children: [
      SectionCard(icon: Icons.event, title: 'Pick a date you know', children: [
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l),
            child: SecondaryButton(fmtDY(p.anchor), icon: Icons.calendar_today, onPressed: () async {
              final r = await showDatePicker(context: c, firstDate: DateTime(2020), lastDate: DateTime(2040), initialDate: DateTime(p.anchor.year, p.anchor.month, p.anchor.day));
              if (r != null) setState(() => p.anchor = du(r));
            })),
        Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, 0),
            child: DropdownButtonFormField<int>(
                initialValue: p.anchorDay.clamp(1, p.length),
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'That date is cycle day…'),
                items: [for (var i = 1; i <= p.length; i++) DropdownMenuItem(value: i, child: Text('Day $i · ${p.type(ds[i - 1]).name}'))],
                onChanged: (v) => setState(() => p.anchorDay = v!))),
        const Padding(padding: EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xs), child: Text('Quick pick: the date is the first day of…')),
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final (n, b) in starts.where((e) => !p.type(e.$2.type).off))
                ChoiceChip(selected: p.anchorDay == n, avatar: swatch(p.type(b.type)), label: Text('${b.count} ${p.type(b.type).name} (day $n)'), onSelected: (_) => setState(() => p.anchorDay = n)),
            ])),
        Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, 0),
            child: Text('${fmtD(p.anchor)} is day ${p.anchorDay}: ${p.type(ds[p.anchorDay - 1]).name}.', style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.accent))),
      ]),
      const SectionHeader('Preview of the next 6 weeks: does it look right?'),
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.m),
          child: Column(children: [
            Row(children: [for (final w in _wd) Expanded(child: Center(child: Text(w.substring(0, 2), style: const TextStyle(fontWeight: FontWeight.w700))))]),
            for (var r = 0; r < 6; r++)
              Row(children: [
                for (var col = 0; col < 7; col++)
                  Builder(builder: (_) {
                    final d = weekStart.add(Duration(days: r * 7 + col));
                    final t = p.on(d);
                    final mark = d == p.anchor || d == today;
                    return Expanded(
                        child: Container(
                            height: 44,
                            margin: const EdgeInsets.all(1.5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: t.off ? t.c.withValues(alpha: 0.28) : t.c, borderRadius: BorderRadius.circular(6), border: Border.all(color: d == p.anchor ? Colors.white : (d == today ? AppColors.accent : Colors.white12), width: mark ? 3 : 1)),
                            child: Text('${d.day == 1 ? _mo[d.month - 1] : d.day}${t.off ? '' : '\n${t.name.substring(0, 1)}'}', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, height: 1.1, fontWeight: FontWeight.w700, color: t.off ? null : onColour(t.c)))));
                  }),
              ]),
            const SizedBox(height: Space.s),
            legend(p),
          ])),
    ]);
  }

  Widget _s5(BuildContext c) {
    final perWeek = p.cycleHours / (p.length / 7);
    return ListView(padding: const EdgeInsets.only(bottom: Space.l), children: [
      Padding(padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s), child: AppField(controller: nameCtl, label: 'Pattern name', icon: Icons.label)),
      SectionCard(icon: Icons.fact_check, title: 'Summary', children: [
        AppTile(icon: Icons.repeat, title: '${p.length}-day cycle', subtitle: p.summary),
        AppTile(icon: Icons.schedule, title: '${fmtH(p.cycleHours)} per cycle', subtitle: 'Average ${perWeek.toStringAsFixed(1)} h per week'),
        AppTile(icon: Icons.event, title: '${fmtDY(p.anchor)} = day ${p.anchorDay}', subtitle: p.type(p.days[p.anchorDay - 1]).name),
        Padding(padding: const EdgeInsets.all(Space.l), child: cycleStrip(p)),
      ]),
      SectionCard(icon: Icons.palette, title: 'Shift types used', children: [
        for (final t in p.types.where((t) => p.days.contains(t.id))) ListTile(leading: swatch(t, size: 24), title: Text(t.name), subtitle: Text(t.off ? t.times : '${t.times} · ${fmtH(t.nominalHours)}')),
      ]),
      const Padding(padding: EdgeInsets.symmetric(horizontal: Space.l), child: Text('A night shift belongs to the date it starts. UK clock changes are handled automatically, so a night can be 11 h or 13 h.')),
    ]);
  }
}

// ---------------- Leave register ----------------
class LedgerRow {
  final DateTime date;
  final String label;
  final double lieu, paid, leaveDays, sickDays;
  LedgerRow(this.date, this.label, {this.lieu = 0, this.paid = 0, this.leaveDays = 0, this.sickDays = 0});
}

List<LedgerRow> ledger(ShiftStore s) {
    final out = <LedgerRow>[];
    for (final e in s.exc.entries) {
      final d = parseKey(e.key);
      for (final x in e.value) {
        final n = x.note.isEmpty ? '' : ' · ${x.note}';
        switch (x.kind) {
          case 'overtime':
            out.add(LedgerRow(d, 'Overtime ${fmtH(x.paid + x.lieu)}$n', lieu: x.lieu * s.lieuRatio, paid: x.paid));
          case 'lieu':
            out.add(LedgerRow(d, 'Lieu taken$n', lieu: -x.hours));
          case 'holiday':
            out.add(LedgerRow(d, x.half ? 'Annual leave ½ day$n' : 'Annual leave$n', leaveDays: x.half ? 0.5 : 1));
          case 'sick':
            out.add(LedgerRow(d, x.half ? 'Sick, partial ${fmtH(x.hours)}$n' : 'Sick$n', sickDays: x.half ? 0.5 : 1));
        }
      }
    }
    for (final a in s.adj) {
      out.add(LedgerRow(parseKey(a.date), 'Manual adjustment · ${a.note}', lieu: a.hours));
    }
    out.sort((a, b) => b.date.compareTo(a.date));
    return out;
  }


/// Lieu balance (hours, up to the end of the current leave year, as on the register)
/// and annual leave days remaining this leave year.
({double lieu, double alLeft}) leaveSummary(ShiftStore s) {
  final ys = s.leaveYearStart(DateTime.now());
  final to = DateTime.utc(ys.year + 1, ys.month, ys.day);
  final all = ledger(s);
  final lieu = all.where((r) => r.date.isBefore(to)).fold(0.0, (a, r) => a + r.lieu);
  final used = all.where((r) => !r.date.isBefore(ys) && r.date.isBefore(to)).fold(0.0, (a, r) => a + r.leaveDays);
  return (lieu: lieu, alLeft: s.allowanceDays - used);
}

/// Next (or current) worked shift: type, date and real start/end.
({ShiftType t, DateTime day, DateTime start, DateTime end})? nextShift(ShiftStore s) {
  final now = DateTime.now();
  final today = du(now);
  for (var i = -1; i < 120; i++) {
    final d = today.add(Duration(days: i));
    final t = s.effective(d);
    if (t == null || t.off || s.absent(d)) continue;
    final sp = t.span(d)!;
    if (!sp.$2.isAfter(now)) continue;
    return (t: t, day: d, start: sp.$1, end: sp.$2);
  }
  return null;
}

/// Days until the next rest day (0 = today is a rest day), or null with no pattern.
int? daysToRest(ShiftStore s) {
  if (s.pattern == null) return null;
  final today = du(DateTime.now());
  for (var i = 0; i < 120; i++) {
    final d = today.add(Duration(days: i));
    final t = s.effective(d);
    if (t == null) return null;
    if (t.off || s.absent(d)) return i;
  }
  return null;
}

class LeaveScreen extends StatefulWidget {
  const LeaveScreen({super.key});
  @override
  State<LeaveScreen> createState() => _LeaveState();
}

class _LeaveState extends State<LeaveScreen> {
  final s = ShiftStore.i;
  String period = 'this';

  List<LedgerRow> rows() => ledger(s);

  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: s,
      builder: (_, _) {
        final ys = s.leaveYearStart(DateTime.now());
        final (from, to) = switch (period) {
          'this' => (ys, DateTime.utc(ys.year + 1, ys.month, ys.day)),
          'last' => (DateTime.utc(ys.year - 1, ys.month, ys.day), ys),
          _ => (DateTime.utc(1900), DateTime.utc(3000)),
        };
        final all = rows();
        final inP = all.where((r) => !r.date.isBefore(from) && r.date.isBefore(to)).toList();
        final earned = inP.where((r) => r.lieu > 0).fold(0.0, (a, r) => a + r.lieu);
        final used = -inP.where((r) => r.lieu < 0).fold(0.0, (a, r) => a + r.lieu);
        final balance = all.where((r) => r.date.isBefore(to)).fold(0.0, (a, r) => a + r.lieu);
        final paid = inP.fold(0.0, (a, r) => a + r.paid);
        final leave = inP.fold(0.0, (a, r) => a + r.leaveDays);
        final sick = inP.fold(0.0, (a, r) => a + r.sickDays);
        String n1(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 1);
        String days(double h) => '${n1(h / s.dayHours)} d';
        final run = <LedgerRow, double>{};
        var acc = 0.0;
        for (final r in all.reversed) {
          acc += r.lieu;
          run[r] = acc;
        }
        Widget stat(String label, String value, String sub, Color col) => Expanded(
            child: Container(
                padding: const EdgeInsets.all(Space.m),
                margin: const EdgeInsets.all(Space.xs),
                decoration: BoxDecoration(color: col.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(Radii.m), border: Border.all(color: col.withValues(alpha: 0.6))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: col)),
                  Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, fontFeatures: AppText.tabular)),
                  Text(sub, style: const TextStyle(fontSize: 12)),
                ])));
        return Scaffold(
            appBar: bar('Leave register'),
            body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              HeroHeader(eyebrow: 'Leave register', title: 'Lieu, leave & overtime', subtitle: 'Worked out from your shift entries', icon: Icons.account_balance_wallet, color: AppColors.shift, stats: [
                HeroStat('lieu', value: balance, suffix: ' h'),
                HeroStat('AL left', value: s.allowanceDays - leave, suffix: ' d'),
                HeroStat('paid OT', value: paid, suffix: ' h'),
                HeroStat('sick', value: sick, suffix: ' d'),
              ]),
              Padding(
                  padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, 0),
                  child: SegmentedButton<String>(
                      segments: const [ButtonSegment(value: 'this', label: Text('This year')), ButtonSegment(value: 'last', label: Text('Last year')), ButtonSegment(value: 'all', label: Text('All'))],
                      selected: {period},
                      onSelectionChanged: (v) => setState(() => period = v.first))),
              Padding(
                  padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, 0),
                  child: Text(period == 'all' ? 'All dates' : 'Leave year ${fmtDY(from)} – ${fmtDY(to.subtract(const Duration(days: 1)))}', style: const TextStyle(fontSize: 12))),
              Card(
                  child: Padding(
                      padding: const EdgeInsets.all(Space.s),
                      child: Column(children: [
                        const Padding(padding: EdgeInsets.all(Space.s), child: Row(children: [Icon(Icons.savings, color: AppColors.accent), SizedBox(width: Space.s), Text('LIEU / TOIL (HOURS)', style: AppText.section)])),
                        Row(children: [
                          stat('Earned', fmtH(earned), days(earned), Colors.lightGreen),
                          stat('Used', fmtH(used), days(used), Colors.orangeAccent),
                          stat('Balance', fmtH(balance), days(balance), AppColors.accent),
                        ]),
                        Padding(padding: const EdgeInsets.all(Space.s), child: Text('Ratio ${s.lieuRatio}:1 (hour for hour) · 1 day = ${s.dayHours.toInt()} h · the balance carries across years', style: const TextStyle(fontSize: 12))),
                        const Divider(),
                        const Padding(padding: EdgeInsets.all(Space.s), child: Row(children: [Icon(Icons.beach_access, color: Color(0xFF26C6DA)), SizedBox(width: Space.s), Text('LEAVE, SICK AND PAID OT', style: AppText.section)])),
                        Row(children: [
                          stat('Leave used', '${n1(leave)} d', 'of ${n1(s.allowanceDays)} d allowance', const Color(0xFF26C6DA)),
                          stat('Leave left', '${n1(s.allowanceDays - leave)} d', 'this period', const Color(0xFF26C6DA)),
                        ]),
                        Row(children: [
                          stat('Sick days', n1(sick), 'partial = ½ day', const Color(0xFFEF5350)),
                          stat('Paid OT', fmtH(paid), 'for your records', const Color(0xFFFF9800)),
                        ]),
                      ]))),
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.m),
                  child: Row(children: [
                    Expanded(child: SecondaryButton('Lieu ±', icon: Icons.edit, onPressed: () => _manual(c))),
                    const SizedBox(width: Space.s),
                    Expanded(child: SecondaryButton('Leave allowance settings', icon: Icons.tune, onPressed: () => openMe(c, page: const SettingsScreen()))),
                  ])),
              SectionHeader('Ledger (${inP.length})', trailing: TextButton(onPressed: () => s.clearDemo(), child: const Text('Clear DEMO'))),
              if (inP.isEmpty) const EmptyState('No entries in this period'),
              for (final r in inP)
                ListTile(
                    leading: Icon(
                        r.lieu > 0 ? Icons.add_circle : r.lieu < 0 ? Icons.remove_circle : r.leaveDays > 0 ? Icons.beach_access : r.sickDays > 0 ? Icons.sick : Icons.payments,
                        color: r.lieu > 0 ? Colors.lightGreen : r.lieu < 0 ? Colors.orangeAccent : r.sickDays > 0 ? const Color(0xFFEF5350) : const Color(0xFF26C6DA)),
                    title: Text(r.label),
                    subtitle: Text(fmtDY(r.date)),
                    trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(
                          r.lieu != 0 ? '${r.lieu > 0 ? '+' : '−'}${fmtH(r.lieu.abs())}' : r.paid > 0 ? '${fmtH(r.paid)} paid' : r.leaveDays > 0 ? '−${n1(r.leaveDays)} d' : '${n1(r.sickDays)} d',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontFeatures: AppText.tabular)),
                      if (r.lieu != 0) Text('bal ${fmtH(run[r]!)}', style: const TextStyle(fontSize: 12)),
                      if (r.lieu > 0 && r.paid > 0) Text('+${fmtH(r.paid)} paid', style: const TextStyle(fontSize: 12)),
                    ])),
            ]));
      });

  Future<void> _manual(BuildContext c) async {
    final h = TextEditingController(text: '12');
    final n = TextEditingController();
    final r = await showPanelDialog<bool>(
        useRootNavigator: false,
        context: c,
        builder: (_) => PanelDialog(
                title: const Text('Manual lieu adjustment'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [AppField(controller: h, label: 'Hours (negative to deduct)', numeric: true), AppField(controller: n, label: 'Reason')]),
                actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save'))]));
    final v = double.tryParse(h.text);
    if (r == true && v != null) {
      s.adj.add(Adj(dkey(DateTime.now()), v, n.text.trim().isEmpty ? 'manual' : n.text.trim()));
      s.save();
    }
  }

}
