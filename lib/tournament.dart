import 'dart:convert';
// v2.29 Tournaments: single knockout, double knockout, league (play everyone twice) and round robin (once).
// Seeded at random or by this season's standings. Results use a confirmed "Who won?": one player claims, the other
// agrees (on their own phone over Crew Link, or in person on this one). Brackets advance by themselves, and every phone
// that has the same results builds the same next round (match ids are derived), so syncing in any order agrees.
// The winner gets a trophy and bonus season points. Stored with the crew scores; nothing else is shared.
import 'dart:typed_data';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'crewlink/link.dart';
import 'ds.dart';
import 'main.dart';
import 'seasons.dart';
import 'team.dart';

enum TFormat { knockout, double, league, robin }
const tFormatNames = {TFormat.knockout: 'Knockout', TFormat.double: 'Double knockout', TFormat.league: 'League', TFormat.robin: 'Round robin'};
const tFormatHow = {
  TFormat.knockout: 'Lose once and you\'re out',
  TFormat.double: 'Out after two losses',
  TFormat.league: 'Everyone plays everyone twice; most wins takes it',
  TFormat.robin: 'Everyone plays everyone once; most wins takes it',
};
const tGames = {'duel': 'Duels', 'link': 'Team Link game', 'tv': 'TV / console game', 'manual': 'Darts, pool, anything'};
const tBonus = 10;

class Tourney {
  final Map<String, dynamic> j;
  Tourney(this.j);
  String get id => j['id'];
  String get name => j['name'] ?? 'Tournament';
  TFormat get format => TFormat.values.firstWhere((f) => f.name == j['fmt'], orElse: () => TFormat.knockout);
  String get seeding => j['seed'] == 'season' ? 'season' : 'random';
  String get game => tGames.containsKey(j['game']) ? j['game'] : 'manual';
  String get gameName => '${j['gname'] ?? ''}';
  List<String> get players => [for (final p in (j['p'] as List? ?? [])) '$p'];
  String get winner => '${j['win'] ?? ''}';
  bool get done => winner.isNotEmpty;
  bool get deleted => j['del'] == true;
  int get created => (j['at'] as num? ?? 0).toInt();
  bool get knockout => format == TFormat.knockout || format == TFormat.double;
}

class TMatch {
  final Map<String, dynamic> j;
  TMatch(this.j);
  String get id => j['id'];
  String get t => j['t'];
  int get round => (j['r'] as num).toInt();
  int get slot => (j['s'] as num).toInt();
  String get bracket => '${j['k'] ?? 'W'}';
  String get a => '${j['a']}';
  String get b => '${j['b'] ?? ''}';
  String get winner => '${j['w'] ?? ''}';
  String get status => '${j['st'] ?? ''}'; // '' (confirmed when winner set), 'pending', 'disputed'
  String get claimBy => '${j['by'] ?? ''}';
  bool get bye => b.isEmpty;
  bool get played => winner.isNotEmpty && status.isEmpty;
  String? get loser => !played || bye ? null : (winner == a ? b : a);
  bool has(String m) => a == m || b == m;
  /// v2.33 manual score ('3–1', a's first) and optional photo proof (a small JPEG, base64).
  String get score => '${j['sc'] ?? ''}';
  String get proof => '${j['pf'] ?? ''}';
}

class Tourneys {
  final TeamStore s;
  Tourneys([TeamStore? s]) : s = s ?? TeamStore.i;
  int get now => TeamStore.now();

  List<Tourney> get all => [for (final t in s.tourneys.values) if (t['del'] != true) Tourney(t)]..sort((a, b) => b.created.compareTo(a.created));
  Tourney? byId(String id) => s.tourneys[id] == null ? null : Tourney(s.tourneys[id]!);
  List<TMatch> matches(String t) => [for (final m in s.tmatches.values) if (m['t'] == t) TMatch(m)]..sort((a, b) => a.round != b.round ? a.round.compareTo(b.round) : a.bracket != b.bracket ? a.bracket.compareTo(b.bracket) : a.slot.compareTo(b.slot));

