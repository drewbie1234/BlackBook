part of 'shift.dart';

Widget swatch(ShiftType t, {double size = 18}) => Container(width: size, height: size, decoration: BoxDecoration(color: t.c, borderRadius: BorderRadius.circular(4), border: Border.all(color: Colors.white24)));
const palette = [0xFFFFB300, 0xFF5C6BC0, 0xFF26A69A, 0xFFEF6C00, 0xFFAB47BC, 0xFFEC407A, 0xFF66BB6A, 0xFF29B6F6, 0xFF8D6E63, 0xFF3A3A3A, 0xFF546E7A, 0xFFE53935];
Color onColour(Color c) => c.computeLuminance() > 0.45 ? Colors.black : Colors.white;

Widget cycleStrip(ShiftPattern p) {
  final ds = p.days;
  return Wrap(spacing: 3, runSpacing: 3, children: [
    for (var i = 0; i < ds.length; i++)
      Container(
          width: 20, height: 26, alignment: Alignment.center,
          decoration: BoxDecoration(color: p.type(ds[i]).c, borderRadius: BorderRadius.circular(4)),
          child: Text(p.type(ds[i]).name.substring(0, 1), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: onColour(p.type(ds[i]).c)))),
  ]);
}

Widget legend(ShiftPattern p, {void Function(ShiftType)? onTap}) => Wrap(spacing: Space.s, runSpacing: Space.xs, children: [
      for (final t in p.types.where((t) => p.days.contains(t.id))) AppChip(t.off ? t.name : '${t.name} ${t.times}', color: t.c, onTap: onTap == null ? null : () => onTap(t)),
    ]);

String excLabel(Exc e) => switch (e.kind) {
      'overtime' => 'OT ${fmtH(e.paid + e.lieu)} (${fmtH(e.paid)} paid / ${fmtH(e.lieu)} lieu)',
      'holiday' => e.half ? 'Holiday ½ day' : 'Holiday',
      'sick' => e.half ? 'Sick partial ${fmtH(e.hours)}' : 'Sick',
      'swap' => 'Swap → ${ShiftStore.i.pattern?.type(e.type ?? 'O').name ?? ''}',
      'training' => 'Training ${fmtH(e.hours)}',
      'lieu' => 'Lieu taken ${fmtH(e.hours)}',
      _ => e.note.isEmpty ? 'Note' : e.note,
    };

/// v2.17: month snap on the calendar (on = each month settles at the top; off = free scroll through weeks). Remembered.
final monthSnap = ValueNotifier<bool>(true);
const _kSnap = 'fixit_month_snap';
Future<void> loadMonthSnap() async { try { monthSnap.value = (await SharedPreferences.getInstance()).getBool(_kSnap) ?? true; } catch (_) {} }
Future<void> setMonthSnap(bool v) async { monthSnap.value = v; try { await (await SharedPreferences.getInstance()).setBool(_kSnap, v); } catch (_) {} }

class ShiftTab extends StatefulWidget {
  final bool agenda;
  const ShiftTab({super.key, this.agenda = false});
  @override
  State<ShiftTab> createState() => _ShiftTabState();
}

class _ShiftTabState extends State<ShiftTab> {
  final s = ShiftStore.i;
  late bool agenda = widget.agenda;
  // Month list: infinite both ways via a centre sliver. Offset 0 = start of the current month.
  // v2.16: compact cells so a whole month plus the next month's first weeks fit under the hero.
  static const cellH = 38.0, monthHead = 28.0, monthH = monthHead + 6 * (cellH + 3), dayH = 80.0;
  final base = DateTime.utc(DateTime.now().year, DateTime.now().month, 1);
  final today = du(DateTime.now());
  final mc = ScrollController(), ac = ScrollController();
  final centreM = UniqueKey(), centreA = UniqueKey();
  final label = ValueNotifier<String>('');
  int _shown = 0;
  bool _snapping = false;

  DateTime _m(int i) => DateTime.utc(base.year, base.month + i, 1);
  String _ml(DateTime m) => '${_moLong[m.month - 1]} ${m.year}';

