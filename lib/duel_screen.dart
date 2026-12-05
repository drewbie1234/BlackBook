// v2.25 Head-to-head lobby and the six built-in duel games (see duel.dart for the rules and the link).
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'crew_link_switch.dart' show needCrewLink;
import 'package:flutter/services.dart';
import 'crewlink/link.dart';
import 'ds.dart';
import 'duel.dart';
import 'emu_link.dart';
import 'emu_screen.dart' show arcadeColor;
import 'main.dart';
import 'reference.dart';
import 'team.dart';
import 'team_link.dart' show ensureTeamLink;

const duelNote = 'Both phones play the same challenge. Only the final score (and in Artillery each shot\'s angle and power) '
    'goes between the phones, encrypted with your team key. The winner goes on the team leaderboard.';

IconData duelIcon(DuelGame g) => switch (g) {
      DuelGame.reaction => Icons.flash_on,
      DuelGame.quiz => Icons.quiz,
      DuelGame.make24 => Icons.calculate,
      DuelGame.wire => Icons.gesture,
      DuelGame.torque => Icons.build,
      DuelGame.artillery => Icons.rocket_launch,
    };

/// v2.37: Team Link has one owner (team_link.dart); kept for older call sites.
Future<CrewLink?> ensureCrewHub(BuildContext context) => ensureTeamLink(context);

class DuelLobby extends StatefulWidget {
  final String? demo; // 'lobby' | 'invite'
  const DuelLobby({super.key, this.demo});
  @override
  State<DuelLobby> createState() => _LobbyState();
}

class _LobbyState extends State<DuelLobby> {
  DuelLink get d => DuelLink.i;
  String status = '';
  bool searching = false;
  @override
  void initState() { super.initState(); d.addListener(_ch); CableLink.i.hub?.addListener(_ch); }
  void _ch() {
    if (!mounted) return;
    setState(() {});
    if (d.state == DuelState.playing && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => DuelPlay(game: d.game, seed: d.seed, duel: true)));
    }
  }
  @override
  void dispose() { d.removeListener(_ch); CableLink.i.hub?.removeListener(_ch); super.dispose(); }

  LinkSession? get _open => CableLink.i.hub?.sessions.where((s) => s.state == SessionState.open).firstOrNull;

  Future<void> _search() async {
    if (!await needCrewLink(context, 'Duels')) return;
    final h = CableLink.i.hub;
    if (h == null) { setState(() => status = 'Head to head works on the phone.'); return; }
    h.addListener(_ch);
    setState(() { searching = true; status = 'Looking for your team…'; });
  }

  Future<void> _connect(PeerInfo p) async {
    setState(() => status = 'Connecting to ${p.name}…');
    try { final s = await CableLink.i.hub!.connect(p); await s.opened; if (mounted) setState(() => status = 'Connected to ${p.name}'); }
    catch (e) { if (mounted) setState(() => status = '$e'); }
  }

  @override
  Widget build(BuildContext c) {
    final demo = widget.demo;
    final s = demo != null ? null : _open;
    final peer = demo != null ? 'Alex Reed' : s?.peerName;
    final inv = demo == 'invite' ? const DuelInvite(_DemoSession(), DuelGame.make24, 7) : d.invite;
    final peers = demo != null ? const [PeerInfo('d1', 'Alex Reed', 'nearby')] : (CableLink.i.hub?.peers.values.toList() ?? const <PeerInfo>[]);
    final wins = TeamStore.i.scores.values.where((e) => e.kind == 'duel' && e.member == TeamStore.i.selfId).length;
    return Scaffold(
        appBar: bar('Head to head'),
        body: ListView(key: const Key('duel_list'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
          HeroHeader(section: true, heroKey: const Key('duel_hero'), eyebrow: 'Arcade · Team Link', title: peer != null ? 'Connected to $peer' : 'Head to head',
              subtitle: inv != null ? '${demo != null ? 'Alex Reed' : inv.from.peerName} challenges you: ${duelInfo(inv.game).title}' : (d.status.isNotEmpty ? d.status : status.isNotEmpty ? status : 'Six quick games against a team mate. Practise on your own any time.'),
              icon: Icons.sports_kabaddi, color: arcadeColor,
              stats: [HeroStat('team mate', text: peer ?? '—'), HeroStat('games', value: kDuels.length), HeroStat('your wins', value: demo != null ? 4 : wins)],
              quick: [if (peer == null) HeroQuick(searching ? 'Searching…' : 'Find team mate', Icons.radar, searching ? () {} : _search, key: const Key('duel_search'))]),
          if (inv != null)
            Padding(padding: const EdgeInsets.all(Space.l), child: Card(key: const Key('duel_invite'), child: ListTile(
                leading: Icon(duelIcon(inv.game), color: arcadeColor), title: Text(duelInfo(inv.game).title), subtitle: Text('from ${demo != null ? 'Alex Reed' : inv.from.peerName}'),
                trailing: Wrap(spacing: 4, children: [
                  TextButton(onPressed: demo != null ? () {} : () => d.decline(), child: const Text('No thanks')),
                  FilledButton.tonal(key: const Key('duel_accept'), onPressed: demo != null ? () {} : () => d.accept(), child: const Text('Play')),
                ])))),
          const Padding(padding: EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.xs), child: Text('GAMES', style: AppText.section)),
          for (final g in kDuels)
            ListTile(
                key: Key('duel_${g.game.name}'),
                leading: CircleAvatar(backgroundColor: arcadeColor.withValues(alpha: .18), child: Icon(duelIcon(g.game), color: arcadeColor, size: 20)),
                title: Text(g.title), subtitle: Text(g.sub),
                trailing: Wrap(spacing: 4, children: [
                  TextButton(key: Key('practice_${g.game.name}'), onPressed: () => go(c, DuelPlay(game: g.game, seed: math.Random().nextInt(1 << 30))), child: const Text('Practise')),
                  if (peer != null) FilledButton.tonal(key: Key('challenge_${g.game.name}'), onPressed: demo != null ? () {} : () => d.host(s!, g.game), child: const Text('Challenge')),
                ])),
          if (peer == null) ...[
            Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.xs), child: Text('TEAM PHONES NEARBY  ${peers.length}', style: AppText.section)),
            for (final p in peers) ListTile(leading: Icon(p.transport == 'wifi' ? Icons.wifi : Icons.bluetooth), title: Text(p.name), trailing: const Icon(Icons.link), onTap: () => _connect(p)),
            if (peers.isEmpty) const Padding(padding: EdgeInsets.symmetric(horizontal: Space.l), child: Text('Tap Find team mate on both phones. You must be in the same team.')),
          ],
          Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, 0), child: Row(key: const Key('duel_note'), crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.lock_outline, size: 16, color: Theme.of(c).colorScheme.onSurfaceVariant), const SizedBox(width: Space.s),
            Expanded(child: Text(duelNote, style: Theme.of(c).textTheme.bodySmall)),
          ])),
        ]));
  }
}