  /// Seed order: this season's standings (then last season's), or a shuffle fixed by the tournament id.
  List<String> seeds(String id, List<String> players, String seeding) {
    if (seeding == 'season') {
      final se = Seasons(s);
      num pts(String m, Season x) => se.people(x).where((r) => r.key == m).firstOrNull?.points ?? 0;
      final cur = se.current, prev = cur.prev;
      return [...players]..sort((a, b) { final d = pts(b, cur).compareTo(pts(a, cur)); if (d != 0) return d; final e = pts(b, prev).compareTo(pts(a, prev)); return e != 0 ? e : a.compareTo(b); });
    }
    return [...players]..shuffle(math.Random(id.codeUnits.fold<int>(7, (h, c) => (h * 31 + c) & 0x7fffffff)));
  }

  Tourney create({required String name, required TFormat format, required String seeding, required String game, String gameName = '', required List<String> players, bool demo = false}) {
    final id = s.newId('T');
    final order = seeds(id, players.toSet().toList(), seeding);
    s.tourneys[id] = {'id': id, 'u': now, 'at': now, 'name': name, 'fmt': format.name, 'seed': seeding, 'game': game, 'gname': gameName, 'p': order, 'by': s.selfId, if (demo) 'demo': true};
    final t = Tourney(s.tourneys[id]!);
    if (!t.knockout) {
      _robin(t, twice: format == TFormat.league);
    }
    advance(t);
    s.save();
    return t;
  }

  void _put(Map<String, dynamic> m) { m['u'] = math.max(now, ((s.tmatches[m['id']]?['u'] as num?) ?? 0).toInt() + 1); s.tmatches[m['id']] = m; }

  void _match(Tourney t, int round, String k, int slot, String a, String b) {
    final id = '${t.id}.$k$round.$slot';
    if (s.tmatches.containsKey(id)) return;
    _put({'id': id, 't': t.id, 'r': round, 'k': k, 's': slot, 'a': a, 'b': b, if (b.isEmpty) 'w': a});
  }

  /// Circle method: every pair once per leg.
  void _robin(Tourney t, {required bool twice}) {
    final p = [...t.players];
    if (p.length.isOdd) p.add('');
    final n = p.length;
    var round = 1;
    for (var leg = 0; leg < (twice ? 2 : 1); leg++) {
      final r = [...p];
      for (var k = 0; k < n - 1; k++) {
        var slot = 0;
        for (var i = 0; i < n ~/ 2; i++) {
          var x = r[i], y = r[n - 1 - i];
          if (x.isEmpty || y.isEmpty) continue;
          if (leg == 1) { final z = x; x = y; y = z; }
          _match(t, round, 'R', slot++, x, y);
        }
        round++;
        r.insert(1, r.removeLast());
      }
    }
  }

  Map<String, int> losses(Tourney t) {
    final l = {for (final p in t.players) p: 0};
    for (final m in matches(t.id)) { final x = m.loser; if (x != null) l[x] = (l[x] ?? 0) + 1; }
    return l;
  }

  Map<String, int> wins(Tourney t) {
    final w = {for (final p in t.players) p: 0};
    for (final m in matches(t.id)) { if (m.played && !m.bye) w[m.winner] = (w[m.winner] ?? 0) + 1; }
    return w;
  }

  /// League / round robin table: wins, then head-to-head, then seed.
  List<(String, int, int)> table(Tourney t) {
    final w = wins(t), l = losses(t);
    int h2h(String a, String b) => matches(t.id).where((m) => m.played && m.has(a) && m.has(b) && m.winner == a).length;
    final order = [...t.players]..sort((a, b) { final d = w[b]!.compareTo(w[a]!); if (d != 0) return d; final h = h2h(b, a).compareTo(h2h(a, b)); return h != 0 ? h : t.players.indexOf(a).compareTo(t.players.indexOf(b)); });
    return [for (final p in order) (p, w[p]!, l[p]!)];
  }