  @override
  void initState() {
    super.initState();
    label.value = _ml(base);
    mc.addListener(() {
      final i = ((mc.offset + monthH * 0.35) / monthH).floor();
      if (i != _shown) { _shown = i; label.value = _ml(_m(i)); }
    });
    ac.addListener(() {
      final d = today.add(Duration(days: ((ac.offset + dayH * 0.5) / dayH).floor()));
      label.value = '${_moLong[d.month - 1]} ${d.year}';
    });
  }

  @override
  void dispose() { mc.dispose(); ac.dispose(); super.dispose(); }

  void _goMonth(int i) => mc.animateTo(i * monthH, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
  void _step(int d) {
    if (agenda) {
      ac.animateTo(ac.offset + d * 7 * dayH, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    } else {
      _goMonth((mc.offset / monthH).round() + d);
    }
  }
  void _today() {
    if (agenda) {
      ac.animateTo(0, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
    } else {
      _goMonth(0);
    }
  }

  /// Settle on the nearest month start after a fling.
  bool _onEnd(ScrollNotification n) {
    if (n is ScrollEndNotification && monthSnap.value && !_snapping && mc.hasClients) {
      final target = (mc.offset / monthH).round() * monthH;
      if ((target - mc.offset).abs() > 1) {
        _snapping = true;
        Future.microtask(() => mc.animateTo(target, duration: const Duration(milliseconds: 220), curve: Curves.easeOut).whenComplete(() => _snapping = false));
      }
    }
    return false;
  }

  void _info(BuildContext c, ShiftPattern p) => showAppSheet(
      context: c,
      title: 'Pattern & key',
      builder: (_) => ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: Space.l), children: [
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.m),
                child: Row(children: [
                  Expanded(child: legend(p, onTap: (t) => editColour(c, t))),
                  IconButton(key: const Key('edit_colours'), tooltip: 'Shift colours', onPressed: () => editColour(c, null), icon: const Icon(Icons.palette)),
                ])),
            Padding(padding: const EdgeInsets.all(Space.m), child: Wrap(spacing: Space.s, runSpacing: Space.xs, children: [for (final k in kinds.values) AppChip(k.label, icon: k.icon, color: k.color)])),
            Padding(padding: const EdgeInsets.symmetric(horizontal: Space.m), child: cycleStrip(p)),
            AppTile(icon: Icons.repeat, title: p.name, subtitle: '${p.length}-day cycle · ${p.summary}', onTap: () => go(c, ShiftWizard(start: p))),
            AppTile(icon: Icons.account_balance_wallet, title: 'Leave register', subtitle: 'Lieu balance, annual leave, sick, paid OT', onTap: () => go(c, const LeaveScreen())),
          ]));

  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: s,
      builder: (_, _) {
        final p = s.pattern;
        final scheme = Theme.of(c).colorScheme;
        return Scaffold(
            appBar: topBar(c, 'Shift', more: [
              if (p != null) BarAction('shift_info', 'Pattern, key & colours', Icons.palette, () => _info(c, p)),
              BarAction('leave', 'Leave register', Icons.account_balance_wallet, () => go(c, const LeaveScreen())),
              BarAction('pattern', p == null ? 'Set up shift pattern' : 'Edit pattern', Icons.edit_calendar, () => go(c, ShiftWizard(start: p))),
            ]),
            body: !s.loaded
                ? const Center(child: CircularProgressIndicator())
                : p == null
                    ? Padding(
                        padding: const EdgeInsets.all(Space.l),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          const EmptyState('No shift pattern yet', icon: Icons.calendar_month),
                          const SizedBox(height: Space.l),
                          PrimaryButton('Create my shift pattern', icon: Icons.add, onPressed: () => go(c, const ShiftWizard())),
                        ]))
                    : Column(children: [
                        // v2.15: shortcuts live in the hero as low-key pills (was a separate chip row).
                        NextShiftCard(store: s, quick: [
                          HeroQuick('Leave register', Icons.account_balance_wallet, () => go(c, const LeaveScreen()), key: const Key('leave_pill')),
                          HeroQuick('Edit pattern', Icons.edit_calendar, () => go(c, ShiftWizard(start: p)), key: const Key('pattern_pill')),
                          HeroQuick('Key & colours', Icons.palette, () => _info(c, p), key: const Key('key_pill')),
                        ]),
                        // Sticky header: label follows the scroll; arrows optional; Today jumps back.
                        Padding(
                            padding: const EdgeInsets.fromLTRB(Space.xs, 0, Space.s, 0),
                            child: Row(children: [
                              IconButton(visualDensity: VisualDensity.compact, tooltip: agenda ? 'Previous week' : 'Previous month', icon: const Icon(Icons.chevron_left), onPressed: () => _step(-1)),
                              Expanded(child: ValueListenableBuilder(valueListenable: label, builder: (_, v, _) => Text(v, key: const Key('month_label'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(c).textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w800)))),
                              IconButton(visualDensity: VisualDensity.compact, tooltip: agenda ? 'Next week' : 'Next month', icon: const Icon(Icons.chevron_right), onPressed: () => _step(1)),
                              if (!agenda)
                                ValueListenableBuilder<bool>(
                                    valueListenable: monthSnap,
                                    builder: (_, on, _) => IconButton(
                                        key: const Key('snap_toggle'),
                                        visualDensity: VisualDensity.compact,
                                        tooltip: on ? 'Month snap on: tap for free scroll' : 'Free scroll: tap to snap to months',
                                        isSelected: on,
                                        onPressed: () { setMonthSnap(!on); snack(c, on ? 'Free scroll through weeks' : 'Snaps to whole months'); },
                                        icon: Icon(on ? Icons.view_day : Icons.swap_vert, size: 20, color: on ? AppColors.accent.withValues(alpha: .85) : scheme.outline))),
                              TextButton.icon(key: const Key('today_btn'), style: TextButton.styleFrom(visualDensity: VisualDensity.compact), onPressed: _today, icon: const Icon(Icons.today, size: 18), label: const Text('Today')),
                              IconButton(
                                  key: const Key('view_toggle'),
                                  tooltip: agenda ? 'Month view' : 'Agenda view',
                                  icon: Icon(agenda ? Icons.calendar_view_month : Icons.view_agenda),
                                  onPressed: () => setState(() {
                                        agenda = !agenda;
                                        label.value = _ml(base);
                                        _shown = 0;
                                      })),
                            ])),
                        if (!agenda) Padding(padding: const EdgeInsets.symmetric(horizontal: Space.s), child: Row(children: [for (final w in _wd) Expanded(child: Center(child: Text(w.substring(0, 2), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .3, color: scheme.outline))))])),
                        const Divider(height: 6),
                        Expanded(child: agenda ? _agenda(c, p) : _months(c)),
                      ]));
      });

  Widget _months(BuildContext c) => GestureDetector(
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() > 150) _step(v < 0 ? 1 : -1);
      },
      child: NotificationListener<ScrollNotification>(
          onNotification: _onEnd,
          child: CustomScrollView(controller: mc, center: centreM, slivers: [
            SliverFixedExtentList(itemExtent: monthH, delegate: SliverChildBuilderDelegate((_, i) => _monthBlock(c, _m(-i - 1)))),
            SliverFixedExtentList(key: centreM, itemExtent: monthH, delegate: SliverChildBuilderDelegate((_, i) => _monthBlock(c, _m(i)))),
          ])));

  Widget _monthBlock(BuildContext c, DateTime month) {
    final startGrid = month.subtract(Duration(days: month.weekday - 1));
    final scheme = Theme.of(c).colorScheme;
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.s),
        child: Column(children: [
          SizedBox(height: monthHead, child: Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.only(left: Space.s), child: Text(_ml(month), style: const TextStyle(fontSize: 13, letterSpacing: .4, fontWeight: FontWeight.w800, color: AppColors.accent))))),
          for (var r = 0; r < 6; r++)
            Row(children: [
              for (var col = 0; col < 7; col++)
                Builder(builder: (_) {
                  final d = startGrid.add(Duration(days: r * 7 + col));
                  final t = s.effective(d)!;
                  final ex = s.on(d);
                  final isToday = d == today;
                  return Expanded(
                      child: Opacity(
                          opacity: d.month == month.month ? 1 : 0.3,
                          child: InkWell(
                              key: Key('day_${dkey(d)}_${month.month}'),
                              onTap: () => openDay(c, d),
                              child: Container(
                                  height: cellH,
                                  margin: const EdgeInsets.all(1.5),
                                  decoration: BoxDecoration(
                                      color: t.off ? t.c.withValues(alpha: 0.28) : t.c.withValues(alpha: s.absent(d) ? 0.35 : 0.9),
                                      borderRadius: BorderRadius.circular(Radii.s),
                                      border: Border.all(color: isToday ? Colors.white : (t.off ? scheme.outlineVariant.withValues(alpha: .5) : Colors.transparent), width: isToday ? 2.5 : 1)),
                                  child: Stack(children: [
                                    Positioned(left: 4, top: 2, child: Text('${d.day}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, fontFeatures: AppText.tabular, color: t.off ? scheme.onSurface : onColour(t.c)))),
                                    if (!t.off) Positioned(right: 4, top: 2, child: Text(t.name.substring(0, 1), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11, color: onColour(t.c).withValues(alpha: .75)))),
                                    Positioned(
                                        left: 1, right: 1, bottom: 1,
                                        child: Wrap(alignment: WrapAlignment.center, spacing: 1, children: [
                                          for (final e in ex.take(3))
                                            Container(padding: const EdgeInsets.all(1), decoration: BoxDecoration(color: kinds[e.kind]!.color, shape: BoxShape.circle), child: Icon(kinds[e.kind]!.icon, size: 9, color: Colors.black)),
                                        ])),
                                  ])))));
                }),
            ]),
        ]));
  }

  Widget _agenda(BuildContext c, ShiftPattern p) => CustomScrollView(controller: ac, center: centreA, slivers: [
        SliverFixedExtentList(itemExtent: dayH, delegate: SliverChildBuilderDelegate((_, i) => _dayRow(c, p, today.subtract(Duration(days: i + 1))))),
        SliverFixedExtentList(key: centreA, itemExtent: dayH, delegate: SliverChildBuilderDelegate((_, i) => _dayRow(c, p, today.add(Duration(days: i))))),
      ]);

  Widget _dayRow(BuildContext c, ShiftPattern p, DateTime d) {
    final t = s.effective(d)!;
    final ex = s.on(d);
    final sp = t.span(d);
    final hrs = sp == null ? 0.0 : sp.$2.difference(sp.$1).inMinutes / 60;
    final others = s.showTeams ? s.teams.where((tm) => tm.offset != 0 && !p.on(d, offset: tm.offset).off).map((tm) => '${tm.name}: ${p.on(d, offset: tm.offset).name}').join(' · ') : '';
    final isToday = d == today;
    final sub = [
      if (!t.off && hrs != t.nominalHours) 'Clock change: ${fmtH(hrs)}',
      ...ex.map(excLabel),
      if (others.isNotEmpty) others,
    ].join(' · ');
    return InkWell(
        onTap: () => openDay(c, d),
        child: Container(
            padding: const EdgeInsets.symmetric(horizontal: Space.m),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: d.weekday == 1 ? AppColors.accent.withValues(alpha: 0.6) : Colors.white10, width: d.weekday == 1 ? 2 : 1))),
            child: Row(children: [
              Container(
                  width: 56, height: 60, alignment: Alignment.center,
                  decoration: BoxDecoration(color: t.off ? t.c.withValues(alpha: 0.28) : t.c, borderRadius: BorderRadius.circular(Radii.m), border: Border.all(color: isToday ? Colors.white : Colors.white24, width: isToday ? 3 : 1)),
                  child: Text('${_wd[d.weekday - 1]}\n${d.day}', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, height: 1.1, color: t.off ? null : onColour(t.c)))),
              const SizedBox(width: Space.m),
              Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${t.off ? 'Off' : '${t.name} ${t.times}'}${d.day == 1 ? '  ·  ${_moLong[d.month - 1]}' : ''}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                if (sub.isNotEmpty) Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: ex.isNotEmpty ? AppColors.accent : null)),
              ])),
              if (isToday) const AppChip('Today', color: AppColors.accent),
            ])));
  }
}