class _DemoSession implements LinkSession {
  const _DemoSession();
  @override
  dynamic noSuchMethod(Invocation i) => i.memberName == #peerName ? 'Alex Reed' : null;
}

/// Runs one game. In a duel the score goes to the other phone and the result panel waits for theirs.
class DuelPlay extends StatefulWidget {
  final DuelGame game;
  final int seed;
  final bool duel;
  const DuelPlay({super.key, required this.game, required this.seed, this.duel = false});
  @override
  State<DuelPlay> createState() => _PlayState();
}

class _PlayState extends State<DuelPlay> {
  num? score;
  DuelLink get d => DuelLink.i;
  @override
  void initState() { super.initState(); if (widget.duel) d.addListener(_ch); }
  void _ch() { if (mounted) setState(() {}); }
  @override
  void dispose() { if (widget.duel) { d.removeListener(_ch); if (d.state == DuelState.done || d.state == DuelState.playing) d.leave(); } super.dispose(); }

  void _done(num v) {
    setState(() => score = v);
    if (widget.duel) d.finish(v);
  }

  @override
  Widget build(BuildContext c) {
    final info = duelInfo(widget.game);
    final g = switch (widget.game) {
      DuelGame.reaction => ReactionDuel(seed: widget.seed, onDone: _done),
      DuelGame.quiz => QuizDuel(seed: widget.seed, onDone: _done),
      DuelGame.make24 => Make24Duel(seed: widget.seed, onDone: _done),
      DuelGame.wire => WireDuel(seed: widget.seed, onDone: _done),
      DuelGame.torque => TorqueDuel(seed: widget.seed, onDone: _done),
      DuelGame.artillery => ArtilleryDuel(seed: widget.seed, onDone: _done, duel: widget.duel),
    };
    return Scaffold(
        appBar: bar(widget.duel ? '${info.title} v ${d.peerName}' : '${info.title} · practice'),
        body: Stack(children: [
          Positioned.fill(child: g),
          if (score != null) Positioned(left: 0, right: 0, bottom: 0, child: _Result(info: info, mine: score!, duel: widget.duel)),
        ]));
  }
}