  /// Builds the next round once every match so far is settled, and finishes the tournament.
  void advance(Tourney t) {
    if (t.done) return;
    final ms = matches(t.id);
    if (ms.any((m) => !m.played)) return;
    if (!t.knockout) { if (ms.isNotEmpty) _finish(t, table(t).first.$1); return; }
    final l = losses(t);
    final cap = t.format == TFormat.double ? 2 : 1;
    final alive = [for (final p in t.players) if (l[p]! < cap) p];
    if (alive.length <= 1) { if (alive.isNotEmpty) _finish(t, alive.single); return; }
    final round = ms.isEmpty ? 1 : ms.map((m) => m.round).reduce(math.max) + 1;
    final byes = {for (final m in ms) if (m.bye) m.a};
    void pair(List<String> pool, String k) {
      final p = [...pool];
      var slot = 0;
      if (p.length.isOdd) { final lucky = p.firstWhere((x) => !byes.contains(x), orElse: () => p.first); p.remove(lucky); _match(t, round, k, slot++, lucky, ''); }
      for (var i = 0; i < p.length ~/ 2; i++) { _match(t, round, k, slot++, p[i], p[p.length - 1 - i]); }
    }
    if (t.format == TFormat.knockout) { pair(alive, 'W'); }
    else {
      final w = [for (final p in alive) if (l[p] == 0) p], lb = [for (final p in alive) if (l[p] == 1) p];
      if (w.length + lb.length == 2 && (w.length == 1 || w.isEmpty)) { _match(t, round, 'F', 0, (w + lb)[0], (w + lb)[1]); }
      else { if (w.length >= 2) pair(w, 'W'); if (lb.length >= 2) pair(lb, 'L'); if (w.length < 2 && lb.length < 2) pair(alive, 'F'); }
    }
    // byes settle at once, which may open the round after
    if (matches(t.id).every((m) => m.played) && matches(t.id).length > ms.length) advance(t);
  }

  void _finish(Tourney t, String winner) {
    t.j['win'] = winner; t.j['u'] = math.max(now, ((t.j['u'] as num?) ?? 0).toInt() + 1); t.j['end'] = now;
    if (t.j['demo'] != true) s.putResult('TB${t.id}', winner, 'points', note: 'Tournament winner: ${t.name}', status: '', value: tBonus);
  }

  /// A player says who won: waits for the other player to agree.
  void claim(TMatch m, String winner, {String score = '', String proof = ''}) {
    final j = Map<String, dynamic>.from(m.j)..['w'] = winner..['st'] = 'pending'..['by'] = s.selfId;
    if (score.isNotEmpty) { j['sc'] = score; } else { j.remove('sc'); }
    if (proof.isNotEmpty) { j['pf'] = proof; } else { j.remove('pf'); }
    _put(j);
    s.save();
  }

  /// The other player agrees (or not). Agreed: the win goes on the crew leaderboard, the bracket moves on.
  /// Not agreed: the match is open again (play it again).
  void answer(TMatch m, bool agree) {
    final j = Map<String, dynamic>.from(m.j);
    final t = byId(m.t);
    if (agree) {
      j['st'] = '';
      _put(j);
      final win = '${j['w']}', lose = win == m.a ? m.b : m.a;
      if (t != null && t.j['demo'] != true) s.putResult('TM${m.id}', win, 'duel', note: '${t.name} (${tGames[t.game]})', status: '', vs: lose);
      if (t != null) advance(t);
    } else {
      j..remove('w')..['st'] = 'disputed';
      _put(j);
    }
    s.save();
  }

  /// Can this phone agree to the claim? The other player can (on their phone); in person, anyone holding this one.
  bool canAnswer(TMatch m) => m.status == 'pending' && m.claimBy != s.selfId && m.has(s.selfId);

  int trophiesOf(String member) => all.where((t) => t.winner == member).length;
  String nameOf(String id) => id.isEmpty ? 'Bye' : (s.members[id]?.name ?? 'Team mate');
}