class NextShiftCard extends StatelessWidget {
  final ShiftStore store;
  final List<HeroQuick> quick;
  const NextShiftCard({super.key, required this.store, this.quick = const []});
  @override
  Widget build(BuildContext c) {
    final now = DateTime.now();
    final today = du(now);
    for (var i = -1; i < 120; i++) {
      final d = today.add(Duration(days: i));
      final t = store.effective(d);
      if (t == null || t.off || store.absent(d)) continue;
      final sp = t.span(d)!;
      if (!sp.$2.isAfter(now)) continue;
      final onNow = !sp.$1.isAfter(now);
      final until = sp.$1.difference(now);
      final hrs = sp.$2.difference(sp.$1).inMinutes / 60;
      final when = onNow ? 'On now · ends ${two(sp.$2.hour)}:${two(sp.$2.minute)}' : 'Starts in ${until.inDays > 0 ? '${until.inDays} d ' : ''}${until.inHours % 24} h ${until.inMinutes % 60} min';
      // v2.16: the shared section hero (Banner by default), tinted with the shift colour.
      return HeroHeader(
          section: true,
          heroKey: const Key('next_shift_card'),
          statsKey: const Key('shift_stats'),
          eyebrow: onNow ? 'On shift' : 'Next shift',
          title: '${t.name} · ${fmtD(d)}',
          subtitle: '${two(sp.$1.hour)}:${two(sp.$1.minute)} → ${t.crosses ? '${fmtD(sp.$2)} ' : ''}${two(sp.$2.hour)}:${two(sp.$2.minute)} · ${fmtH(hrs)}${hrs != t.nominalHours ? ' (clock change)' : ''}\n$when',
          icon: t.crosses ? Icons.nights_stay : Icons.wb_sunny,
          color: t.c,
          stats: shiftHeroStats(store),
          // v2.17.2: the shift key sits in the search slot, so this hero is exactly the standard height.
          bottom: store.pattern == null ? null : SingleChildScrollView(
              key: const Key('hero_legend'),
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final ty in store.pattern!.types.where((x) => store.pattern!.days.contains(x.id)))
                  Container(
                      margin: const EdgeInsets.only(right: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .28), borderRadius: BorderRadius.circular(Radii.pill), border: Border.all(color: ty.c.withValues(alpha: .6))),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Container(width: 10, height: 10, decoration: BoxDecoration(color: ty.off ? Colors.transparent : ty.c, shape: BoxShape.circle, border: Border.all(color: Colors.white70))),
                        const SizedBox(width: 6),
                        Text(ty.off ? ty.name : '${ty.name} ${ty.times}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                      ])),
              ])),
          quick: quick);
    }
    return const Card(child: EmptyState('No upcoming shifts'));
  }
}