String fmtScore(DuelInfo i, num v) => i.unit == 's' ? '${v.toStringAsFixed(1)} s' : i.unit == '% off' ? '${v.toStringAsFixed(1)}% off' : '${v.round()} ${i.unit}';

class _Result extends StatelessWidget {
  final DuelInfo info;
  final num mine;
  final bool duel;
  const _Result({required this.info, required this.mine, required this.duel});
  @override
  Widget build(BuildContext c) {
    final d = DuelLink.i;
    final o = duel ? d.outcome : null;
    final title = !duel ? 'You: ${fmtScore(info, mine)}' : o == null ? 'Waiting for ${d.peerName}…' : o > 0 ? 'You won!' : o < 0 ? '${d.peerName} won' : 'Draw';
    return Material(
        key: const Key('duel_result'),
        color: Theme.of(c).colorScheme.surfaceContainerHigh,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: SafeArea(top: false, child: Padding(padding: const EdgeInsets.all(Space.l), child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(title, style: Theme.of(c).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          if (duel) Text('You ${fmtScore(info, mine)} · ${d.peerName} ${d.theirScore == null ? '…' : fmtScore(info, d.theirScore!)}${o != null && o != 0 ? ' · on the crew leaderboard' : ''}'),
          const SizedBox(height: Space.m),
          FilledButton(key: const Key('duel_close'), onPressed: () => Navigator.pop(c), child: const Text('Done')),
        ]))));
  }
}

typedef OnDone = void Function(num score);

// ─────────── 1. Reaction duel ───────────
class ReactionDuel extends StatefulWidget {
  final int seed;
  final OnDone onDone;
  const ReactionDuel({super.key, required this.seed, required this.onDone});
  @override
  State<ReactionDuel> createState() => _ReactionDuelState();
}

class _ReactionDuelState extends State<ReactionDuel> {
  late final delays = reactionDelays(widget.seed);
  final taps = <int>[];
  int phase = 0; // 0 tap to start, 1 waiting, 2 go
  Timer? t;
  final sw = Stopwatch();
  @override
  void dispose() { t?.cancel(); super.dispose(); }
  void _tap() {
    if (taps.length >= delays.length) return;
    switch (phase) {
      case 0:
        setState(() => phase = 1);
        t = Timer(Duration(milliseconds: delays[taps.length]), () { if (!mounted) return; HapticFeedback.heavyImpact(); sw..reset()..start(); setState(() => phase = 2); });
      case 1:
        t?.cancel(); taps.add(-1); _next();
      case 2:
        sw.stop(); taps.add(sw.elapsedMilliseconds); _next();
    }
  }
  void _next() {
    setState(() => phase = 0);
    if (taps.length == delays.length) widget.onDone(reactionScore(taps));
  }
  @override
  Widget build(BuildContext c) {
    final last = taps.isEmpty ? '' : taps.last < 0 ? 'Too soon: counts 1000 ms' : '${taps.last} ms';
    final (col, big) = switch (phase) { 1 => (const Color(0xFF8E2F2F), 'Wait for green…'), 2 => (const Color(0xFF2E7D32), 'TAP!'), _ => (const Color(0xFF1E3A4A), taps.length == delays.length ? 'Done' : 'Tap to start round ${taps.length + 1} of ${delays.length}') };
    return GestureDetector(key: const Key('duel_reaction_pad'), behavior: HitTestBehavior.opaque, onTapDown: (_) => _tap(),
        child: Container(color: col, alignment: Alignment.center, child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(big, textAlign: TextAlign.center, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: Colors.white)),
          const SizedBox(height: Space.s),
          Text(last, style: const TextStyle(color: Colors.white70)),
        ])));
  }
}

