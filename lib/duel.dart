// v2.25 Head-to-head games over Crew Link (no emulator). Both phones play the same seeded challenge at the same time
// and swap only their final score (artillery swaps each shot's angle and power). The host decides the winner and logs
// it to the crew leaderboard (kind 'duel'). Nothing from the vault, assets or jobs is ever sent.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'crewlink/link.dart';
import 'reference.dart' show RefTable;
import 'team.dart';

enum DuelGame { reaction, quiz, make24, wire, torque, artillery }

class DuelInfo {
  final DuelGame game;
  final String title, sub;
  final bool lowerBetter; // score is a time / error: smaller wins
  final String unit;
  const DuelInfo(this.game, this.title, this.sub, this.lowerBetter, this.unit);
}

const kDuels = [
  DuelInfo(DuelGame.reaction, 'Reaction duel', 'Same green light on both phones. Best of five', true, 'ms'),
  DuelInfo(DuelGame.quiz, 'Quickfire quiz', 'Ten questions from the Reference tables', false, 'pts'),
  DuelInfo(DuelGame.make24, 'Make 24', 'Same four numbers. First to make 24 wins', true, 's'),
  DuelInfo(DuelGame.wire, 'Steady hand', 'Drag through the wire loop without touching', true, 's'),
  DuelInfo(DuelGame.torque, 'Torque to spec', 'Stop the wrench on the spec torque. Five bolts', true, '% off'),
  DuelInfo(DuelGame.artillery, 'Artillery duel', 'Take turns: angle, power, mind the wind', false, 'hits'),
];
DuelInfo duelInfo(DuelGame g) => kDuels.firstWhere((d) => d.game == g);

const kDuel = kDuelWins;

/// 1 = I won, -1 = they won, 0 = draw.
int duelOutcome(DuelGame g, num mine, num theirs) {
  if (mine == theirs) return 0;
  final low = duelInfo(g).lowerBetter;
  return (low ? mine < theirs : mine > theirs) ? 1 : -1;
}

// ─────────────── seeded content (identical on both phones) ───────────────

/// Delays before each green light, ms.
List<int> reactionDelays(int seed, [int n = 5]) { final r = math.Random(seed); return [for (var i = 0; i < n; i++) 1200 + r.nextInt(2600)]; }

/// Reaction duel score: average of valid taps, a false start counts 1000 ms.
int reactionScore(List<int> taps) => taps.isEmpty ? 1000 : (taps.map((t) => t < 0 ? 1000 : t).reduce((a, b) => a + b) / taps.length).round();

class QuizQ {
  final String q, table;
  final List<String> options;
  final int answer;
  const QuizQ(this.q, this.table, this.options, this.answer);
}

/// Multiple choice from the Reference tables: "In table T, column C for row R?" with three wrong answers from the same column.
List<QuizQ> quizQuestions(List<RefTable> tables, int seed, [int n = 10]) {
  final r = math.Random(seed);
  final ok = [for (final t in tables) if (t.rows.length >= 4 && t.columns.length >= 2) t];
  final out = <QuizQ>[];
  var guard = 0;
  while (out.length < n && ok.isNotEmpty && guard++ < 500) {
    final t = ok[r.nextInt(ok.length)];
    final c = 1 + r.nextInt(t.columns.length - 1);
    final row = t.rows[r.nextInt(t.rows.length)];
    if (c >= row.length || row[c].trim().isEmpty || row[0].trim().isEmpty) continue;
    final right = row[c].trim();
    // like-for-like answers: a number column gives number options, a text column gives text (short) options
    bool isNum(String v) => RegExp(r'^[~≈<>]?-?\d+([.,]\d+)?').hasMatch(v);
    if (right.length > 24) continue;
    final pool = {for (final x in t.rows) if (c < x.length && x[c].trim().isNotEmpty && x[c].trim() != right && isNum(x[c].trim()) == isNum(right) && x[c].trim().length <= 24) x[c].trim()}.toList();
    if (pool.length < 3) continue;
    pool.shuffle(r);
    final opts = [right, ...pool.take(3)]..shuffle(r);
    final q = '${t.title}: ${t.columns[c]} for ${row[0].trim()}?';
    if (out.any((e) => e.q == q)) continue;
    out.add(QuizQ(q, t.title, opts, opts.indexOf(right)));
  }
  return out;
}