/// Instant colour editor: changes save straight to the store, and every view
/// (month, agenda, legend, cycle strip, Next shift card, Home tiles) rebuilds from it.
void editColour(BuildContext c, ShiftType? only) => showAppSheet(
    context: c,
    title: 'Shift colours',
    builder: (_) => ListenableBuilder(
        listenable: ShiftStore.i,
        builder: (ctx, _) {
          final p = ShiftStore.i.pattern!;
          return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
            for (final t in p.types.where((t) => only == null || t.id == only.id)) ...[
              Padding(padding: const EdgeInsets.only(top: Space.m, bottom: Space.s), child: Row(children: [swatch(t, size: 22), const SizedBox(width: Space.s), Text(t.name, style: const TextStyle(fontWeight: FontWeight.w700))])),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final col in palette)
                  InkWell(
                      key: Key('col_${t.id}_$col'),
                      customBorder: const CircleBorder(),
                      onTap: () => ShiftStore.i.setColour(t.id, col),
                      child: Container(width: 44, height: 44, decoration: BoxDecoration(color: Color(col), shape: BoxShape.circle, border: Border.all(color: t.color == col ? Colors.white : Colors.white24, width: t.color == col ? 4 : 1)))),
              ]),
            ],
          ]);
        }));

void openDay(BuildContext c, DateTime d) => showAppSheet(context: c, isScrollControlled: true, builder: (_) => DayPanel(date: d));