// ─────────── 2. Quickfire quiz ───────────
class QuizDuel extends StatefulWidget {
  final int seed;
  final OnDone onDone;
  final List<RefTable>? tables;
  const QuizDuel({super.key, required this.seed, required this.onDone, this.tables});
  @override
  State<QuizDuel> createState() => _QuizState();
}

class _QuizState extends State<QuizDuel> {
  List<QuizQ> qs = [];
  int i = 0, pts = 0, picked = -1;
  final sw = Stopwatch();
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    if (widget.tables == null) await RefLib.load();
    if (!mounted) return;
    setState(() => qs = quizQuestions(widget.tables ?? RefLib.tables, widget.seed));
    sw.start();
  }
  void _pick(int k) {
    if (picked >= 0) return;
    final q = qs[i];
    pts += quizPoints(k == q.answer, sw.elapsedMilliseconds);
    setState(() => picked = k);
    Timer(const Duration(milliseconds: 700), () {
      if (!mounted) return;
      if (i + 1 >= qs.length) { widget.onDone(pts); setState(() => i = qs.length); return; }
      setState(() { i++; picked = -1; }); sw..reset()..start();
    });
  }
  @override
  Widget build(BuildContext c) {
    if (qs.isEmpty) return const Center(child: CircularProgressIndicator());
    if (i >= qs.length) return Center(child: Text('$pts points', style: Theme.of(c).textTheme.headlineMedium));
    final q = qs[i];
    return ListView(padding: const EdgeInsets.all(Space.l), children: [
      Text('Question ${i + 1} of ${qs.length} · $pts pts', style: Theme.of(c).textTheme.bodySmall),
      const SizedBox(height: Space.s),
      Text(q.q, key: const Key('quiz_q'), style: Theme.of(c).textTheme.titleLarge),
      const SizedBox(height: Space.l),
      for (var k = 0; k < q.options.length; k++)
        Padding(padding: const EdgeInsets.only(bottom: Space.s), child: FilledButton.tonal(
            key: Key('quiz_opt_$k'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: picked < 0 ? null : k == q.answer ? const Color(0xFF2E7D32) : k == picked ? const Color(0xFF8E2F2F) : null),
            onPressed: () => _pick(k), child: Text(q.options[k]))),
    ]);
  }
}

// ─────────── 3. Make 24 race ───────────
class Make24Duel extends StatefulWidget {
  final int seed;
  final OnDone onDone;
  const Make24Duel({super.key, required this.seed, required this.onDone});
  @override
  State<Make24Duel> createState() => _Make24State();
}

class _Make24State extends State<Make24Duel> {
  late final nums = make24Numbers(widget.seed);
  final used = <int>{};
  String e = '', msg = 'Use all four numbers once with + − × ÷ and brackets';
  final sw = Stopwatch()..start();
  bool done = false;
  void _add(String s, [int? idx]) { if (done) return; setState(() { e += s; if (idx != null) used.add(idx); }); }
  void _clear() => setState(() { e = ''; used.clear(); });
  void _check() {
    if (check24(e.replaceAll('−', '-'), nums)) { sw.stop(); done = true; setState(() => msg = 'Made 24 in ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s'); widget.onDone(sw.elapsedMilliseconds / 1000); }
    else { HapticFeedback.mediumImpact(); setState(() => msg = 'That isn\'t 24 with all four numbers'); }
  }
  @override
  Widget build(BuildContext c) {
    Widget key(String l, VoidCallback? f, {Key? k}) => Padding(padding: const EdgeInsets.all(4), child: FilledButton.tonal(key: k, style: FilledButton.styleFrom(minimumSize: const Size(64, 56)), onPressed: f, child: Text(l, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))));
    return ListView(padding: const EdgeInsets.all(Space.l), children: [
      Text(msg, textAlign: TextAlign.center),
      const SizedBox(height: Space.m),
      Container(key: const Key('m24_expr'), height: 64, alignment: Alignment.center, decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: Theme.of(c).colorScheme.surfaceContainerHigh),
          child: Text(e.isEmpty ? '= 24' : e, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700))),
      const SizedBox(height: Space.m),
      Wrap(alignment: WrapAlignment.center, children: [for (var k = 0; k < 4; k++) key('${nums[k]}', used.contains(k) ? null : () => _add('${nums[k]}', k), k: Key('m24_n$k'))]),
      Wrap(alignment: WrapAlignment.center, children: [for (final o in ['+', '−', '×', '÷', '(', ')']) key(o, () => _add(o))]),
      const SizedBox(height: Space.m),
      Row(children: [
        Expanded(child: OutlinedButton(onPressed: _clear, child: const Text('Clear'))),
        const SizedBox(width: Space.s),
        Expanded(child: OutlinedButton(key: const Key('m24_giveup'), onPressed: done ? null : () { done = true; widget.onDone(999); }, child: const Text('Give up'))),
        const SizedBox(width: Space.s),
        Expanded(child: FilledButton(key: const Key('m24_check'), onPressed: done ? null : _check, child: const Text('= 24?'))),
      ]),
    ]);
  }
}