/// Quiz score: 100 per right answer plus up to 50 for speed (answered in under 10 s).
int quizPoints(bool right, int ms) => right ? 100 + (50 * (1 - (ms / 10000).clamp(0, 1))).round() : 0;

/// Four numbers 1–13 that can make 24.
List<int> make24Numbers(int seed) {
  final r = math.Random(seed);
  while (true) {
    final n = [for (var i = 0; i < 4; i++) 1 + r.nextInt(13)];
    if (can24(n)) return n;
  }
}

bool can24(List<int> nums) {
  bool go(List<double> v) {
    if (v.length == 1) return (v[0] - 24).abs() < 1e-6;
    for (var i = 0; i < v.length; i++) {
      for (var j = 0; j < v.length; j++) {
        if (i == j) continue;
        final rest = [for (var k = 0; k < v.length; k++) if (k != i && k != j) v[k]];
        final a = v[i], b = v[j];
        for (final x in [a + b, a - b, a * b, if (b.abs() > 1e-9) a / b]) {
          if (go([...rest, x])) return true;
        }
      }
    }
    return false;
  }
  return go([for (final n in nums) n.toDouble()]);
}

/// Evaluates + - × ÷ and brackets. Returns null for a bad expression.
double? evalExpr(String s) {
  final t = s.replaceAll('×', '*').replaceAll('÷', '/').replaceAll(' ', '');
  var i = 0;
  double? expr() {
    double? term() {
      double? factor() {
        if (i < t.length && t[i] == '(') { i++; final v = expr(); if (v == null || i >= t.length || t[i] != ')') return null; i++; return v; }
        final st = i;
        while (i < t.length && '0123456789'.contains(t[i])) { i++; }
        return st == i ? null : double.parse(t.substring(st, i));
      }
      var v = factor();
      while (v != null && i < t.length && (t[i] == '*' || t[i] == '/')) {
        final op = t[i++]; final w = factor(); if (w == null) return null;
        if (op == '/' && w == 0) return null;
        v = op == '*' ? v * w : v / w;
      }
      return v;
    }
    var v = term();
    while (v != null && i < t.length && (t[i] == '+' || t[i] == '-')) {
      final op = t[i++]; final w = term(); if (w == null) return null;
      v = op == '+' ? v + w : v - w;
    }
    return v;
  }
  final v = expr();
  return i == t.length ? v : null;
}

/// True when the expression uses exactly these four numbers once each and makes 24.
bool check24(String e, List<int> nums) {
  final used = RegExp(r'\d+').allMatches(e).map((m) => int.parse(m[0]!)).toList()..sort();
  final want = [...nums]..sort();
  if (!listEquals(used, want)) return false;
  final v = evalExpr(e);
  return v != null && (v - 24).abs() < 1e-6;
}

/// Wire loop path: y (0..1) at 24 even steps across the screen.
List<double> wirePath(int seed) {
  final r = math.Random(seed);
  var y = .5;
  return [for (var i = 0; i < 14; i++) y = (y + (r.nextDouble() - .5) * .16).clamp(.25, .75)];
}

/// y of the wire centre at x (0..1).
double wireAt(List<double> p, double x) {
  final f = x.clamp(0, 1) * (p.length - 1); final i = f.floor().clamp(0, p.length - 2);
  return p[i] + (p[i + 1] - p[i]) * (f - i);
}

/// Torque targets: (label, Nm) from the bolt torque table, or a built-in fallback.
List<(String, double)> torqueTargets(int seed, RefTable? t, [int n = 5]) {
  final r = math.Random(seed);
  final all = <(String, double)>[];
  if (t != null) {
    for (final row in t.rows) {
      for (var c = 1; c < row.length && c < t.columns.length; c++) {
        final v = double.tryParse(row[c].trim());
        if (v != null && v >= 5 && v <= 400) all.add(('${row[0]} ${t.columns[c].replaceAll(' (Nm)', '')}', v));
      }
    }
  }
  if (all.isEmpty) all.addAll([('M6 8.8', 10), ('M8 8.8', 25), ('M10 8.8', 49), ('M12 8.8', 85), ('M16 8.8', 210)]);
  return [for (var i = 0; i < n; i++) all[r.nextInt(all.length)]];
}