class DayPanel extends StatefulWidget {
  final DateTime date;
  final bool page;
  const DayPanel({super.key, required this.date, this.page = false});
  @override
  State<DayPanel> createState() => _DayPanelState();
}

class _DayPanelState extends State<DayPanel> {
  final s = ShiftStore.i;
  @override
  Widget build(BuildContext c) {
    final d = widget.date;
    final p = s.pattern!;
    final base = p.on(d);
    final t = s.effective(d)!;
    final sp = t.span(d);
    final hrs = sp == null ? 0.0 : sp.$2.difference(sp.$1).inMinutes / 60;
    final ex = s.on(d);
    final body = ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: Space.l), children: [
      Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0), child: Text(fmtDY(d), style: Theme.of(c).textTheme.headlineSmall!.copyWith(fontWeight: FontWeight.w800))),
      ListTile(
          leading: swatch(t, size: 28),
          title: Text(t.off ? 'Off (rest day)' : '${t.name} ${t.times}', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(['Cycle day ${p.cycleIndex(d) + 1} of ${p.length}', if (t.id != base.id) 'pattern: ${base.name}', if (!t.off) fmtH(hrs), if (!t.off && hrs != t.nominalHours) 'clock change'].join(' · '))),
      if (s.showTeams && s.teams.isNotEmpty)
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final tm in s.teams)
                Builder(builder: (_) {
                  final tt = p.on(d, offset: tm.offset);
                  return AppChip('${tm.name}: ${tt.off ? 'Off' : tt.name}', color: tt.c);
                }),
            ])),
      const SectionHeader('Entries for this day'),
      if (ex.isEmpty) const EmptyState('None – the pattern applies'),
      for (final e in List.of(ex))
        ListTile(
            leading: Icon(kinds[e.kind]!.icon, color: kinds[e.kind]!.color),
            title: Text(excLabel(e)),
            subtitle: e.note.isEmpty || e.kind == 'note' ? null : Text(e.note),
            trailing: IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => s.remove(d, e)))),
      const SectionHeader('Add'),
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.m),
          child: GridView.count(
              crossAxisCount: 3, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: Space.s, crossAxisSpacing: Space.s, childAspectRatio: 1.35,
              children: [
                for (final k in kinds.entries)
                  FilledButton.tonal(
                      key: Key('exc_${k.key}'),
                      style: FilledButton.styleFrom(padding: EdgeInsets.zero, backgroundColor: k.value.color.withValues(alpha: 0.18), foregroundColor: k.value.color),
                      onPressed: () async {
                        final e = await dayEntryForm(c, k.key, t);
                        if (e == null) return;
                        setState(() => s.add(d, e));
                        // v2.9: choosing an entry / shift type closes the quick slide panel (the full Day page stays open).
                        if (!widget.page && c.mounted) Navigator.of(c).maybePop();
                      },
                      child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(k.value.icon, size: 28), Text(k.value.label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))])),
              ])),
    ]);
    if (widget.page) return Scaffold(appBar: bar('Day'), body: body);
    return SafeArea(child: ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.85), child: body));
  }
}