// ─────────── 4. Steady-hand wire loop ───────────
class WireDuel extends StatefulWidget {
  final int seed;
  final OnDone onDone;
  const WireDuel({super.key, required this.seed, required this.onDone});
  @override
  State<WireDuel> createState() => _WireState();
}

class _WireState extends State<WireDuel> {
  late final path = wirePath(widget.seed);
  Offset? ring;
  double best = 0;
  int touches = 0;
  bool touching = false, done = false;
  final sw = Stopwatch();
  static const tol = .06;
  void _move(Offset p, Size s) {
    if (done) return;
    final x = p.dx / s.width, y = p.dy / s.height;
    if (!sw.isRunning) { if (x > .06) return; sw.start(); }
    final off = (y - wireAt(path, x)).abs() > tol;
    if (off && !touching) { touches++; HapticFeedback.heavyImpact(); }
    touching = off;
    if (x > best && !off) best = x;
    setState(() => ring = p);
    if (best >= .98) { sw.stop(); done = true; widget.onDone(sw.elapsedMilliseconds / 1000 + touches * 2); }
  }
  @override
  Widget build(BuildContext c) => Column(children: [
        Padding(padding: const EdgeInsets.all(Space.m), child: Text(done ? 'Done: ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s + $touches touches × 2 s'
            : sw.isRunning ? '${(best * 100).round()}% · touches $touches (2 s each)' : 'Put your finger on the green start and drag along the wire to the right', textAlign: TextAlign.center)),
        Expanded(child: LayoutBuilder(builder: (c, box) {
          final s = Size(box.maxWidth, box.maxHeight);
          return Listener(key: const Key('wire_pad'), onPointerDown: (e) => _move(e.localPosition, s), onPointerMove: (e) => _move(e.localPosition, s),
              child: CustomPaint(size: s, painter: _WirePainter(path, ring, touching, tol, best)));
        })),
      ]);
}

class _WirePainter extends CustomPainter {
  final List<double> p;
  final Offset? ring;
  final bool hot;
  final double tol, best;
  _WirePainter(this.p, this.ring, this.hot, this.tol, this.best);
  @override
  void paint(Canvas c, Size s) {
    final path = Path();
    for (var i = 0; i <= 100; i++) { final x = i / 100; final pt = Offset(x * s.width, wireAt(p, x) * s.height); i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy); }
    c.drawPath(path, Paint()..style = PaintingStyle.stroke..strokeWidth = tol * 2 * s.height..color = const Color(0x2290A4AE)..strokeCap = StrokeCap.round);
    c.drawPath(path, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = const Color(0xFFFFB300));
    c.drawCircle(Offset(.03 * s.width, wireAt(p, .03) * s.height), 14, Paint()..color = const Color(0xFF2E7D32));
    c.drawRect(Rect.fromLTWH(s.width - 8, 0, 8, s.height), Paint()..color = const Color(0x552E7D32));
    if (ring != null) c.drawCircle(ring!, tol * s.height, Paint()..style = PaintingStyle.stroke..strokeWidth = 4..color = hot ? const Color(0xFFE53935) : Colors.white);
  }
  @override
  bool shouldRepaint(_WirePainter o) => true;
}

// ─────────── 5. Torque to spec ───────────
class TorqueDuel extends StatefulWidget {
  final int seed;
  final OnDone onDone;
  final RefTable? table;
  const TorqueDuel({super.key, required this.seed, required this.onDone, this.table});
  @override
  State<TorqueDuel> createState() => _TorqueState();
}