/// Torque wrench needle: Nm at time ms after pressing, rising to 120% of the target in 2.5 s (faster near the end).
double torqueAt(double target, int ms) { final f = (ms / 2500).clamp(0, 1.0); return target * 1.2 * f * f; }
double torqueError(double target, double got) => ((got - target).abs() / target * 100);

// ─────────────── artillery (turn based, simulated the same on both phones) ───────────────

class Artillery {
  final int seed;
  late final List<double> ground; // 64 heights 0..1 across the field
  final hp = [3, 3];
  int turn = 0; // player index to fire next (host = 0)
  static const width = 1.0, g = 9.81;
  Artillery(this.seed) {
    final r = math.Random(seed);
    final a = r.nextDouble() * 6, b = r.nextDouble() * 6, h = .15 + r.nextDouble() * .2;
    ground = [for (var i = 0; i < 64; i++) (.25 + math.sin(i / 64 * math.pi) * h + math.sin(i / 7 + a) * .04 + math.sin(i / 3 + b) * .015).clamp(.05, .7)];
  }
  double heightAt(double x) { final f = (x.clamp(0, 1) * 63); final i = f.floor().clamp(0, 62); return ground[i] + (ground[i + 1] - ground[i]) * (f - i); }
  double tankX(int p) => p == 0 ? .08 : .92;
  /// Wind for shot n: -1..1 (to the right is positive).
  double wind(int n) => math.Random(seed * 31 + n).nextDouble() * 2 - 1;
  int shots = 0;
  bool get over => hp[0] <= 0 || hp[1] <= 0;
  int? get winner => hp[0] <= 0 ? 1 : hp[1] <= 0 ? 0 : null;

  /// Flight path for player p: angle in degrees (0..90, measured from the ground towards the other tank), power 0..100.
  /// Returns the points and the landing x.
  (List<(double, double)>, double) fly(int p, double angle, double power) {
    final dir = p == 0 ? 1.0 : -1.0;
    final a = angle.clamp(5, 85) * math.pi / 180, v = 1.1 * power.clamp(5, 100) / 100 * 1.6;
    var x = tankX(p), y = heightAt(x) + .02, vx = dir * v * math.cos(a), vy = v * math.sin(a);
    final w = wind(shots) * .35;
    final pts = <(double, double)>[(x, y)];
    const dt = 1 / 120;
    for (var i = 0; i < 2000; i++) {
      vx += w * dt; vy -= 1.4 * dt; x += vx * dt; y += vy * dt;
      pts.add((x, y));
      if (x < -.05 || x > 1.05 || y <= heightAt(x)) break;
    }
    return (pts, x);
  }

  /// Fire: applies damage, advances the turn. Returns true when it hit the other tank.
  bool fire(double angle, double power) {
    final p = turn;
    final (_, x) = fly(p, angle, power);
    final hit = (x - tankX(1 - p)).abs() < .045;
    if (hit) hp[1 - p]--;
    final self = (x - tankX(p)).abs() < .045;
    if (self) hp[p]--;
    shots++;
    turn = 1 - turn;
    return hit;
  }
}

// ─────────────── link ───────────────

enum DuelState { idle, inviting, invited, playing, done }

class DuelInvite {
  final LinkSession from;
  final DuelGame game;
  final int seed;
  const DuelInvite(this.from, this.game, this.seed);
}

/// One duel at a time over Crew Link. Messages: invite {g, seed}, accept, decline, score {v}, shot {a, p}, bye.
class DuelLink extends ChangeNotifier implements LinkChannel {
  @override
  Future<void> onBulk(LinkSession s, Uint8List data) async {}
  static DuelLink? _i;
  static DuelLink get i => _i ??= DuelLink();
  static set i(DuelLink v) => _i = v;

