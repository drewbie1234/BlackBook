// v2.27 Seasons and trophies. Everything here is worked out from the crew scores and trackers already on the
// phone (and already shared by sync), so seasons add no new shared data: no vault, asset, job or game data.
// A season is a calendar month in local (UK) time. Season points: scoreboard points as they are, 3 per
// head-to-head or link battle win, and 1 for each other score logged (reaction test, arcade high score).
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'ds.dart';
import 'main.dart';
import 'team.dart';
import 'tournament.dart';
import 'team_screen.dart' show Avatar, avatarPal, MemberScreen;

const trophyColour = Color(0xFFFFC107);
const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

/// A season (one calendar month).
class Season {
  final int year, month;
  const Season(this.year, this.month);
  factory Season.of(DateTime t) => Season(t.year, t.month);
  factory Season.ofMs(int ms) => Season.of(DateTime.fromMillisecondsSinceEpoch(ms));
  DateTime get start => DateTime(year, month);
  DateTime get end => DateTime(year, month + 1);
  Season get prev => Season.of(DateTime(year, month - 1));
  String get key => '$year-${month.toString().padLeft(2, '0')}';
  String get name => '${_months[month - 1]} $year';
  String get short => _months[month - 1];
  bool contains(int ms) => ms >= start.millisecondsSinceEpoch && ms < end.millisecondsSinceEpoch;
  int daysLeft(DateTime now) => math.max(0, DateTime(end.year, end.month, end.day).difference(DateTime(now.year, now.month, now.day)).inDays);
  @override
  bool operator ==(Object other) => other is Season && other.year == year && other.month == month;
  @override
  int get hashCode => year * 13 + month;
}

num seasonValue(ScoreEntry s) => s.kind == 'points' ? s.value : (s.kind == 'duel' || s.kind == 'link') ? 3 * s.value : 1;

class Standing {
  final String key, label, sub;
  final num points;
  final bool mine;
  final int color;
  const Standing(this.key, this.label, this.sub, this.points, this.mine, this.color);
}

class SeasonBadge {
  final String id, label, how;
  final IconData icon;
  const SeasonBadge(this.id, this.label, this.how, this.icon);
}

const badges = [
  SeasonBadge('first', 'On the board', 'Log your first score', Icons.flag),
  SeasonBadge('quick', 'Quick hands', 'Reaction test in 220 ms or less', Icons.bolt),
  SeasonBadge('duellist', 'Duellist', 'Win 3 head-to-head games', Icons.sports_kabaddi),
  SeasonBadge('regular', 'Regular', 'Score on 10 different days', Icons.event_available),
  SeasonBadge('bigmonth', 'Big month', '50 season points in one month', Icons.trending_up),
  SeasonBadge('tea', 'Tea hero', 'Make 10 tea rounds', Icons.emoji_food_beverage),
  SeasonBadge('champ', 'Season champion', 'Top of the team in a finished season', Icons.emoji_events),
  SeasonBadge('shift', 'Shift champions', 'Your shift won a finished season', Icons.groups),
];

/// A trophy: a finished season won by a person or a shift.
class Trophy {
  final Season season;
  final String winnerKey, winner;
  final bool shift;
  final num points;
  const Trophy(this.season, this.winnerKey, this.winner, this.shift, this.points);
}

class Seasons {
  final TeamStore s;
  Seasons([TeamStore? s]) : s = s ?? TeamStore.i;
  DateTime get now => DateTime.fromMillisecondsSinceEpoch(TeamStore.now());
  Season get current => Season.of(now);

  Iterable<ScoreEntry> _live(Season se) {
    final live = {for (final m in s.active) m.id};
    return s.scores.values.where((e) => !e.off && live.contains(e.member) && se.contains(e.at));
  }

  /// People standings for a season, best first (ties by name).
  List<Standing> people(Season se) {
    final per = <String, num>{};
    for (final e in _live(se)) { per[e.member] = (per[e.member] ?? 0) + seasonValue(e); }
    final out = [for (final e in per.entries) () { final m = s.members[e.key]!; return Standing(m.id, m.name, '', e.value, m.id == s.selfId, m.color); }()];
    return out..sort((a, b) => b.points != a.points ? b.points.compareTo(a.points) : a.label.compareTo(b.label));
  }