class _TorqueState extends State<TorqueDuel> {
  List<(String, double)> bolts = [];
  final errs = <double>[];
  final sw = Stopwatch();
  Timer? tick;
  double now = 0;
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    RefTable? t = widget.table;
    if (t == null) { await RefLib.load(); t = RefLib.tables.where((x) => x.id == 'bolt_torque').firstOrNull; }
    if (mounted) setState(() => bolts = torqueTargets(widget.seed, t));
  }
  @override
  void dispose() { tick?.cancel(); super.dispose(); }
  void _down() {
    if (errs.length >= bolts.length) return;
    sw..reset()..start();
    tick = Timer.periodic(const Duration(milliseconds: 16), (_) { if (mounted) setState(() => now = torqueAt(bolts[errs.length].$2, sw.elapsedMilliseconds)); });
  }
  void _up() {
    if (!sw.isRunning || errs.length >= bolts.length) return;
    sw.stop(); tick?.cancel();
    final got = torqueAt(bolts[errs.length].$2, sw.elapsedMilliseconds);
    setState(() { errs.add(torqueError(bolts[errs.length].$2, got)); now = got; });
    if (errs.length == bolts.length) widget.onDone(errs.reduce((a, b) => a + b) / errs.length);
  }
  @override
  Widget build(BuildContext c) {
    if (bolts.isEmpty) return const Center(child: CircularProgressIndicator());
    final n = errs.length.clamp(0, bolts.length - 1);
    final (label, target) = bolts[n];
    return Padding(padding: const EdgeInsets.all(Space.l), child: Column(children: [
      Text('Bolt ${errs.length >= bolts.length ? bolts.length : errs.length + 1} of ${bolts.length}: $label', style: Theme.of(c).textTheme.titleMedium),
      Text('Spec ${target.toStringAsFixed(target < 10 ? 1 : 0)} Nm', key: const Key('torque_spec'), style: Theme.of(c).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: Space.m),
      Expanded(child: CustomPaint(painter: _Gauge(now / (target * 1.2)), child: Center(child: Text('${now.toStringAsFixed(1)} Nm', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800))))),
      if (errs.isNotEmpty) Text('Last bolt ${errs.last.toStringAsFixed(1)}% off'),
      const SizedBox(height: Space.m),
      Listener(key: const Key('torque_pull'), onPointerDown: (_) => _down(), onPointerUp: (_) => _up(),
          child: Container(height: 72, alignment: Alignment.center, decoration: BoxDecoration(color: arcadeColor.withValues(alpha: .25), borderRadius: BorderRadius.circular(16)),
              child: const Text('Hold to tighten, let go on spec', style: TextStyle(fontWeight: FontWeight.w700)))),
    ]));
  }
}

class _Gauge extends CustomPainter {
  final double f; // 0..1 of full scale (120% of spec)
  _Gauge(this.f);
  @override
  void paint(Canvas c, Size s) {
    final r = math.min(s.width, s.height * 2) / 2 - 10, o = Offset(s.width / 2, s.height - 10);
    final rect = Rect.fromCircle(center: o, radius: r);
    c.drawArc(rect, math.pi, math.pi, false, Paint()..style = PaintingStyle.stroke..strokeWidth = 16..color = const Color(0x3390A4AE));
    const spec = 1 / 1.2;
    c.drawArc(rect, math.pi + math.pi * (spec - .02), math.pi * .04, false, Paint()..style = PaintingStyle.stroke..strokeWidth = 16..color = const Color(0xFF2E7D32));
    final a = math.pi + math.pi * f.clamp(0, 1);
    c.drawLine(o, o + Offset(math.cos(a), math.sin(a)) * (r - 6), Paint()..strokeWidth = 4..color = const Color(0xFFFFB300));
  }
  @override
  bool shouldRepaint(_Gauge o) => o.f != f;
}

// ─────────── 6. Artillery duel (Worms-style, turn based) ───────────
class ArtilleryDuel extends StatefulWidget {
  final int seed;
  final OnDone onDone;
  final bool duel;
  const ArtilleryDuel({super.key, required this.seed, required this.onDone, this.duel = false});
  @override
  State<ArtilleryDuel> createState() => _ArtState();
}

