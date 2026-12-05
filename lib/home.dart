// Black Book Home: hero (greeting, next shift, search) + glanceable leave/shift stats, then shortcuts.
import 'dart:async';
import 'package:flutter/material.dart';
import 'blackbook.dart';
import 'main.dart';
import 'onboarding.dart' show TourBanner;
import 'backups.dart' show BackupsScreen;
import 'ds.dart';
import 'data.dart';
import 'hub.dart';
import 'shift.dart';
import 'parts.dart';
import 'calcs.dart';
import 'screens.dart';
import 'crew.dart';
import 'emu_store.dart' show EmuStore;
import 'team.dart' show TeamStore;
import 'clock_dot.dart';
import 'quick_photo.dart' show QuickInboxScreen;
import 'vault.dart' show VaultScreen, VaultStore;
import 'store.dart' show inboxRef;

const _wdS = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _moL = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

class HomeTab extends StatefulWidget {
  const HomeTab({super.key, this.initialScroll = 0});
  final double initialScroll;
  @override
  State<HomeTab> createState() => _HomeState();
}

class _HomeState extends State<HomeTab> {
  late final sc = ScrollController(initialScrollOffset: widget.initialScroll);
  // v2.9: one static hint. (It used to rotate every 3 s via setState, rebuilding the whole Home tab.)
  static const hint = 'Search parts, assets, jobs… e.g. M8';

  @override
  void dispose() { sc.dispose(); super.dispose(); }