  /// Shift championship: each shift's total season points.
  List<Standing> shifts(Season se) {
    final per = <String, num>{}, cnt = <String, Set<String>>{};
    for (final e in _live(se)) {
      final sh = s.members[e.member]!.shift;
      per[sh] = (per[sh] ?? 0) + seasonValue(e);
      (cnt[sh] ??= {}).add(e.member);
    }
    final mine = s.me.shift;
    final out = [for (final e in per.entries) Standing(e.key, e.key, '${cnt[e.key]!.length} ${cnt[e.key]!.length == 1 ? 'person' : 'people'}${e.key == mine ? ' · your shift' : ''}', e.value, e.key == mine, e.key.hashCode % 8)];
    return out..sort((a, b) => b.points != a.points ? b.points.compareTo(a.points) : a.label.compareTo(b.label));
  }

  /// Finished seasons that have any scores, newest first (up to two years back).
  List<Season> finished() {
    final cur = current;
    final set = <Season>{};
    for (final e in s.scores.values) {
      if (e.off) continue;
      final se = Season.ofMs(e.at);
      if (se.start.isBefore(cur.start) && cur.start.difference(se.start).inDays < 731) set.add(se);
    }
    return set.toList()..sort((a, b) => b.start.compareTo(a.start));
  }

  /// One person trophy and one shift trophy per finished season (a tie at the top shares the trophy).
  List<Trophy> trophies() => [
        for (final se in finished()) ...[
          for (final p in _top(people(se))) Trophy(se, p.key, p.label, false, p.points),
          for (final p in _top(shifts(se))) Trophy(se, p.key, p.label, true, p.points),
        ]
      ];
  static List<Standing> _top(List<Standing> l) => l.isEmpty || l.first.points <= 0 ? const [] : l.where((x) => x.points == l.first.points).toList();

  List<Trophy> trophiesOf(Member m) => [for (final t in trophies()) if (t.shift ? t.winnerKey == m.shift : t.winnerKey == m.id) t];

  /// Badge ids earned by a member.
  Set<String> earned(Member m) {
    final mine = s.scores.values.where((e) => !e.off && e.member == m.id).toList();
    final out = <String>{};
    if (mine.isNotEmpty) out.add('first');
    if (mine.any((e) => e.kind == 'reaction' && e.value <= 220)) out.add('quick');
    if (mine.where((e) => e.kind == 'duel').fold<num>(0, (a, e) => a + e.value) >= 3) out.add('duellist');
    if ({for (final e in mine) DateTime.fromMillisecondsSinceEpoch(e.at).toIso8601String().substring(0, 10)}.length >= 10) out.add('regular');
    final byMonth = <Season, num>{};
    for (final e in mine) { final se = Season.ofMs(e.at); byMonth[se] = (byMonth[se] ?? 0) + seasonValue(e); }
    if (byMonth.values.any((v) => v >= 50)) out.add('bigmonth');
    final teas = {for (final t in s.activeTrackers) if (t.type == TrackerType.tea) t.id};
    if (s.events.values.where((e) => !e.deleted && teas.contains(e.tracker) && e.member == m.id).length >= 10) out.add('tea');
    final tr = trophiesOf(m);
    if (tr.any((t) => !t.shift)) out.add('champ');
    if (tr.any((t) => t.shift)) out.add('shift');
    return out;
  }
}

// ───────────────────────── screens ─────────────────────────
Widget _head(BuildContext c, String t) => Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.xs), child: Text(t.toUpperCase(), style: AppText.section));

class SeasonScreen extends StatefulWidget {
  final bool shifts;
  const SeasonScreen({super.key, this.shifts = false});
  @override
  State<SeasonScreen> createState() => _SeasonState();
}