/// Keeps tournaments in step over Crew Link: every change is sent to connected crew phones.
class TourneyLink extends ChangeNotifier implements LinkChannel {
  @override
  Future<void> onBulk(LinkSession s, Uint8List data) async {}
  static final i = TourneyLink();
  @override
  String get name => 'tourney';
  CrewLink? hub;
  void useHub(CrewLink h) { if (h.channels.containsKey(name)) return; hub = h; h.register(this); TeamStore.i.addListener(_changed); }
  int _sent = 0;
  Map<String, dynamic> _recs() => {'tourneys': [for (final t in TeamStore.i.tourneys.values) if (t['demo'] != true) t], 'tmatches': [for (final m in TeamStore.i.tmatches.values) if (TeamStore.i.tourneys[m['t']]?['demo'] != true) m]};
  int _stamp() => [...TeamStore.i.tourneys.values, ...TeamStore.i.tmatches.values].fold<int>(0, (a, r) => math.max(a, ((r['u'] as num?) ?? 0).toInt()));
  void _changed() {
    final st = _stamp();
    if (st <= _sent || hub == null) return;
    _sent = st;
    final r = _recs();
    for (final s in hub!.sessions.where((s) => s.state == SessionState.open)) { s.send(name, 'sync', r).catchError((_) {}); }
  }
  @override
  Future<void> onOpen(LinkSession s) async { if (TeamStore.i.tourneys.isNotEmpty) await s.send(name, 'sync', _recs()); }
  @override
  Future<void> onMessage(LinkSession s, LinkMessage m) async {
    if (m.type != 'sync') return;
    final st = TeamStore.i;
    final n = st.merge({'tourneys': m.body['tourneys'], 'tmatches': m.body['tmatches']});
    if (n == 0) return;
    _sent = math.max(_sent, _stamp()); // don't echo it straight back
    final x = Tourneys(st);
    for (final t in x.all) { x.advance(t); }
    st.save();
    notifyListeners();
  }
}

// ───────────────────────── screens ─────────────────────────
const tourneyColour = Color(0xFFFFC107);
Widget _head(BuildContext c, String t, [Widget? trailing]) => Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.s, Space.xs), child: Row(children: [Expanded(child: Text(t.toUpperCase(), style: AppText.section)), ?trailing]));

class TournamentsScreen extends StatelessWidget {
  const TournamentsScreen({super.key});
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: TeamStore.i,
      builder: (_, _) {
        final x = Tourneys();
        final all = x.all;
        final live = all.where((t) => !t.done).toList(), done = all.where((t) => t.done).toList();
        return Scaffold(
            appBar: bar('Tournaments'),
            body: ListView(key: const Key('tourney_list'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
              HeroHeader(
                  section: true,
                  heroKey: const Key('tourney_hero'),
                  eyebrow: 'Versus · team',
                  title: 'Tournaments',
                  subtitle: 'Knockout, double knockout, league or round robin, for duels, Team Link games, TV games or darts and pool. Winner gets a trophy and $tBonus season points.',
                  icon: Icons.account_tree,
                  color: tourneyColour,
                  stats: [HeroStat('on now', value: live.length), HeroStat('finished', value: done.length), HeroStat('your wins', value: x.trophiesOf(x.s.selfId))],
                  quick: [HeroQuick('New tournament', Icons.add, () => go(c, const NewTournamentScreen()), key: const Key('tourney_new'))]),
              _head(c, 'On now'),
              if (live.isEmpty) const Padding(padding: EdgeInsets.symmetric(horizontal: Space.l), child: Text('None on. Tap New tournament.')),
              for (final t in live) _TTile(t),
              if (done.isNotEmpty) _head(c, 'Finished'),
              for (final t in done) _TTile(t),
            ]));
      });
}