  // v2.36: Shift lives on Home (the next-shift card); Leave is one tap from it
  void _leave() => go(context, const LeaveScreen());
  void _shift() => go(context, const ShiftTab());

  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: ShiftStore.i,
      builder: (_, _) {
        final gl = glove.value;
        return Scaffold(
            appBar: topBar(c, appName, titleWidget: const BrandLockup()),
            body: ListView(controller: sc, padding: const EdgeInsets.only(bottom: Space.xl), children: [
              // v2.17: Home is the hub. The standard Banner hero (same size as every tab) carries the shift and the search;
              // below it, one compact tile per area of the app, then recent items.
              Appear(0, child: NextShiftHero(onTap: _shift, onLeave: _leave, search: _search(c))),
              const TourBanner(), // v2.11: one-time offer for people who upgraded
              HomeCrewCard(onTap: () => tabIndex.value = kTabTeam), // v2.33
              Appear(2, child: _hub(c, gl)),
              Appear(4, child: _recents(c)),
            ]));
      });

  // ---------- Search (inside the hero) ----------
  Widget _search(BuildContext c) => AppSearchField(
      key: const Key('home_search'),
      hint: hint,
      onTap: () => go(c, const GlobalSearch()),
      trailing: [IconButton(tooltip: 'Photo search (mock)', visualDensity: VisualDensity.compact, icon: const Icon(Icons.photo_camera, size: 20), onPressed: () => pickPhoto(c, title: 'Photo search (mock)'))]);

  // ---------- Hub: one tile per area ----------
  void _tab(int i) => tabIndex.value = i;
  void _ref(BuildContext c, int sub) { refSub.value = sub; tabIndex.value = kTabRef; } // v2.36.1: Ref is a tab again
  Widget _hub(BuildContext c, bool gl) {
    final crew = CrewStore.i;
    final tiles = <(String, IconData, String, Color, VoidCallback)>[
      ('Assets', Icons.precision_manufacturing, '${assets.length}', AppColors.assets, () => _tab(1)),
      ('Jobs', Icons.build, '${jobs.length}', AppColors.jobs, () => _tab(2)),
      ('Parts', Icons.inventory_2, '${PartsStore.i.parts.length}', AppColors.parts, () => _tab(kTabParts)),
      ('Shift', Icons.calendar_month, 'Rota, leave', AppColors.shift, _shift),
      ('Tools & reference', Icons.menu_book, 'Tables, calcs, docs', AppColors.ref, () => _ref(c, 0)),
      ('Vault', Icons.key, VaultStore.i.entries.isEmpty ? 'Set up' : '${VaultStore.i.entries.length}', AppColors.vault, () => go(c, const VaultScreen())),
      ('Photos', Icons.photo_camera, '${inboxRef().length} inbox', AppColors.section['Photos']!, () => go(c, const QuickInboxScreen())),
      ('Team', Icons.groups, TeamStore.i.noTeam ? 'Join or start' : TeamStore.i.teamName, crewColour, () => _tab(kTabTeam)), // v2.36.2: Backups live under Settings › Storage & backups
    ];
    final scheme = Theme.of(c).colorScheme;
    Widget tile((String, IconData, String, Color, VoidCallback) t) => Material(
        key: Key('hub_${t.$1 == 'Tools & reference' ? 'reference' : t.$1.toLowerCase()}'),
        color: Color.lerp(scheme.surfaceContainerHigh, t.$4, .06),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.m), side: BorderSide(color: t.$4.withValues(alpha: .28))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            onTap: t.$5,
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(t.$2, size: gl ? 28 : 24, color: t.$4),
                  const SizedBox(height: 5),
                  Text(t.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
                  Text(t.$3, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant, fontFeatures: AppText.tabular)),
                ])))));
    return ListenableBuilder(
        listenable: Listenable.merge([crew, TeamStore.i, EmuStore.i]),
        builder: (_, _) => Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('EVERYTHING', style: AppText.section),
              const SizedBox(height: Space.s),
              GridView.count(
                  key: const Key('home_hub'),
                  crossAxisCount: gl ? 3 : 4, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 6, crossAxisSpacing: 6, childAspectRatio: gl ? 1.25 : 1.0,
                  children: [for (final t in tiles) tile(t)]),
            ])));
  }

  Widget _recents(BuildContext c) {
    final j = jobs.where((x) => x.id == 'J-0142').firstOrNull ?? jobs.firstOrNull;
    final noShift = ShiftStore.i.pattern == null;
    return Padding(
        padding: const EdgeInsets.fromLTRB(Space.s, Space.l, Space.s, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (noShift || assets.isEmpty || PartsStore.i.parts.isEmpty || jobs.isEmpty) ...[
            const Padding(padding: EdgeInsets.symmetric(horizontal: Space.s), child: Text('GET STARTED', key: Key('get_started'), style: AppText.section)),
            if (assets.isEmpty && jobs.isEmpty) AppTile(key: const Key('home_restore'), icon: Icons.restore, color: AppColors.health, title: 'Restore from backup', subtitle: 'From Downloads/Black Book, a file or another phone', onTap: () => go(c, const BackupsScreen())),
            if (noShift) AppTile(icon: Icons.calendar_month, color: AppColors.shift, title: 'Set up your shift pattern', subtitle: 'Next shift, leave and overtime on Home', onTap: _shift),
            if (assets.isEmpty) AppTile(icon: Icons.precision_manufacturing, color: AppColors.assets, title: 'Add your first machine', subtitle: 'Or a cell / area to group machines', onTap: () => tabIndex.value = 1),
            if (PartsStore.i.parts.isEmpty) AppTile(icon: Icons.upload_file, color: AppColors.parts, title: 'Import a CSV', subtitle: 'Your assets or stores list, built from your own headers', onTap: () => go(c, const ImportScreen())),
            if (jobs.isEmpty) AppTile(icon: Icons.build, color: AppColors.jobs, title: 'Log your first job', subtitle: 'Photos, voice, steps and parts used', onTap: () => tabIndex.value = 2),
            const SizedBox(height: Space.m),
          ],
          const Padding(padding: EdgeInsets.symmetric(horizontal: Space.s), child: Text('RECENT', style: AppText.section)),
          if (j != null) ListTile(leading: jobThumb(c, j, size: 44), title: Text('${j.id} ${j.title}'), subtitle: Text('${j.date} · ${j.steps.length} steps'), trailing: const Icon(Icons.chevron_right), onTap: () => go(c, JobScreen(job: j))),
          ListTile(leading: const SizedBox(width: 50, child: Icon(Icons.calculate, color: Color(0xFFFFD54F))), title: const Text('Star/delta currents'), subtitle: const Text('Calculator'), trailing: const Icon(Icons.chevron_right), onTap: () => go(c, CalcScreen(calc: calcs.firstWhere((k) => k.name == 'Star/delta currents')))),
        ]));
  }
}