class _ArtState extends State<ArtilleryDuel> {
  late final a = Artillery(widget.seed);
  double angle = 45, power = 60;
  List<(double, double)> trail = [];
  StreamSubscription? sub;
  bool finished = false;
  int get me => widget.duel ? DuelLink.i.role : 0;
  @override
  void initState() {
    super.initState();
    if (widget.duel) sub = DuelLink.i.shots.stream.listen((s) => _shot(s.$1, s.$2));
  }
  @override
  void dispose() { sub?.cancel(); super.dispose(); }
  void _shot(double ang, double pow) {
    if (a.over) return;
    final (pts, _) = a.fly(a.turn, ang, pow);
    a.fire(ang, pow);
    setState(() => trail = pts);
    if (a.over && !finished) { finished = true; widget.onDone(3 - a.hp[1 - me]); return; }
    if (!widget.duel && a.turn == 1) {
      // practice: the other tank aims roughly, with a seeded wobble
      final r = math.Random(widget.seed + a.shots);
      Timer(const Duration(milliseconds: 900), () { if (mounted) _shot(40 + r.nextDouble() * 20, 55 + r.nextDouble() * 20); });
    }
  }
  void _fire() {
    if (a.turn != me || a.over) return;
    if (widget.duel) DuelLink.i.sendShot(angle, power);
    _shot(angle, power);
  }
  @override
  Widget build(BuildContext c) {
    final mine = a.turn == me && !a.over;
    final w = a.wind(a.shots);
    return Column(children: [
      Padding(padding: const EdgeInsets.all(Space.s), child: Text(a.over ? (a.winner == me ? 'You win!' : 'You lose') : mine ? 'Your shot · wind ${w >= 0 ? '→' : '←'} ${(w.abs() * 10).toStringAsFixed(0)}' : 'Their shot…',
          key: const Key('art_status'), style: Theme.of(c).textTheme.titleMedium)),
      Expanded(child: CustomPaint(key: const Key('art_field'), size: Size.infinite, painter: _ArtPainter(a, trail))),
      Padding(padding: const EdgeInsets.symmetric(horizontal: Space.l), child: Column(children: [
        Row(children: [const SizedBox(width: 64, child: Text('Angle')), Expanded(child: Slider(value: angle, min: 5, max: 85, onChanged: mine ? (v) => setState(() => angle = v) : null)), SizedBox(width: 44, child: Text('${angle.round()}°'))]),
        Row(children: [const SizedBox(width: 64, child: Text('Power')), Expanded(child: Slider(value: power, min: 5, max: 100, onChanged: mine ? (v) => setState(() => power = v) : null)), SizedBox(width: 44, child: Text('${power.round()}'))]),
        FilledButton.icon(key: const Key('art_fire'), onPressed: mine ? _fire : null, icon: const Icon(Icons.rocket_launch), label: const Text('Fire')),
        const SizedBox(height: Space.m),
      ])),
    ]);
  }
}

class _ArtPainter extends CustomPainter {
  final Artillery a;
  final List<(double, double)> trail;
  _ArtPainter(this.a, this.trail);
  @override
  void paint(Canvas c, Size s) {
    Offset p(double x, double y) => Offset(x * s.width, s.height - y * s.height);
    final g = Path()..moveTo(0, s.height);
    for (var i = 0; i <= 100; i++) { final x = i / 100; g.lineTo(p(x, a.heightAt(x)).dx, p(x, a.heightAt(x)).dy); }
    g..lineTo(s.width, s.height)..close();
    c.drawPath(g, Paint()..color = const Color(0xFF4E5D3A));
    for (var t = 0; t < 2; t++) {
      final x = a.tankX(t);
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: p(x, a.heightAt(x)) + const Offset(0, -6), width: 26, height: 12), const Radius.circular(4)), Paint()..color = t == 0 ? const Color(0xFF42A5F5) : const Color(0xFFEF5350));
      for (var h = 0; h < a.hp[t]; h++) { c.drawCircle(p(x, a.heightAt(x)) + Offset(-8.0 + h * 8, -22), 3, Paint()..color = Colors.white70); }
    }
    if (trail.length > 1) {
      final tp = Path()..moveTo(p(trail.first.$1, trail.first.$2).dx, p(trail.first.$1, trail.first.$2).dy);
      for (final t in trail) { tp.lineTo(p(t.$1, t.$2).dx, p(t.$1, t.$2).dy); }
      c.drawPath(tp, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = const Color(0xFFFFD54F));
    }
  }
  @override
  bool shouldRepaint(_ArtPainter o) => true;
}