class _TTile extends StatelessWidget {
  final Tourney t;
  const _TTile(this.t);
  @override
  Widget build(BuildContext c) {
    final x = Tourneys();
    final open = x.matches(t.id).where((m) => !m.played).length;
    return ListTile(
        key: Key('tourney_${t.id}'),
        leading: Icon(t.done ? Icons.emoji_events : Icons.account_tree, color: tourneyColour),
        title: Text(t.name),
        subtitle: Text('${tFormatNames[t.format]} · ${t.gameName.isEmpty ? tGames[t.game] : t.gameName} · ${t.players.length} players · ${t.done ? 'won by ${x.nameOf(t.winner)}' : '$open to play'}'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => go(c, TournamentScreen(id: t.id)));
  }
}

class NewTournamentScreen extends StatefulWidget {
  final List<String>? players;
  const NewTournamentScreen({super.key, this.players});
  @override
  State<NewTournamentScreen> createState() => _NewTState();
}

class _NewTState extends State<NewTournamentScreen> {
  final name = TextEditingController(text: 'Break-room cup');
  final gname = TextEditingController();
  var format = TFormat.knockout;
  var seeding = 'random';
  var game = 'duel';
  late final picked = <String>{...?widget.players};
  @override
  Widget build(BuildContext c) {
    final ts = TeamStore.i;
    final free = [for (final m in ts.active) if (m.id == ts.selfId || m.freeAt(TeamStore.now())) m.id];
    Widget chips<T>(String key, Map<T, String> opts, T cur, void Function(T) set) => Wrap(spacing: 6, runSpacing: 4, children: [
          for (final e in opts.entries) ChoiceChip(key: Key('$key${e.key is Enum ? (e.key as Enum).name : e.key}'), label: Text(e.value), selected: e.key == cur, onSelected: (_) => setState(() => set(e.key))),
        ]);
    return Scaffold(
        appBar: bar('New tournament'),
        body: ListView(key: const Key('newt_list'), padding: const EdgeInsets.all(Space.l), children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
          const SizedBox(height: Space.m),
          Text('Format', style: Theme.of(c).textTheme.titleSmall),
          chips('fmt_', tFormatNames, format, (v) => format = v),
          Text(tFormatHow[format]!, style: Theme.of(c).textTheme.bodySmall),
          const SizedBox(height: Space.m),
          Text('Game', style: Theme.of(c).textTheme.titleSmall),
          chips('game_', tGames, game, (v) => game = v),
          TextField(controller: gname, decoration: const InputDecoration(labelText: 'Which game (optional)', hintText: 'e.g. Make 24, Mario Kart, 501 darts')),
          const SizedBox(height: Space.m),
          Text('Seeding', style: Theme.of(c).textTheme.titleSmall),
          chips('seed_', const {'random': 'Random', 'season': 'By this season'}, seeding, (v) => seeding = v),
          const SizedBox(height: Space.m),
          Row(children: [
            Expanded(child: Text('Players (${picked.length})', style: Theme.of(c).textTheme.titleSmall)),
            TextButton.icon(key: const Key('newt_free'), onPressed: () => setState(() => picked..clear()..addAll(free)), icon: const Icon(Icons.sports_esports, size: 18), label: Text('Who\'s free (${free.length})')),
          ]),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final m in ts.active)
              FilterChip(key: Key('newt_p_${m.id}'), label: Text(m.id == ts.selfId ? '${m.name} (you)' : m.name), selected: picked.contains(m.id), onSelected: (v) => setState(() => v ? picked.add(m.id) : picked.remove(m.id))),
          ]),
          const SizedBox(height: Space.l),
          FilledButton.icon(
              key: const Key('newt_go'),
              onPressed: picked.length < 2 ? null : () {
                final t = Tourneys().create(name: name.text.trim().isEmpty ? 'Tournament' : name.text.trim(), format: format, seeding: seeding, game: game, gameName: gname.text.trim(), players: picked.toList());
                Navigator.pushReplacement(c, MaterialPageRoute(builder: (_) => TournamentScreen(id: t.id)));
              },
              icon: const Icon(Icons.flag),
              label: Text(picked.length < 2 ? 'Pick at least 2 players' : 'Start with ${picked.length} players')),
        ]));
  }
}

String roundName(Tourney t, TMatch m, int lastRound) {
  if (!t.knockout) return 'Round ${m.round}';
  if (m.bracket == 'F') return 'Final';
  if (t.format == TFormat.double) return '${m.bracket == 'W' ? 'Winners' : 'Losers'} · round ${m.round}';
  return 'Round ${m.round}';
}