/// Large next-shift hero, tinted with the shift-type colour, with live countdown,
/// progress through the shift when on, and the next 14 days as colour dots.
class NextShiftHero extends StatefulWidget {
  final VoidCallback onTap;
  final VoidCallback? onLeave;
  /// v2.17: the compact search field shown inside the hero.
  final Widget? search;
  const NextShiftHero({super.key, required this.onTap, this.onLeave, this.search});
  @override
  State<NextShiftHero> createState() => _HeroState();
}

class _HeroState extends State<NextShiftHero> {
  Timer? t;
  @override
  void initState() {
    super.initState();
    t = Timer.periodic(const Duration(seconds: 30), (_) { if (mounted && TickerMode.valuesOf(context).enabled && (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) == AppLifecycleState.resumed) setState(() {}); }); // v2.30.3: only when on screen
  }
  @override
  void dispose() { t?.cancel(); super.dispose(); }

  @override
  Widget build(BuildContext c) {
    final s = ShiftStore.i;
    final now = DateTime.now();
    final ns = s.loaded ? nextShift(s) : null;
    if (ns == null) {
      return Padding(padding: const EdgeInsets.symmetric(horizontal: Space.l), child: Card(child: ListTile(leading: const Icon(Icons.calendar_month), title: const Text('Set up your shift pattern'), onTap: widget.onTap)));
    }
    final col = ns.t.c;
    final on = !ns.start.isAfter(now);
    final d = on ? ns.end.difference(now) : ns.start.difference(now);
    final frac = on ? (now.difference(ns.start).inSeconds / ns.end.difference(ns.start).inSeconds).clamp(0.0, 1.0) : 0.0;
    final hrs = ns.end.difference(ns.start).inMinutes / 60;
    String hm(DateTime x) => '${two(x.hour)}:${two(x.minute)}';
    final cd = d.inDays > 0 ? '${d.inDays}d ${d.inHours % 24}h ${two(d.inMinutes % 60)}m' : '${d.inHours}h ${two(d.inMinutes % 60)}m';
    final dayLbl = ns.day == du(now) ? 'Today' : ns.day == du(now).add(const Duration(days: 1)) ? 'Tomorrow' : '${_wdS[ns.day.weekday - 1]} ${ns.day.day} ${_moL[ns.day.month - 1].substring(0, 3)}';
    const fg = Colors.white;
    final today = du(now);
    final all = shiftHeroStats(s);
    // v2.16: the same shared section hero as every other tab (Banner by default), keeping the live shift info.
    return HeroHeader(
        section: true,
        heroKey: const Key('next_hero'),
        onTap: widget.onTap,
        eyebrow: on ? 'On now' : 'Next shift',
        title: '${ns.t.name} · $dayLbl',
        subtitle: '${hm(ns.start)} → ${hm(ns.end)}${ns.t.crosses ? ' (+1)' : ''} · ${fmtH(hrs)}${hrs != ns.t.nominalHours ? ' · clock change' : ''}\n${on ? '${(frac * 100).round()}% through the shift' : 'Tap for your shift calendar'}',
        icon: ns.t.crosses ? Icons.nights_stay : Icons.wb_sunny,
        color: col,
        stats: [all[0], all[2], all[3]],
        // v2.18: standard hero structure: round badge (rings with shift progress when on), eyebrow, title with the
        // countdown, then a slimmer 14-day strip in place of the blurb. Laid over the standard row, so heights match.
        head: Row(key: const Key('home_head'), crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
              width: 42, height: 42,
              child: Stack(alignment: Alignment.center, children: [
                Container(decoration: BoxDecoration(color: Colors.black38, shape: BoxShape.circle, border: Border.all(color: col.withValues(alpha: 0.7)))),
                if (on) SizedBox(width: 42, height: 42, child: CircularProgressIndicator(key: const Key('shift_progress'), value: frac, strokeWidth: 2.5, color: fg, backgroundColor: Colors.transparent)),
                Icon(ns.t.crosses ? Icons.nights_stay : Icons.wb_sunny, color: fg, size: 22),
              ])),
          const SizedBox(width: Space.m),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (on) Container(width: 7, height: 7, margin: const EdgeInsets.only(right: 5), decoration: const BoxDecoration(color: Colors.greenAccent, shape: BoxShape.circle)),
              Expanded(child: Text('${on ? 'ON NOW' : 'NEXT SHIFT'} · ${hm(ns.start)}–${hm(ns.end)}${ns.t.crosses ? ' (+1)' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg.withValues(alpha: 0.75), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.0))),
            ]),
            Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Expanded(child: Text('${ns.t.name} · $dayLbl', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: fg, fontSize: 20, fontWeight: FontWeight.w900, height: 1.15, letterSpacing: -0.3))),
              // v2.31.3: a long countdown at 2x text scales down instead of overflowing
              Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Text(cd, key: const Key('countdown'), style: const TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w900, fontFeatures: AppText.tabular)),
                Text(on ? ' left' : ' to go', style: TextStyle(color: fg.withValues(alpha: .7), fontSize: 11)),
              ]))),
            ]),
            const SizedBox(height: 4),
            Row(key: const Key('next14'), crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var i = 0; i < 14; i++)
                Builder(builder: (_) {
                  final day = today.add(Duration(days: i));
                  final ty = s.effective(day)!;
                  final abs = s.absent(day);
                  if (i == 0) {
                    // Today: amber block, a clearly bigger dot that fills like a clock. If last night's shift is still
                    // running (early hours), the dot shows that shift.
                    final prev = today.subtract(const Duration(days: 1));
                    final pt = s.effective(prev);
                    final ps = pt == null || pt.off || s.absent(prev) ? null : pt.span(prev);
                    final carry = ps != null && ps.$2.isAfter(now) && !ps.$1.isAfter(now);
                    final span = carry ? ps : (ty.off || abs ? null : ty.span(today));
                    final dc = carry ? pt!.c : ty.c;
                    return Expanded(
                        flex: 2,
                        child: Container(
                            key: const Key('today_block'),
                            margin: const EdgeInsets.only(right: 2),
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            decoration: BoxDecoration(color: AppColors.accent.withValues(alpha: .24), borderRadius: BorderRadius.circular(6), border: Border.all(color: AppColors.accent.withValues(alpha: .75))),
                            child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Text(_wdS[day.weekday - 1].substring(0, 2), style: const TextStyle(fontSize: 9.5, height: 1, color: fg, fontWeight: FontWeight.w900)),
                              const SizedBox(width: 3),
                              ClockDot.forDay(now: now, span: span, color: span == null ? AppColors.accent : dc, size: 16),
                            ]))));
                  }
                  return Expanded(
                      child: Column(children: [
                    Text(_wdS[day.weekday - 1].substring(0, 1), style: TextStyle(fontSize: 8.5, height: 1, color: fg.withValues(alpha: 0.6), fontWeight: FontWeight.w500)),
                    const SizedBox(height: 2),
                    Container(
                        width: 9, height: 9,
                        decoration: BoxDecoration(
                            color: ty.off || abs ? Colors.transparent : ty.c,
                            shape: BoxShape.circle,
                            border: Border.all(color: ty.off || abs ? fg.withValues(alpha: 0.45) : Colors.white70, width: 1))),
                  ]));
                }),
            ]),
          ])),
        ]),
        bottom: widget.search,
        quick: [
          HeroQuick('Shift calendar', Icons.calendar_month, widget.onTap, key: const Key('hq_shift')),
          HeroQuick('Leave register', Icons.account_balance_wallet, widget.onLeave ?? widget.onTap, key: const Key('hq_leave')),
        ]);
  }
}