  @override
  String get name => 'duel';
  CrewLink? hub;
  LinkSession? session;
  DuelState state = DuelState.idle;
  DuelInvite? invite;
  DuelGame game = DuelGame.reaction;
  int seed = 0, role = 0;
  num? myScore, theirScore;
  String status = '';
  final shots = StreamController<(double, double)>.broadcast();
  String lastPeerId = '';
  String get peerName => session?.peerName ?? 'team mate';

  void useHub(CrewLink h) { hub = h; h.register(this); }
  void _set(DuelState s, [String? m]) { state = s; if (m != null) status = m; notifyListeners(); }

  Future<void> host(LinkSession s, DuelGame g, {int? seedFor}) async {
    session = s; game = g; role = 0; myScore = theirScore = null;
    seed = seedFor ?? math.Random().nextInt(1 << 30);
    lastPeerId = s.peerId;
    _set(DuelState.inviting, 'Waiting for ${s.peerName}…');
    await s.send(name, 'invite', {'v': 1, 'g': g.name, 'seed': seed});
  }

  Future<void> accept() async {
    final inv = invite; if (inv == null) return;
    session = inv.from; game = inv.game; seed = inv.seed; role = 1; invite = null; myScore = theirScore = null;
    _set(DuelState.playing, 'Go!');
    await inv.from.send(name, 'accept', {});
  }

  Future<void> decline() async { final inv = invite; invite = null; _set(DuelState.idle, ''); await inv?.from.send(name, 'decline', {}); }

  /// My final score; the host logs the result once both are in.
  Future<void> finish(num v) async {
    myScore = v;
    await session?.send(name, 'score', {'v': v});
    _maybeDone();
  }

  Future<void> sendShot(double a, double p) async => session?.send(name, 'shot', {'a': a, 'p': p});

  /// 1 I won, -1 lost, 0 draw, null not finished.
  int? get outcome => myScore == null || theirScore == null ? null : duelOutcome(game, myScore!, theirScore!);

  /// The host credits the winner on the crew leaderboard (one point per win), so a result is logged once.
  TeamStore? store;
  void _maybeDone() {
    final o = outcome;
    if (o == null) return;
    final st = store ?? TeamStore.i;
    if (role == 0 && o != 0 && st.selfId.isNotEmpty) {
      final w = o > 0 ? st.selfId : lastPeerId;
      if (w.isNotEmpty) st.addScore(w, 'duel', 1, note: duelInfo(game).title, vs: o > 0 ? lastPeerId : st.selfId);
    }
    _set(DuelState.done, o > 0 ? 'You won' : o < 0 ? '$peerName won' : 'Draw');
  }

  Future<void> leave() async {
    final s = session;
    if (s != null && s.state == SessionState.open && state != DuelState.idle) { try { await s.send(name, 'bye', {}); } catch (_) {} }
    session = null; _set(DuelState.idle, '');
  }

  @override
  Future<void> onOpen(LinkSession s) async {}

  @override
  Future<void> onMessage(LinkSession s, LinkMessage m) async {
    switch (m.type) {
      case 'invite':
        if (state == DuelState.inviting || state == DuelState.playing) { await s.send(name, 'decline', {'busy': true}); return; }
        final g = DuelGame.values.where((x) => x.name == '${m.body['g']}').firstOrNull;
        if (g == null) { await s.send(name, 'decline', {}); return; }
        invite = DuelInvite(s, g, (m.body['seed'] as num?)?.toInt() ?? 0);
        lastPeerId = s.peerId;
        _set(DuelState.invited, '${s.peerName} challenges you: ${duelInfo(g).title}');
      case 'accept':
        if (s != session) return;
        _set(DuelState.playing, 'Go!');
      case 'decline':
        if (s != session) return;
        session = null;
        _set(DuelState.idle, m.body['busy'] == true ? '${s.peerName} is busy' : '${s.peerName} said no thanks');
      case 'score':
        if (s != session) return;
        theirScore = m.body['v'] as num?;
        notifyListeners();
        _maybeDone();
      case 'shot':
        if (s != session) return;
        shots.add(((m.body['a'] as num).toDouble(), (m.body['p'] as num).toDouble()));
      case 'bye':
        if (s != session) return;
        if (state != DuelState.done) _set(DuelState.idle, '${s.peerName} left');
        session = null;
    }
  }
}