class TournamentScreen extends StatelessWidget {
  final String id;
  /// Opens the game for a match (set by the Arcade, so this file needs no game screens).
  static void Function(BuildContext c, Tourney t, TMatch m)? playHook;
  const TournamentScreen({super.key, required this.id});
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: TeamStore.i,
      builder: (_, _) {
        final x = Tourneys();
        final t = x.byId(id);
        if (t == null) return Scaffold(appBar: bar('Tournament'), body: const Center(child: Text('Removed')));
        final ms = x.matches(id);
        final rounds = <String, List<TMatch>>{};
        final last = ms.isEmpty ? 0 : ms.map((m) => m.round).reduce(math.max);
        for (final m in ms) { (rounds['${m.round}.${m.bracket}'] ??= []).add(m); }
        final mine = ms.where((m) => !m.played && m.has(x.s.selfId) && !m.bye).length;
        return Scaffold(
            appBar: bar('Tournament'),
            body: ListView(key: const Key('tourney_detail'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
              HeroHeader(
                  section: true,
                  heroKey: const Key('tdetail_hero'),
                  eyebrow: '${tFormatNames[t.format]} · ${t.gameName.isEmpty ? tGames[t.game] : t.gameName}',
                  title: t.name,
                  subtitle: t.done ? '${x.nameOf(t.winner)} won: trophy and $tBonus season points' : '${tFormatHow[t.format]}. Seeded ${t.seeding == 'season' ? 'by this season' : 'at random'}.',
                  icon: t.done ? Icons.emoji_events : Icons.account_tree,
                  color: tourneyColour,
                  stats: [HeroStat('players', value: t.players.length), HeroStat('played', text: '${ms.where((m) => m.played && !m.bye).length}/${ms.where((m) => !m.bye).length}'), HeroStat('yours to play', value: mine)]),
              if (!t.knockout) ...[
                _head(c, 'Table'),
                for (final (i, (p, w, l)) in x.table(t).indexed)
                  ListTile(key: Key('table_$p'), dense: true, leading: Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.w900)), title: Text(x.nameOf(p)), trailing: Text('$w W · $l L', style: const TextStyle(fontWeight: FontWeight.w700))),
              ],
              for (final e in rounds.entries) ...[
                _head(c, roundName(t, e.value.first, last)),
                for (final m in e.value) MatchTile(t, m),
              ],
            ]));
      });
}

class MatchTile extends StatelessWidget {
  final Tourney t;
  final TMatch m;
  const MatchTile(this.t, this.m, {super.key});
  @override
  Widget build(BuildContext c) {
    final x = Tourneys();
    final cs = Theme.of(c).colorScheme;
    Widget side(String p) => Expanded(child: Text(x.nameOf(p), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: p == m.a ? TextAlign.left : TextAlign.right,
        style: TextStyle(fontWeight: m.played && m.winner == p ? FontWeight.w900 : FontWeight.w500, color: m.played && m.winner != p ? cs.onSurfaceVariant : null)));
    final status = m.bye ? 'Bye: through' : m.played ? '${x.nameOf(m.winner)} won${m.score.isEmpty ? '' : ' ${m.score}'}${m.proof.isEmpty ? '' : ' · photo'}' : m.status == 'pending' ? '${x.nameOf(m.winner)} says they won · waiting for ${x.nameOf(m.winner == m.a ? m.b : m.a)}' : m.status == 'disputed' ? 'Disputed: play again' : 'To play';
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 3),
        child: Material(
            color: m.has(x.s.selfId) && !m.played ? Color.lerp(cs.surfaceContainerHigh, tourneyColour, .12) : cs.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(Radii.l),
            child: InkWell(
                key: Key('match_${m.id}'),
                borderRadius: BorderRadius.circular(Radii.l),
                onTap: m.bye || m.played || t.done ? null : () => matchPanel(c, t, m),
                child: Padding(
                    padding: const EdgeInsets.all(Space.m),
                    child: Column(children: [
                      Row(children: [side(m.a), const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('v')), if (m.bye) const Expanded(child: SizedBox()) else side(m.b)]),
                      const SizedBox(height: 2),
                      Text(status, style: TextStyle(fontSize: 12, color: m.status == 'pending' ? AppColors.accent : cs.onSurfaceVariant)),
                    ])))));
  }
}