/// The form used by the day panel. A variable so tests can stand in for the user filling it.
Future<Exc?> Function(BuildContext c, String kind, ShiftType today) dayEntryForm = excForm;

Future<Exc?> excForm(BuildContext c, String kind, ShiftType today) => showPanelDialog<Exc>(useRootNavigator: false, context: c, builder: (_) => ExcForm(kind: kind, today: today));

class ExcForm extends StatefulWidget {
  final String kind;
  final ShiftType today;
  const ExcForm({super.key, required this.kind, required this.today});
  @override
  State<ExcForm> createState() => _ExcFormState();
}

class _ExcFormState extends State<ExcForm> {
  final s = ShiftStore.i;
  late final hours = TextEditingController(text: widget.kind == 'lieu' ? _f(widget.today.off ? s.dayHours : widget.today.nominalHours) : widget.kind == 'training' ? '4' : widget.kind == 'sick' ? '4' : '12');
  final paidCtl = TextEditingController(text: '6');
  final note = TextEditingController();
  bool half = false;
  String? type;
  String split = 'lieu';
  static String _f(double v) => v == v.roundToDouble() ? v.toInt().toString() : '$v';

  @override
  Widget build(BuildContext c) {
    final k = kinds[widget.kind]!;
    final p = s.pattern!;
    final h = double.tryParse(hours.text) ?? 0;
    final paid = split == 'paid' ? h : split == 'lieu' ? 0.0 : (double.tryParse(paidCtl.text) ?? 0).clamp(0, h).toDouble();
    final lieuH = h - paid;
    return PanelDialog(
        title: Row(children: [Icon(k.icon, color: k.color), const SizedBox(width: Space.s), Text(k.label)]),
        content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (widget.kind == 'overtime') ...[
            AppField(controller: hours, label: 'Overtime hours', numeric: true, onChanged: (_) => setState(() {})),
            SegmentedButton<String>(
                segments: const [ButtonSegment(value: 'paid', label: Text('Paid')), ButtonSegment(value: 'lieu', label: Text('Lieu')), ButtonSegment(value: 'split', label: Text('Split'))],
                selected: {split},
                onSelectionChanged: (v) => setState(() => split = v.first)),
            if (split == 'split') Padding(padding: const EdgeInsets.only(top: Space.m), child: AppField(controller: paidCtl, label: 'Of which paid (h)', numeric: true, onChanged: (_) => setState(() {}))),
            const SizedBox(height: Space.s),
            Text('Paid ${fmtH(paid)} · Lieu ${fmtH(lieuH)} → banks ${fmtH(lieuH * s.lieuRatio)} lieu (${s.lieuRatio}:1)', style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: Space.m),
            _typePick(p, 'Shift worked (optional)'),
          ],
          if (widget.kind == 'holiday' || widget.kind == 'sick')
            SegmentedButton<bool>(
                segments: [const ButtonSegment(value: false, label: Text('Full day')), ButtonSegment(value: true, label: Text(widget.kind == 'sick' ? 'Partial' : 'Half day'))],
                selected: {half},
                onSelectionChanged: (v) => setState(() => half = v.first)),
          if (widget.kind == 'sick' && half) Padding(padding: const EdgeInsets.only(top: Space.m), child: AppField(controller: hours, label: 'Hours off sick', numeric: true)),
          if (widget.kind == 'swap') _typePick(p, 'Work this shift instead'),
          if (widget.kind == 'training') AppField(controller: hours, label: 'Training hours', numeric: true),
          if (widget.kind == 'lieu') ...[
            AppField(controller: hours, label: 'Lieu hours used', numeric: true),
            Text('Defaults to this day\'s shift length. ${s.dayHours.toInt()} h = 1 day.', style: const TextStyle(fontSize: 12)),
          ],
          const SizedBox(height: Space.m),
          AppField(controller: note, label: widget.kind == 'note' ? 'Note' : 'Note (optional)', maxLines: 3, onChanged: (_) => setState(() {})),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
              onPressed: (widget.kind == 'swap' && type == null) || (widget.kind == 'note' && note.text.trim().isEmpty)
                  ? null
                  : () => Navigator.pop(c, Exc(widget.kind, paid: widget.kind == 'overtime' ? paid : 0, lieu: widget.kind == 'overtime' ? lieuH : 0, hours: widget.kind == 'overtime' ? 0 : h, type: type, half: half, note: note.text.trim())),
              child: const Text('Save')),
        ]);
  }

  Widget _typePick(ShiftPattern p, String label) => DropdownButtonFormField<String>(
      initialValue: type,
      decoration: InputDecoration(labelText: label),
      items: [for (final t in p.types) DropdownMenuItem(value: t.id, child: Row(children: [swatch(t), const SizedBox(width: Space.s), Text(t.off ? t.name : '${t.name} ${t.times}')]))],
      onChanged: (v) => setState(() => type = v));
}


/// Lieu, leave left, overtime this leave year and days to rest, as count-up stats.
/// v2.16: the shift numbers as shared hero stats (lieu, leave left, overtime this leave year, days to rest).
List<HeroStat> shiftHeroStats(ShiftStore s) {
  final ys = s.leaveYearStart(DateTime.now());
  final ye = DateTime.utc(ys.year + 1, ys.month, ys.day);
  final rows = ledger(s).where((r) => !r.date.isBefore(ys) && r.date.isBefore(ye)).toList();
  final lv = leaveSummary(s);
  final ot = rows.fold(0.0, (a, r) => a + r.paid) + rows.where((r) => r.label.startsWith('Overtime')).fold(0.0, (a, r) => a + r.lieu);
  final rest = s.pattern == null ? 0 : (daysToRest(s) ?? 0);
  num n(double v) => v % 1 == 0 ? v.round() : double.parse(v.toStringAsFixed(1));
  return [HeroStat('lieu', value: n(lv.lieu), suffix: ' h'), HeroStat('leave left', value: n(lv.alLeft), suffix: ' d'), HeroStat('OT this year', value: n(ot), suffix: ' h'), HeroStat('to rest', value: rest, suffix: ' d')];
}