class _SeasonState extends State<SeasonScreen> {
  late bool shifts = widget.shifts;
  Season? pick;
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: TeamStore.i,
      builder: (_, _) {
        final x = Seasons();
        final cur = x.current, se = pick ?? cur, live = se == cur;
        final rows = shifts ? x.shifts(se) : x.people(se);
        final mine = rows.indexWhere((r) => r.mine);
        final seasons = [cur, ...x.finished()];
        return Scaffold(
            appBar: bar('Season'),
            body: ListView(key: const Key('season_list'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
              HeroHeader(
                  section: true,
                  heroKey: const Key('season_hero'),
                  eyebrow: live ? 'This season · ${se.daysLeft(x.now)} days left' : 'Finished season',
                  title: se.name,
                  subtitle: shifts ? 'Shift championship: every point anyone on a shift scores counts for that shift' : 'Points, head-to-head wins (3 each) and every score you log (1 each)',
                  icon: Icons.emoji_events,
                  color: trophyColour,
                  stats: [HeroStat(shifts ? 'shifts' : 'ranked', value: rows.length), HeroStat(shifts ? 'your shift' : 'your place', text: mine < 0 ? '–' : '#${mine + 1}'), HeroStat('top', text: rows.isEmpty ? '–' : '${rows.first.points.round()} pts')],
                  quick: [HeroQuick('Trophy cabinet', Icons.military_tech, () => go(c, const TrophyScreen()), key: const Key('season_trophies'))]),
              const SizedBox(height: Space.m),
              SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: Space.l),
                  child: Row(children: [
                    for (final (v, l) in [(false, 'People'), if (shifts) (true, 'Shift championship')])
                      Padding(padding: const EdgeInsets.only(right: Space.xs), child: ChoiceChip(key: Key('season_g_$v'), label: Text(l), selected: v == shifts, onSelected: (_) => setState(() => shifts = v), visualDensity: VisualDensity.compact)),
                  ])),
              const SizedBox(height: Space.xs),
              SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: Space.l),
                  child: Row(children: [
                    for (final s in seasons.take(12))
                      Padding(padding: const EdgeInsets.only(right: Space.xs), child: ChoiceChip(key: Key('season_m_${s.key}'), label: Text(s == cur ? 'This month' : s.short), selected: s == se, onSelected: (_) => setState(() => pick = s), visualDensity: VisualDensity.compact)),
                  ])),
              const SizedBox(height: Space.s),
              for (final (i, r) in rows.indexed) StandingRow(i + 1, r, shifts, champion: !live && i == 0),
              if (rows.isEmpty) const Padding(padding: EdgeInsets.all(Space.l), child: Text('No points in this season yet. Log a score or play a duel to get going.')),
            ]));
      });
}

class StandingRow extends StatelessWidget {
  final int rank;
  final Standing r;
  final bool shift, champion;
  const StandingRow(this.rank, this.r, this.shift, {super.key, this.champion = false});
  @override
  Widget build(BuildContext c) {
    final m = shift ? null : TeamStore.i.members[r.key];
    final medal = rank <= 3 ? [AppColors.accent, const Color(0xFFB0BEC5), const Color(0xFFBF8B5E)][rank - 1] : Theme.of(c).colorScheme.onSurfaceVariant;
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 3),
        child: Material(
            color: r.mine ? Color.lerp(Theme.of(c).colorScheme.surfaceContainerHigh, trophyColour, .12) : Theme.of(c).colorScheme.surfaceContainerHigh,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.l), side: r.mine ? BorderSide(color: trophyColour.withValues(alpha: .5)) : BorderSide.none),
            child: InkWell(
                borderRadius: BorderRadius.circular(Radii.l),
                onTap: m == null ? null : () => go(c, MemberScreen(id: m.id)),
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s + 2),
                    child: Row(children: [
                      SizedBox(width: 30, child: Text('$rank', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: medal))),
                      if (m != null) Avatar(m, size: 34) else Container(width: 34, height: 34, alignment: Alignment.center, decoration: BoxDecoration(color: Color(avatarPal[r.color % 8]).withValues(alpha: .2), borderRadius: BorderRadius.circular(9)), child: Icon(Icons.schedule, size: 18, color: Color(avatarPal[r.color % 8]))),
                      const SizedBox(width: Space.m),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(r.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(c).textTheme.bodySmall),
                      ])),
                      if (champion) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.emoji_events, size: 18, color: trophyColour)),
                      Text('${r.points.round()} pts', style: const TextStyle(fontWeight: FontWeight.w800)),
                    ])))));
  }
}