/// Play / Who won? / Agree for one match. Slide-up, closes itself.
Future<void> matchPanel(BuildContext c, Tourney t, TMatch m, {bool demo = false}) async {
  final x = Tourneys();
  final me = x.s.selfId;
  final other = m.winner == m.a ? m.b : m.a;
  await showPanel(context: c, title: '${x.nameOf(m.a)} v ${x.nameOf(m.b)}', builder: (d) => ListView(key: const Key('match_panel'), shrinkWrap: true, children: [
        if (m.status == 'pending') ...[
          Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: Text('${x.nameOf(m.winner)} says they won${m.score.isEmpty ? '' : ' ${m.score}'}. ${x.nameOf(other)} must agree for it to count.')),
          if (m.proof.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: ClipRRect(borderRadius: BorderRadius.circular(Radii.m), child: Image.memory(base64Decode(m.proof), key: const Key('match_proof'), height: 160, fit: BoxFit.cover))),
          if (x.canAnswer(m) || m.claimBy == me) ...[
            ListTile(key: const Key('match_agree'), leading: const Icon(Icons.check_circle_outline, color: AppColors.parts), title: Text(x.canAnswer(m) ? 'Yes, ${x.nameOf(m.winner)} won' : '${x.nameOf(other)} agrees (in person, on this phone)'), onTap: () { if (!demo) x.answer(m, true); Navigator.pop(d); }),
            ListTile(key: const Key('match_disagree'), leading: const Icon(Icons.cancel_outlined), title: const Text('No: play it again'), onTap: () { if (!demo) x.answer(m, false); Navigator.pop(d); }),
          ],
        ] else ...[
          if (t.game != 'manual' && TournamentScreen.playHook != null)
            ListTile(key: const Key('match_play'), leading: const Icon(Icons.play_arrow), title: Text('Play ${t.gameName.isEmpty ? tGames[t.game] : t.gameName}'), onTap: () { Navigator.pop(d); TournamentScreen.playHook!(c, t, m); }),
          ListTile(key: const Key('match_score'), leading: const Icon(Icons.edit_note), title: const Text('Enter the score'), subtitle: const Text('Pool, darts, a console game… with an optional photo as proof'), onTap: () { Navigator.pop(d); scorePanel(c, m, demo: demo); }),
          Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0), child: Text('Who won?', style: Theme.of(d).textTheme.titleSmall)),
          for (final p in [m.a, m.b])
            ListTile(key: Key('match_won_$p'), leading: const Icon(Icons.emoji_events_outlined), title: Text(p == me ? 'I won' : '${x.nameOf(p)} won'), subtitle: Text('${x.nameOf(p == m.a ? m.b : m.a)} is asked to agree'), onTap: () { if (!demo) x.claim(m, p); Navigator.pop(d); }),
        ],
      ]));
}


/// Test hook: take a proof photo (small JPEG bytes) or null.
Future<Uint8List?> Function() proofPhoto = () async {
  try { final x = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 60, maxWidth: 480); return x == null ? null : await x.readAsBytes(); } catch (_) { return null; }
};

/// Manual score for a match: both scores, the higher one wins, optional photo proof. The other player agrees as usual.
Future<void> scorePanel(BuildContext c, TMatch m, {bool demo = false}) async {
  final x = Tourneys();
  final a = TextEditingController(), b = TextEditingController();
  Uint8List? photo;
  await showPanel(context: c, title: 'Score: ${x.nameOf(m.a)} v ${x.nameOf(m.b)}', builder: (d) => StatefulBuilder(builder: (d, ss) {
        final sa = int.tryParse(a.text), sb = int.tryParse(b.text);
        final ok = sa != null && sb != null && sa != sb;
        return SingleChildScrollView(key: const Key('score_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: TextField(key: const Key('score_a'), controller: a, keyboardType: TextInputType.number, onChanged: (_) => ss(() {}), decoration: InputDecoration(labelText: x.nameOf(m.a)))),
            const Padding(padding: EdgeInsets.symmetric(horizontal: Space.m), child: Text('–')),
            Expanded(child: TextField(key: const Key('score_b'), controller: b, keyboardType: TextInputType.number, onChanged: (_) => ss(() {}), decoration: InputDecoration(labelText: x.nameOf(m.b)))),
          ]),
          if (sa != null && sa == sb) Text('A draw can\'t settle a match: play a decider.', style: Theme.of(d).textTheme.bodySmall),
          const SizedBox(height: Space.s),
          TextButton.icon(key: const Key('score_photo'), onPressed: () async { final p = await proofPhoto(); if (p != null) ss(() => photo = p); }, icon: Icon(photo == null ? Icons.add_a_photo_outlined : Icons.check_circle, size: 18), label: Text(photo == null ? 'Add a photo as proof (optional)' : 'Photo added')),
          FilledButton(key: const Key('score_save'), onPressed: ok ? () {
            if (!demo) x.claim(m, sa > sb ? m.a : m.b, score: '$sa–$sb', proof: photo == null ? '' : base64Encode(photo!));
            Navigator.pop(d);
          } : null, child: const Text('Save score')),
          Text('${x.nameOf(m.a)} and ${x.nameOf(m.b)} both have to agree. The photo stays with the tournament (team scores only).', style: Theme.of(d).textTheme.bodySmall),
        ]));
      }));
}