class TrophyScreen extends StatelessWidget {
  const TrophyScreen({super.key});
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: TeamStore.i,
      builder: (_, _) {
        final x = Seasons();
        final me = TeamStore.i.me;
        final got = x.earned(me);
        final mine = x.trophiesOf(me);
        final all = x.trophies();
        final muted = Theme.of(c).colorScheme.onSurfaceVariant;
        return Scaffold(
            appBar: bar('Trophy cabinet'),
            body: ListView(key: const Key('trophy_list'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
              HeroHeader(
                  section: true,
                  heroKey: const Key('trophy_hero'),
                  eyebrow: 'Your cabinet · ${me.shift}',
                  title: me.name,
                  subtitle: mine.isEmpty && Tourneys().trophiesOf(me.id) == 0 ? 'Win a month, or help your shift win one, to put a trophy in here.' : '${mine.length} ${mine.length == 1 ? 'trophy' : 'trophies'} so far',
                  icon: Icons.military_tech,
                  color: trophyColour,
                  stats: [HeroStat('trophies', value: mine.length + Tourneys().trophiesOf(me.id)), HeroStat('badges', text: '${got.length}/${badges.length}'), HeroStat('seasons', value: x.finished().length)],
                  quick: [HeroQuick('This season', Icons.emoji_events, () => go(c, const SeasonScreen()), key: const Key('trophy_season'))]),
              _head(c, 'Trophies'),
              if (mine.isEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: Space.l), child: Text('None yet.', style: TextStyle(color: muted))),
              for (final t in mine)
                ListTile(key: Key('trophy_${t.season.key}_${t.shift}'), leading: Icon(t.shift ? Icons.groups : Icons.emoji_events, color: trophyColour), title: Text(t.shift ? '${t.season.name} · shift champions' : '${t.season.name} · team champion'), subtitle: Text(t.shift ? '${t.winner} with ${t.points.round()} pts' : '${t.points.round()} pts')),
              if (Tourneys().trophiesOf(me.id) > 0) ...[
                _head(c, 'Tournament trophies'),
                for (final t in Tourneys().all.where((t) => t.winner == me.id))
                  ListTile(key: Key('ttrophy_${t.id}'), leading: const Icon(Icons.account_tree, color: trophyColour), title: Text(t.name), subtitle: Text('${tFormatNames[t.format]} · +$tBonus season points')),
              ],
              _head(c, 'Badges'),
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.l),
                  child: Wrap(spacing: Space.s, runSpacing: Space.s, children: [
                    for (final b in badges)
                      SizedBox(
                          key: Key('badge_${b.id}'),
                          width: 108,
                          child: Opacity(
                              opacity: got.contains(b.id) ? 1 : .4,
                              child: Column(children: [
                                Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(shape: BoxShape.circle, color: (got.contains(b.id) ? trophyColour : muted).withValues(alpha: .16), border: Border.all(color: (got.contains(b.id) ? trophyColour : muted).withValues(alpha: .5))), child: Icon(b.icon, color: got.contains(b.id) ? trophyColour : muted)),
                                const SizedBox(height: 4),
                                Text(b.label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                                Text(b.how, textAlign: TextAlign.center, maxLines: 2, style: TextStyle(fontSize: 10, color: muted)),
                              ]))),
                  ])),
              _head(c, 'Past champions'),
              if (all.isEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: Space.l), child: Text('No finished seasons yet. The first one ends on the 1st.', style: TextStyle(color: muted))),
              for (final se in x.finished())
                ListTile(
                    dense: true,
                    leading: const Icon(Icons.emoji_events_outlined, color: trophyColour),
                    title: Text(se.name),
                    subtitle: Text([
                      for (final t in all.where((t) => t.season == se && !t.shift)) t.winner,
                      for (final t in all.where((t) => t.season == se && t.shift)) '${t.winner} shift',
                    ].join(' · ')),
                    onTap: () => go(c, const SeasonScreen())),
            ]));
      });
}

/// Crew hub line for the season tile.
String seasonLine() {
  final x = Seasons();
  final p = x.people(x.current), sh = x.shifts(x.current);
  if (p.isEmpty) return 'No points this month yet';
  return 'Leading: ${p.first.label}${sh.isEmpty ? '' : ' · ${sh.first.label} shift'} · ${x.current.daysLeft(x.now)} days left';
}
