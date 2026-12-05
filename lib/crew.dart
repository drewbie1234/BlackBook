// v2.17 Crew: the break-room corner. Team scoreboards, spinners and a few games. Fully offline;
// game links open in the browser only when tapped. Saved locally and included in full backups.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';
import 'crew_join.dart' show joinWizard;
import 'h2h.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'ds.dart';
import 'hub.dart' show askText, confirm;
import 'main.dart';
import 'emu_screen.dart' show ArcadeScreen, joinFree;
import 'free.dart';
import 'team.dart' show TeamStore;
import 'app_camera.dart' show takeOnePhoto;
import 'team_screen.dart';
import 'crew_drop.dart';
import 'file_share.dart' show FileShare, TState;
import 'crew_link_switch.dart';
import 'crewlink/link.dart' show SessionState;
import 'emu_link.dart' show CableLink;
import 'game_night.dart';
import 'dolphin_netplay.dart' show DolphinNetplay;
import 'shift.dart' show ShiftStore;
import 'whatsapp.dart';

const crewColour = Color(0xFFFF7043);
const _pal = [0xFFFFB300, 0xFF4FC3F7, 0xFF66BB6A, 0xFFF06292, 0xFFBA68C8, 0xFFFF8A65, 0xFF26C6DA, 0xFFD4E157];

class CrewTeam {
  String name;
  int color, points;
  List<String> players;
  /// v2.20: player name → crew member id (set in the player picker). Leaderboard points go by id, not name.
  Map<String, String> links;
  CrewTeam(this.name, this.color, {this.points = 0, List<String>? players, Map<String, String>? links}) : players = players ?? [], links = links ?? {};
  Map<String, dynamic> toJson() => {'name': name, 'color': color, 'points': points, 'players': players, if (links.isNotEmpty) 'links': links};
  factory CrewTeam.fromJson(Map j) => CrewTeam(j['name'] ?? 'Team', j['color'] ?? _pal[0], points: j['points'] ?? 0, players: [for (final p in (j['players'] as List? ?? [])) '$p'],
      links: {for (final e in ((j['links'] as Map?) ?? {}).entries) '${e.key}': '${e.value}'});
}

class ScoreEvent {
  final DateTime t;
  final String team;
  final int delta;
  ScoreEvent(this.t, this.team, this.delta);
  Map<String, dynamic> toJson() => {'t': t.toIso8601String(), 'team': team, 'd': delta};
  factory ScoreEvent.fromJson(Map j) => ScoreEvent(DateTime.tryParse(j['t'] ?? '') ?? DateTime.now(), j['team'] ?? '', j['d'] ?? 0);
}

class Board {
  String id, name;
  List<CrewTeam> teams;
  List<ScoreEvent> history;
  Board(this.id, this.name, {List<CrewTeam>? teams, List<ScoreEvent>? history}) : teams = teams ?? [], history = history ?? [];
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'teams': [for (final t in teams) t.toJson()], 'history': [for (final h in history) h.toJson()]};
  factory Board.fromJson(Map j) => Board(j['id'] ?? 'B${DateTime.now().microsecondsSinceEpoch}', j['name'] ?? 'Board',
      teams: [for (final t in (j['teams'] as List? ?? [])) CrewTeam.fromJson(t)], history: [for (final h in (j['history'] as List? ?? [])) ScoreEvent.fromJson(h)]);
}

class Wheel {
  String id, name;
  List<String> items;
  /// 'Pick someone': the slices come from every player on every board.
  bool people;
  Wheel(this.id, this.name, this.items, {this.people = false});
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'items': items, 'people': people};
  factory Wheel.fromJson(Map j) => Wheel(j['id'] ?? 'W${DateTime.now().microsecondsSinceEpoch}', j['name'] ?? 'Wheel', [for (final x in (j['items'] as List? ?? [])) '$x'], people: j['people'] == true);
}

class GameLink {
  String name, url;
  GameLink(this.name, this.url);
  Map<String, dynamic> toJson() => {'name': name, 'url': url};
  factory GameLink.fromJson(Map j) => GameLink(j['name'] ?? '', j['url'] ?? '');
}

const takeawayPreset = ['Pizza', 'Chinese', 'Indian', 'Chippy', 'Kebab', 'Burger', 'Thai', 'Sushi'];

class CrewStore extends ChangeNotifier {
  static final i = CrewStore();
  static const _k = 'fixit_crew_v1';
  List<Board> boards = [];
  List<Wheel> wheels = [];
  List<GameLink> links = [];
  int best = 0; // best reaction time, ms (0 = none yet)
  bool loaded = false;

  /// Demo data is written on the very first run only; after that the saved lists (even empty) are used.
  Future<void> load() async {
    try {
      final s = (await SharedPreferences.getInstance()).getString(_k);
      if (s == null) { _seed(); await save(); } else { fromJson(jsonDecode(s), notify: false); }
    } catch (_) {
      _seed();
    }
    loaded = true;
    notifyListeners();
  }

  void _seed() {
    boards = [
      Board('B1', 'Pool league', teams: [
        CrewTeam('Days', _pal[0], points: 12, players: ['Alex', 'Morgan', 'Jordan']),
        CrewTeam('Nights', _pal[1], points: 9, players: ['Riley', 'Taylor', 'Casey']),
      ]),
      Board('B2', 'Quiz Friday', teams: [CrewTeam('Maintenance', _pal[2], points: 4), CrewTeam('Production', _pal[3], points: 6)]),
    ];
    wheels = [Wheel('W1', 'Takeaway', [...takeawayPreset]), Wheel('W2', 'Pick someone', [], people: true), Wheel('W3', 'Brew round', ['Tea', 'Coffee', 'Hot choc', 'Water'])];
    links = [GameLink('Wordle', 'https://www.nytimes.com/games/wordle'), GameLink('GeoGuessr', 'https://www.geoguessr.com'), GameLink('Chess', 'https://lichess.org')];
  }

  List<String> get people => {for (final m in TeamStore.i.active) m.name, for (final b in boards) for (final t in b.teams) ...t.players}.toList(); // v2.20: crew members too
  List<String> slices(Wheel w) => w.people ? people : w.items;

  Map<String, dynamic> toJson() => {'boards': [for (final b in boards) b.toJson()], 'wheels': [for (final w in wheels) w.toJson()], 'links': [for (final l in links) l.toJson()], 'best': best};
  void fromJson(Map j, {bool notify = true}) {
    boards = [for (final b in (j['boards'] as List? ?? [])) Board.fromJson(b)];
    wheels = [for (final w in (j['wheels'] as List? ?? [])) Wheel.fromJson(w)];
    links = [for (final l in (j['links'] as List? ?? [])) GameLink.fromJson(l)];
    best = j['best'] ?? 0;
    loaded = true;
    if (notify) notifyListeners();
  }

  Future<void> save({bool strict = false}) async {
    notifyListeners();
    try {
      if (!await (await SharedPreferences.getInstance()).setString(_k, jsonEncode(toJson())) && strict) throw StateError('Could not save crew data');
    } catch (_) { if (strict) rethrow; }
  }

  void score(Board b, CrewTeam t, int d) {
    t.points += d;
    b.history.insert(0, ScoreEvent(DateTime.now(), t.name, d));
    TeamStore.i.creditBoard(b.name, t.links, t.players, d); // v2.20 leaderboards
    if (b.history.length > 200) b.history.removeRange(200, b.history.length);
    save();
  }

  void reset(Board b) { for (final t in b.teams) { t.points = 0; } b.history.clear(); save(); }
}

String _id(String p) => '$p${DateTime.now().microsecondsSinceEpoch}';

/// Small framed tile used on the Crew hub and Home (icon, label, one-line detail).
class CrewTile extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  final Color color;
  final VoidCallback onTap;
  const CrewTile(this.icon, this.title, this.sub, this.color, this.onTap, {super.key});
  @override
  Widget build(BuildContext c) => Material(
      color: Color.lerp(Theme.of(c).colorScheme.surfaceContainerHigh, color, .08),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.l), side: BorderSide(color: color.withValues(alpha: .35))),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
          onTap: onTap,
          child: Padding(
              padding: const EdgeInsets.all(Space.m),
              child: Row(children: [
                Container(padding: const EdgeInsets.all(9), decoration: BoxDecoration(color: color.withValues(alpha: .16), shape: BoxShape.circle), child: Icon(icon, color: color, size: 22)),
                const SizedBox(width: Space.m),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Theme.of(c).colorScheme.onSurfaceVariant)),
                ])),
                Icon(Icons.chevron_right, color: color.withValues(alpha: .8)),
              ]))));
}

// ───────────────────────── hub ─────────────────────────
class CrewScreen extends StatelessWidget {
  const CrewScreen({super.key});
  /// v2.33: who's nearby right now (phones Crew Link can see or is linked with).
  static List<String> nearby() {
    final h = CableLink.i.hub;
    if (h == null) return const [];
    return {for (final p in h.peers.values) p.name, for (final s in h.sessions) if (s.state == SessionState.open) s.peerName}.where((n) => n.isNotEmpty).toList();
  }
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: Listenable.merge([H2hStore.i, CrewStore.i, TeamStore.i, FreeLink.i, CrewDrop.i, GameNight.i, crewLinkListenable()]),
      builder: (_, _) {
        final s = CrewStore.i, t = TeamStore.i;
        final me = t.me;
        final near = nearby();
        final demo = t.active.any((m) => m.demo);
        final waiting = CrewDrop.i.pending.length + FileShare.i.transfers.values.where((x) => x.incoming && x.state == TState.offered).length;
        final endMsg = shiftEndText(DateTime.now(), me.name);
        return Scaffold(
            appBar: topBar(c, 'Team'),
            body: ListView(key: const Key('crew_list'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
              HeroHeader(
                  section: true,
                  heroKey: const Key('crew_hero'),
                  eyebrow: t.noTeam ? 'No team' : demo ? 'Your team · demo' : 'Your team',
                  title: t.noTeam ? 'Not in a team' : t.teamName,
                  subtitle: near.isEmpty ? 'Nobody nearby right now' : 'Nearby: ${near.take(3).join(', ')}${near.length > 3 ? ' +${near.length - 3}' : ''}',
                  icon: Icons.groups,
                  color: crewColour,
                  head: Row(children: [
                    // v2.33.3: the badge is the Edit team button (pencil on it): name and photo, one tap
                    Tooltip(message: 'Edit team', child: InkWell(key: const Key('team_edit'), customBorder: const CircleBorder(), onTap: () => editTeamPanel(c), child: Stack(clipBehavior: Clip.none, children: [
                      TeamBadge(t.teamName, photo: t.teamPhoto, key: const Key('team_badge')),
                      Positioned(right: -2, bottom: -2, child: Container(padding: const EdgeInsets.all(4), decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 3)]), child: const Icon(Icons.edit, size: 14, color: crewColour))),
                    ]))),
                    const SizedBox(width: Space.m),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text((t.noTeam ? 'No team yet' : demo ? 'Your team · demo' : 'Your team').toUpperCase(), style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .6)),
                      Text(t.noTeam ? 'Join or start one' : t.teamName, key: const Key('team_name'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
                      Text(near.isEmpty ? 'Nobody nearby right now' : 'Nearby: ${near.take(3).join(', ')}${near.length > 3 ? ' +${near.length - 3}' : ''}', key: const Key('team_nearby'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70)),
                    ])),
                  ]),
                  stats: [HeroStat('in the team', value: t.noTeam ? 0 : t.active.length), HeroStat('nearby', value: near.length), HeroStat('last sync', text: t.lastSync == 0 ? 'never' : whenAgo(t.lastSync))],
                  // v2.35.1: the important buttons live here, one tap each
                  // v2.36.1: Invite to team is on the banner (one tap, no need to open the Team panel)
                  quick: [
                    if (t.noTeam) HeroQuick('Join a team', Icons.qr_code_scanner, () => joinWizard(c), key: const Key('hq_join'))
                    else ...[
                      HeroQuick('Invite to team', Icons.person_add_alt_1, () => showConnect(c), key: const Key('hq_invite')),
                      HeroQuick('Team', Icons.groups_2, () => showTeamPanel(c), key: const Key('hq_team')),
                    ],
                    crewLinkQuick(c),
                    if (!t.noTeam) HeroQuick('Join a team', Icons.qr_code_scanner, () => joinWizard(c), key: const Key('hq_join')),
                    HeroQuick('Message', Icons.chat, () => quickMessagePanel(c), key: const Key('hq_wa')),
                  ],
                  // v2.36: same height as every tab hero
                  bottom: Row(key: const Key('team_hero_line'), children: [const Icon(Icons.sports_kabaddi, size: 16, color: Colors.white70), const SizedBox(width: 6), Expanded(child: Text(H2hStore.i.list.isEmpty ? 'Team Link: ${crewLinkLine()}' : H2hStore.i.summary, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12.5, fontWeight: FontWeight.w600)))])),
              // v2.35.1: after Leave you're in no team: two clear choices
              if (t.noTeam) ...[
                Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xs), child: Text("You're not in a team", key: const Key('no_team_title'), style: Theme.of(c).textTheme.titleMedium)),
                _pad(CrewTile(Icons.qr_code_scanner, 'Join a team', "Scan a teammate's invite QR, then link phones with Team Link", teamColor, () => joinWizard(c), key: const Key('no_team_join'))),
                _pad(CrewTile(Icons.group_add, 'Start a team', 'Name it, you become the admin, then invite people', teamColor, () => startTeamFlow(c), key: const Key('no_team_start'))),
              ],
              const FreeBanner(onJoin: joinFree),
              if (demo) _pad(CrewTile(Icons.info_outline, 'This is a demo team', 'Made-up people to try things out. Leave it any time and you get your own team.', teamColor, () => showTeamPanel(c), key: const Key('demo_tile'))),
              if (waiting > 0) _pad(CrewTile(Icons.move_to_inbox, 'Received from team · $waiting', 'Tap to see and accept', teamColor, () => receivedPanel(c), key: const Key('received_banner'))),
              _head('Members', () => editMember(c, null), 'add_member'),
              for (final m in [...t.active]..sort((a, b) => a.id == me.id ? -1 : b.id == me.id ? 1 : a.name.toLowerCase().compareTo(b.name.toLowerCase()))) MemberRow(m),
              // ── PLAY ── v2.35.1: one simple head-to-head tracker
              _head('Play', () => newH2h(c), 'h2h_new_btn'),
              _pad(CrewTile(Icons.sports_kabaddi, 'Head-to-head', H2hStore.i.summary, crewColour, () => go(c, const H2hScreen()), key: const Key('h2h_tile'))),
              // ── FUN ──
              _head('Fun', null, ''),
              _sub(c, 'Spinners', () async { final n = await askText(c, 'New spinner', hint: 'e.g. Who makes the brew'); if (n != null && n.trim().isNotEmpty) { final w = Wheel(_id('W'), n.trim(), ['Yes', 'No']); s.wheels.add(w); await s.save(); if (c.mounted) go(c, SpinnerScreen(id: w.id)); } }, 'add_wheel'),
              for (final w in s.wheels)
                _pad(GestureDetector(key: Key('wheel_lp_${w.id}'), onLongPress: () => wheelOptions(c, w), child: CrewTile(w.people ? Icons.person_search : Icons.donut_large, w.name, w.people ? '${s.people.length} people from your team and teams' : '${w.items.length} options', const Color(0xFFFFCA28), () => go(c, SpinnerScreen(id: w.id)), key: Key('wheel_${w.id}')))),
              _sub(c, 'Trackers', () => addTracker(c), 'add_tracker'),
              for (final k in t.activeTrackers) _pad(TrackerTile(k)),
              // ── SEND & RECEIVE ── (v2.35.1: was "Share"; Team, Join and Crew Link moved up to the hero)
              _head('Send & receive', null, ''),
              if (endMsg != null) _pad(CrewTile(Icons.nightlight_round, 'Shift over? Send a handover', 'Opens WhatsApp with it started; you finish it and tap Send', teamColor, () => openWhatsApp(c, endMsg), key: const Key('shift_end_tile'))),
              _pad(CrewTile(Icons.upload_file, 'Send to team', 'A photo or file now, or ⋮ › Send to team on any job, asset or backup', teamColor, () => sendSomethingPanel(c), key: const Key('crew_send_tile'))),
              _pad(CrewTile(Icons.move_to_inbox, 'Received from team', waiting == 0 ? 'Nothing waiting' : '$waiting waiting for you to accept', teamColor, () => receivedPanel(c), key: const Key('received_tile'))),
              _pad(CrewTile(Icons.link, 'Team Link', '${crewLinkLine()} · ${t.lastSync == 0 ? 'never synced' : 'last sync ${whenAgo(t.lastSync)}'}', teamColor, () => go(c, const CrewLinkScreen()), key: const Key('crew_sync_tile'))),
              Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0), child: Row(children: [const Icon(Icons.lock_outline, size: 16), const SizedBox(width: Space.s), Expanded(child: Text(waNote, key: const Key('wa_note_crew'), style: Theme.of(c).textTheme.bodySmall))])),
              const PrivacyNote(),
            ]));
      });

  static Widget _sub(BuildContext c, String t, VoidCallback add, String key) => Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.s, 0),
      child: Row(children: [
        Expanded(child: Text(t, style: Theme.of(c).textTheme.labelLarge)),
        TextButton.icon(key: Key(key), onPressed: add, icon: const Icon(Icons.add, size: 18), label: const Text('New')),
      ]));
  static Widget _pad(Widget w) => Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: w);
  static Widget _head(String t, VoidCallback? add, String key) => Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.s, Space.xs),
      child: Row(children: [
        Expanded(child: Text(t.toUpperCase(), style: AppText.section)),
        if (add != null) TextButton.icon(key: Key(key), onPressed: add, icon: const Icon(Icons.add, size: 18), label: const Text('New')),
      ]));
}

// ───────────────────────── scoreboard ─────────────────────────
class BoardScreen extends StatelessWidget {
  final String id;
  const BoardScreen({super.key, required this.id});
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: CrewStore.i,
      builder: (_, _) {
        final s = CrewStore.i;
        final b = s.boards.where((x) => x.id == id).firstOrNull;
        if (b == null) return Scaffold(appBar: bar('Scoreboard'), body: const EmptyState('This board was deleted'));
        final ranked = b.teams.toList()..sort((x, y) => y.points - x.points);
        final top = ranked.isEmpty ? 0 : ranked.first.points;
        return Scaffold(
            appBar: bar(b.name, actions: [
              IconButton(key: const Key('board_history'), tooltip: 'History', icon: const Icon(Icons.history), onPressed: () => _history(c, b)),
              PopupMenuButton<String>(
                  key: const Key('board_menu'),
                  onSelected: (v) async {
                    if (v == 'rename') { final n = await askText(c, 'Rename board', initial: b.name, ok: 'Save'); if (n != null && n.trim().isNotEmpty) { b.name = n.trim(); s.save(); } }
                    if (v == 'reset' && c.mounted && await confirm(c, 'Reset ${b.name}?', 'All scores go back to 0 and the history is cleared.', 'Reset')) s.reset(b);
                    if (v == 'delete' && c.mounted && await confirm(c, 'Delete ${b.name}?', 'The board, its teams and history are removed.', 'Delete')) { s.boards.remove(b); s.save(); if (c.mounted) Navigator.pop(c); }
                  },
                  itemBuilder: (_) => const [PopupMenuItem(value: 'rename', child: Text('Rename')), PopupMenuItem(value: 'reset', child: Text('Reset scores')), PopupMenuItem(value: 'delete', child: Text('Delete board'))]),
            ]),
            body: ListView(key: const Key('board_list'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
              HeroHeader(
                  section: true,
                  eyebrow: 'Scoreboard',
                  title: b.name,
                  subtitle: ranked.length < 2 ? 'Add teams, then tap + or − to score.' : ranked[0].points == ranked[1].points ? 'All square at the top on ${ranked[0].points}.' : '${ranked[0].name} lead by ${ranked[0].points - ranked[1].points}.',
                  icon: Icons.emoji_events,
                  color: crewColour,
                  stats: [HeroStat('teams', value: b.teams.length), HeroStat('top score', value: top), HeroStat('scores logged', value: b.history.length)],
                  quick: [
                    HeroQuick('Add team', Icons.group_add, () async {
                      final n = await askText(c, 'New team', hint: 'Team name');
                      if (n != null && n.trim().isNotEmpty) { b.teams.add(CrewTeam(n.trim(), _pal[b.teams.length % _pal.length])); s.save(); }
                    }, key: const Key('add_team')),
                    HeroQuick('History', Icons.history, () => _history(c, b)),
                    HeroQuick('Reset', Icons.restart_alt, () async { if (await confirm(c, 'Reset ${b.name}?', 'All scores go back to 0 and the history is cleared.', 'Reset')) s.reset(b); }, key: const Key('reset_board')),
                  ]),
              for (final t in b.teams) _team(c, s, b, t, t.points == top && top > 0),
            ]));
      });

  Widget _team(BuildContext c, CrewStore s, Board b, CrewTeam t, bool lead) {
    final col = Color(t.color);
    Widget btn(String k, IconData i, int d) => Material(
        color: Colors.black.withValues(alpha: .28),
        shape: CircleBorder(side: BorderSide(color: col.withValues(alpha: .6))),
        child: InkWell(
            key: Key('${k}_${t.name}'),
            customBorder: const CircleBorder(),
            onTap: () { HapticFeedback.lightImpact(); s.score(b, t, d); },
            onLongPress: () { HapticFeedback.mediumImpact(); s.score(b, t, d * 5); },
            child: SizedBox(width: 52, height: 52, child: Icon(i, color: Color.lerp(col, Colors.white, .35)))));
    return Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
        child: Material(
            color: Color.lerp(Theme.of(c).colorScheme.surfaceContainerHigh, col, .1),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.l), side: BorderSide(color: col.withValues(alpha: lead ? .8 : .3), width: lead ? 1.5 : 1)),
            child: InkWell(
                borderRadius: BorderRadius.circular(Radii.l),
                onTap: () => _editTeam(c, s, b, t),
                child: Padding(
                    padding: const EdgeInsets.all(Space.m),
                    child: Row(children: [
                      btn('minus', Icons.remove, -1),
                      const SizedBox(width: Space.m),
                      Expanded(child: Column(children: [
                        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          if (lead) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.emoji_events, size: 16, color: AppColors.accent)),
                          Flexible(child: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, color: col))),
                        ]),
                        AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            transitionBuilder: (w, a) => ScaleTransition(scale: Tween(begin: .7, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutBack)), child: FadeTransition(opacity: a, child: w)),
                            child: Text('${t.points}', key: ValueKey('${t.name}${t.points}'), style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w900, fontFeatures: AppText.tabular, height: 1.1))),
                        Text(t.players.isEmpty ? 'Tap to add players' : t.players.join(', '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Theme.of(c).colorScheme.onSurfaceVariant)),
                      ])),
                      const SizedBox(width: Space.m),
                      btn('plus', Icons.add, 1),
                    ])))));
  }

  void _history(BuildContext c, Board b) => showAppSheet(
      context: c,
      title: 'History · ${b.name}',
      builder: (_) => b.history.isEmpty
          ? const Padding(padding: EdgeInsets.all(Space.l), child: EmptyState('No scores yet', icon: Icons.history))
          : ListView(key: const Key('history_list'), shrinkWrap: true, padding: const EdgeInsets.only(bottom: Space.l), children: [
              for (final h in b.history.take(60))
                ListTile(dense: true, leading: Icon(h.delta > 0 ? Icons.arrow_upward : Icons.arrow_downward, color: h.delta > 0 ? AppColors.parts : AppColors.jobs), title: Text('${h.team}  ${h.delta > 0 ? '+' : ''}${h.delta}'), trailing: Text('${_two(h.t.day)}/${_two(h.t.month)} ${_two(h.t.hour)}:${_two(h.t.minute)}')),
            ]));

  void _editTeam(BuildContext c, CrewStore s, Board b, CrewTeam t) => showAppSheet(
      context: c,
      title: t.name,
      builder: (x) => ListenableBuilder(
          listenable: s,
          builder: (_, _) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final p in t.players) InputChip(label: Text(p), onDeleted: () { t.players.remove(p); s.save(); }),
                  ActionChip(key: const Key('add_player'), avatar: const Icon(Icons.person_add, size: 18), label: const Text('Add player'), onPressed: () async {
                    final n = await askText(x, 'Add player to ${t.name}', hint: 'Name');
                    if (n != null && n.trim().isNotEmpty) { t.players.add(n.trim()); s.save(); }
                  }),
                ]),
                const SizedBox(height: Space.m),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final col in _pal)
                    InkWell(customBorder: const CircleBorder(), onTap: () { t.color = col; s.save(); }, child: Container(width: 36, height: 36, decoration: BoxDecoration(color: Color(col), shape: BoxShape.circle, border: Border.all(color: t.color == col ? Colors.white : Colors.white24, width: t.color == col ? 3 : 1)))),
                ]),
                const SizedBox(height: Space.m),
                ListTile(key: const Key('link_players'), contentPadding: EdgeInsets.zero, leading: const Icon(Icons.link), title: const Text('Link players to team members'), subtitle: Text('${t.players.where((p) => t.links[p] != null).length} of ${t.players.length} linked · points count on the leaderboards'), onTap: () => linkPlayers(x, t)),
                ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.edit), title: const Text('Rename team'), onTap: () async { final n = await askText(x, 'Rename team', initial: t.name, ok: 'Save'); if (n != null && n.trim().isNotEmpty) { t.name = n.trim(); s.save(); } }),
                ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.delete_outline, color: AppColors.danger), title: const Text('Remove team'), onTap: () { b.teams.remove(t); s.save(); Navigator.pop(x); }),
              ])));
}

String _two(int n) => n.toString().padLeft(2, '0');

// ───────────────────────── spinner ─────────────────────────
class SpinnerScreen extends StatefulWidget {
  final String id;
  /// Screenshot hook: start the spin straight away, optionally freezing at this fraction of it.
  final bool autoSpin;
  final double? freezeAt;
  const SpinnerScreen({super.key, required this.id, this.autoSpin = false, this.freezeAt});
  @override
  State<SpinnerScreen> createState() => _SpinnerState();
}

class _SpinnerState extends State<SpinnerScreen> with SingleTickerProviderStateMixin {
  late final ac = AnimationController(vsync: this, duration: const Duration(milliseconds: 4200));
  double from = 0, to = 0;
  int lastSlice = -1;
  final rnd = math.Random();
  String? result;

  double get angle => from + (to - from) * Curves.easeOutQuart.transform(ac.value);

  @override
  void initState() {
    super.initState();
    ac.addListener(() {
      final n = _slices.length;
      if (n == 0) return;
      final i = _sliceAt(angle, n);
      if (i != lastSlice) { lastSlice = i; HapticFeedback.selectionClick(); }
      setState(() {});
    });
    ac.addStatusListener((st) {
      if (st == AnimationStatus.completed) {
        HapticFeedback.heavyImpact();
        final n = _slices.length;
        if (n == 0) return;
        result = _slices[_sliceAt(to, n)];
        setState(() {});
        _showResult();
      }
    });
    if (widget.autoSpin) WidgetsBinding.instance.addPostFrameCallback((_) => _spin());
  }

  @override
  void dispose() { ac.dispose(); super.dispose(); }

  Wheel? get _w => CrewStore.i.wheels.where((w) => w.id == widget.id).firstOrNull;
  List<String> get _slices => _w == null ? const [] : CrewStore.i.slices(_w!);

  /// Which slice sits under the pointer at the top for a wheel turned by [a] radians.
  static int _sliceAt(double a, int n) {
    final seg = 2 * math.pi / n;
    final p = ((-a) % (2 * math.pi) + 2 * math.pi) % (2 * math.pi);
    return (p / seg).floor() % n;
  }

  void _spin() {
    if (ac.isAnimating || _slices.length < 2) return;
    HapticFeedback.mediumImpact();
    from = angle % (2 * math.pi);
    to = from + 2 * math.pi * (5 + rnd.nextInt(3)) + rnd.nextDouble() * 2 * math.pi;
    result = null;
    if (widget.freezeAt != null) { ac.value = widget.freezeAt!; return; }
    ac.forward(from: 0);
  }

  void _showResult() => showAppSheet(
      context: context,
      title: _w?.name ?? 'Result',
      builder: (x) => Padding(
          key: const Key('spin_result'),
          padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.celebration, color: AppColors.accent, size: 36),
            const SizedBox(height: Space.s),
            Text(result ?? '', textAlign: TextAlign.center, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900)),
            const SizedBox(height: Space.m),
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: () => Navigator.pop(x), icon: const Icon(Icons.check), label: oneLine('Done'))),
              const SizedBox(width: Space.s),
              Expanded(child: FilledButton.icon(key: const Key('spin_again'), onPressed: () { Navigator.pop(x); _spin(); }, icon: const Icon(Icons.refresh), label: oneLine('Spin again'))),
            ]),
          ])));

  void _edit() {
    final w = _w!;
    showAppSheet(
        context: context,
        title: 'Edit ${w.name}',
        builder: (x) => ListenableBuilder(
            listenable: CrewStore.i,
            builder: (_, _) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
                  if (w.people) const Text('This wheel uses everyone on your scoreboard teams. Add people from a scoreboard team.')
                  else ...[
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final it in w.items) InputChip(label: Text(it), onDeleted: () { w.items.remove(it); CrewStore.i.save(); }),
                      ActionChip(key: const Key('add_slice'), avatar: const Icon(Icons.add, size: 18), label: const Text('Add'), onPressed: () async {
                        final n = await askText(x, 'Add option', hint: 'e.g. Pizza');
                        if (n != null && n.trim().isNotEmpty) { w.items.add(n.trim()); CrewStore.i.save(); }
                      }),
                    ]),
                    const SizedBox(height: Space.s),
                    ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.lunch_dining), title: const Text('Use the Takeaway preset'), onTap: () { w.items = [...takeawayPreset]; CrewStore.i.save(); Navigator.pop(x); }),
                  ],
                  ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.edit), title: const Text('Rename'), onTap: () async { final n = await askText(x, 'Rename spinner', initial: w.name, ok: 'Save'); if (n != null && n.trim().isNotEmpty) { w.name = n.trim(); CrewStore.i.save(); } }),
                  ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.delete_outline, color: AppColors.danger), title: const Text('Delete spinner'), onTap: () { CrewStore.i.wheels.remove(w); CrewStore.i.save(); Navigator.pop(x); Navigator.pop(context); }),
                ])));
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: CrewStore.i,
      builder: (_, _) {
        final w = _w;
        if (w == null) return Scaffold(appBar: bar('Spinner'), body: const EmptyState('This spinner was deleted'));
        final sl = _slices;
        final live = ac.isAnimating && sl.isNotEmpty ? sl[_sliceAt(angle, sl.length)] : null;
        return Scaffold(
            appBar: bar(w.name, actions: [IconButton(key: const Key('edit_wheel'), tooltip: 'Edit options', icon: const Icon(Icons.edit), onPressed: _edit)]),
            body: ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
              HeroHeader(
                  section: true,
                  eyebrow: w.people ? 'Pick someone' : 'Spinner',
                  title: w.name,
                  subtitle: sl.length < 2 ? 'Add at least two options to spin.' : live != null ? 'Spinning… $live' : result != null ? 'Last spin: $result. Tap the wheel to go again.' : 'Tap the wheel or Spin. ${sl.length} options.',
                  icon: w.people ? Icons.person_search : Icons.donut_large,
                  color: const Color(0xFFFFCA28),
                  quick: [
                    HeroQuick('Edit options', Icons.edit, _edit),
                    if (!w.people) HeroQuick('Takeaway preset', Icons.lunch_dining, () { w.items = [...takeawayPreset]; CrewStore.i.save(); }),
                  ]),
              const SizedBox(height: Space.m),
              Center(
                  child: GestureDetector(
                      key: const Key('wheel'),
                      onTap: _spin,
                      child: SizedBox(
                          width: 320, height: 340,
                          child: Stack(alignment: Alignment.topCenter, children: [
                            Positioned(top: 18, child: SizedBox(width: 310, height: 310, child: CustomPaint(painter: _WheelPainter(sl, angle, ac.isAnimating ? null : (result == null ? null : sl.indexOf(result!)))))),
                            const Positioned(top: 0, child: Icon(Icons.arrow_drop_down, size: 54, color: Colors.white)),
                          ])))),
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.xl * 2),
                  child: PrimaryButton(ac.isAnimating ? 'Spinning…' : 'Spin', icon: Icons.refresh, onPressed: ac.isAnimating || sl.length < 2 ? null : _spin)),
            ]));
      });
}

class _WheelPainter extends CustomPainter {
  final List<String> items;
  final double angle;
  final int? win;
  _WheelPainter(this.items, this.angle, this.win);
  @override
  void paint(Canvas cv, Size s) {
    final c = s.center(Offset.zero), r = s.width / 2;
    final rim = Paint()..color = const Color(0xFF101010);
    cv.drawCircle(c, r, rim);
    final n = items.length;
    if (n == 0) return;
    final seg = 2 * math.pi / n;
    cv.save();
    cv.translate(c.dx, c.dy);
    cv.rotate(angle);
    for (var i = 0; i < n; i++) {
      final start = -math.pi / 2 + i * seg;
      final col = Color(_pal[i % _pal.length]);
      final p = Paint()..color = (win == null || win == i) ? Color.lerp(col, Colors.black, .25)! : Color.lerp(col, Colors.black, .62)!;
      cv.drawArc(Rect.fromCircle(center: Offset.zero, radius: r - 6), start, seg, true, p);
      cv.drawArc(Rect.fromCircle(center: Offset.zero, radius: r - 6), start, seg, true, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = Colors.black54);
      cv.save();
      cv.rotate(start + seg / 2);
      final tp = TextPainter(text: TextSpan(text: items[i], style: TextStyle(color: Colors.white, fontSize: n > 10 ? 11 : 14, fontWeight: FontWeight.w800, shadows: const [Shadow(blurRadius: 3)])), textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…')..layout(maxWidth: r - 50);
      tp.paint(cv, Offset(r - 18 - tp.width, -tp.height / 2));
      cv.restore();
    }
    cv.restore();
    cv.drawCircle(c, r - 3, Paint()..style = PaintingStyle.stroke..strokeWidth = 5..color = const Color(0xFFFFCA28).withValues(alpha: .8));
    cv.drawCircle(c, 26, Paint()..color = const Color(0xFF1E1E1E));
    cv.drawCircle(c, 26, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = const Color(0xFFFFCA28));
  }
  @override
  bool shouldRepaint(_WheelPainter o) => o.angle != angle || o.items != items || o.win != win;
}

// ───────────────────────── games ─────────────────────────
final _rnd = math.Random();

void coinFlip(BuildContext c) {
  HapticFeedback.mediumImpact();
  final heads = _rnd.nextBool();
  showAppSheet(context: c, title: 'Coin flip', builder: (_) => _Reveal(key: const Key('coin_result'), icon: Icons.toll, text: heads ? 'Heads' : 'Tails'));
}

void diceRoll(BuildContext c) {
  HapticFeedback.mediumImpact();
  final a = 1 + _rnd.nextInt(6), b = 1 + _rnd.nextInt(6);
  showAppSheet(context: c, title: 'Two dice', builder: (_) => _Reveal(key: const Key('dice_result'), icon: Icons.casino, text: '$a  +  $b  =  ${a + b}'));
}

class _Reveal extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Reveal({super.key, required this.icon, required this.text});
  @override
  Widget build(BuildContext c) => TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutBack,
      builder: (_, v, _) => Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xl),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Transform.rotate(angle: (1 - v) * math.pi * 4, child: Icon(icon, size: 56, color: AppColors.accent)),
            const SizedBox(height: Space.s),
            Opacity(opacity: v.clamp(0, 1), child: Text(text, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900))),
          ])));
}

/// v2.20: Games moved into the Arcade. Kept so old links still open the right place.
class GamesScreen extends StatelessWidget {
  const GamesScreen({super.key});
  @override
  Widget build(BuildContext c) => const ArcadeScreen();
}

void editGameLink(BuildContext c, GameLink? l) async {
    final s = CrewStore.i;
    final name = await askText(c, l == null ? 'New game link' : 'Edit link', hint: 'Name, e.g. Wordle', initial: l?.name ?? '', ok: 'Next');
    if (name == null || name.trim().isEmpty || !c.mounted) return;
    final url = await askText(c, 'Web address', hint: 'https://…', initial: l?.url ?? 'https://', ok: 'Save');
    if (url == null || !c.mounted) return;
    final u = url.trim().startsWith('http') ? url.trim() : 'https://${url.trim()}';
    if (url.trim().isEmpty || url.trim() == 'https://') {
      if (l != null) { s.links.remove(l); s.save(); }
      return;
    }
    if (l == null) { s.links.add(GameLink(name.trim(), u)); } else { l..name = name.trim()..url = u; }
    s.save();
}

class ReactionScreen extends StatefulWidget {
  const ReactionScreen({super.key});
  @override
  State<ReactionScreen> createState() => _ReactionState();
}

class _ReactionState extends State<ReactionScreen> {
  int phase = 0; // 0 ready, 1 waiting, 2 go, 3 result, 4 too soon
  Timer? t;
  final sw = Stopwatch();
  int ms = 0;
  @override
  void dispose() { t?.cancel(); super.dispose(); }
  void _tap() {
    switch (phase) {
      case 0 || 3 || 4:
        setState(() => phase = 1);
        t = Timer(Duration(milliseconds: 1200 + _rnd.nextInt(2500)), () { if (!mounted) return; HapticFeedback.heavyImpact(); sw..reset()..start(); setState(() => phase = 2); });
      case 1:
        t?.cancel();
        setState(() => phase = 4);
      case 2:
        sw.stop();
        ms = sw.elapsedMilliseconds;
        final s = CrewStore.i;
        if (s.best == 0 || ms < s.best) { s.best = ms; s.save(); }
        if (TeamStore.i.selfId.isNotEmpty) TeamStore.i.addScore(TeamStore.i.selfId, 'reaction', ms); // v2.20
        setState(() => phase = 3);
    }
  }
  @override
  Widget build(BuildContext c) {
    final (col, big, small) = switch (phase) {
      1 => (const Color(0xFF8E2F2F), 'Wait for green…', 'Tap too soon and it does not count'),
      2 => (const Color(0xFF2E7D32), 'TAP!', ''),
      3 => (const Color(0xFF1E3A4A), '$ms ms', CrewStore.i.best == ms ? 'New best! Tap to go again' : 'Best ${CrewStore.i.best} ms · tap to go again'),
      4 => (const Color(0xFF4A3A1E), 'Too soon', 'Tap to try again'),
      _ => (const Color(0xFF1E3A4A), 'Reaction test', 'Tap to start, then tap as soon as the screen turns green'),
    };
    return Scaffold(
        appBar: bar('Reaction test'),
        body: GestureDetector(
            key: const Key('reaction_pad'),
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _tap(),
            child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                color: col,
                alignment: Alignment.center,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(big, style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w900, color: Colors.white)),
                  const SizedBox(height: Space.s),
                  Text(small, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
                ]))));
  }
}


/// v2.33 team badge: the team's initials in a round badge.
/// v2.33.3: Edit team: name and photo. Admin only; everyone else is told who can change it.
/// Hook so tests can supply a photo without the camera.
Future<Uint8List?> Function(ImageSource src) pickTeamPhoto = (src) async {
  try { final x = await ImagePicker().pickImage(source: src, imageQuality: 80, maxWidth: 800); return x == null ? null : await x.readAsBytes(); } catch (_) { return null; }
};

/// Square-crops and shrinks a photo to a small JPEG for the team badge (well under the team log limit).
String teamPhotoB64(Uint8List bytes) {
  final im = img.decodeImage(bytes);
  if (im == null) return '';
  final side = math.min(im.width, im.height);
  final sq = img.copyCrop(im, x: (im.width - side) ~/ 2, y: (im.height - side) ~/ 2, width: side, height: side);
  for (final q in [75, 60, 45]) {
    final b = base64.encode(img.encodeJpg(img.copyResize(sq, width: 192, height: 192), quality: q));
    if (b.length <= 40000) return b;
  }
  return '';
}

Future<void> editTeamPanel(BuildContext c) async {
  final s = TeamStore.i;
  final name = TextEditingController(text: s.teamName);
  var photo = s.teamPhoto;
  await showPanel<void>(context: c, useRootNavigator: true, title: 'Edit team', builder: (d) => StatefulBuilder(builder: (d, set) {
        final tt = Theme.of(d).textTheme;
        if (!s.canManage) {
          final a = s.adminNames;
          return Padding(key: const Key('team_edit_locked'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [TeamBadge(s.teamName, photo: s.teamPhoto, size: 48, dark: true), const SizedBox(width: Space.m), Expanded(child: Text(s.teamName, style: tt.titleMedium))]),
            const SizedBox(height: Space.m),
            Text('Only an admin can change the team name and photo, so everyone sees the same team. ${a.isEmpty ? 'Ask an admin.' : 'Ask ${a.take(3).join(', ')}.'}', style: tt.bodyMedium),
            const SizedBox(height: Space.m),
            FilledButton.tonal(onPressed: () => Navigator.pop(d), child: const Text('OK')),
          ]));
        }
        Future<void> pick(ImageSource src) async {
          final b = await pickTeamPhoto(src);
          if (b == null) return;
          final x = teamPhotoB64(b);
          if (x.isEmpty) { if (d.mounted) snack(d, 'Couldn\'t use that photo'); return; }
          set(() => photo = x);
        }
        return SingleChildScrollView(key: const Key('team_edit_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: TeamBadge(name.text, photo: photo, size: 88, dark: true, key: const Key('team_edit_badge'))),
          const SizedBox(height: Space.s),
          Wrap(alignment: WrapAlignment.center, spacing: Space.s, children: [
            TextButton.icon(key: const Key('team_photo_cam'), icon: const Icon(Icons.photo_camera_outlined, size: 18), label: const Text('Camera'), onPressed: () async { final ph = await takeOnePhoto(c); if (ph?.bytes == null) return; final x = teamPhotoB64(ph!.bytes!); if (x.isEmpty) { if (d.mounted) snack(d, "Couldn't use that photo"); return; } set(() => photo = x); }),
            TextButton.icon(key: const Key('team_photo_gallery'), icon: const Icon(Icons.photo_library_outlined, size: 18), label: const Text('Gallery'), onPressed: () => pick(ImageSource.gallery)),
            if (photo.isNotEmpty) TextButton.icon(key: const Key('team_photo_remove'), icon: const Icon(Icons.hide_image_outlined, size: 18), label: const Text('Use initials'), onPressed: () => set(() => photo = '')),
          ]),
          TextField(key: const Key('team_edit_name'), controller: name, maxLength: 40, decoration: const InputDecoration(labelText: 'Team name'), onChanged: (_) => set(() {})),
          Text(s.upgraded ? 'Everyone in the team gets the new name and photo the next time their phone links over Team Link.' : 'Changes this phone. Turn on team security (Set up Team Link) so the photo reaches everyone.', style: tt.bodySmall),
          const SizedBox(height: Space.m),
          FilledButton.icon(key: const Key('team_edit_save'), icon: const Icon(Icons.check), label: const Text('Save'), onPressed: name.text.trim().isEmpty ? null : () async {
            final ok = await s.editTeam(name: name.text.trim(), photo: photo);
            if (!d.mounted) return;
            Navigator.pop(d);
            if (c.mounted) snack(c, ok ? 'Team updated' : 'Only an admin can change this');
          }),
        ]));
      }));
}

class TeamBadge extends StatelessWidget {
  final String name; final double size;
  /// v2.33.3: base64 JPEG; '' = initials.
  final String photo;
  /// On a light background (panels) rather than the hero.
  final bool dark;
  const TeamBadge(this.name, {super.key, this.size = 56, this.photo = '', this.dark = false});
  @override
  Widget build(BuildContext c) {
    if (photo.isNotEmpty) {
      try {
        return Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: dark ? crewColour : Colors.white54, width: 2), image: DecorationImage(image: MemoryImage(base64.decode(photo)), fit: BoxFit.cover)));
      } catch (_) {}
    }
    if (dark) {
      final w = name.trim().split(RegExp(r"[\s']+")).where((x) => x.isNotEmpty).toList();
      final i = w.isEmpty ? 'T' : (w.length == 1 ? w[0].substring(0, math.min(2, w[0].length)) : '${w[0][0]}${w[1][0]}').toUpperCase();
      return Container(width: size, height: size, alignment: Alignment.center, decoration: const BoxDecoration(shape: BoxShape.circle, color: crewColour), child: Text(i, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: size * .36)));
    }
    final w = name.trim().split(RegExp(r"[\s']+")).where((x) => x.isNotEmpty && x.toLowerCase() != 's').toList();
    final i = w.isEmpty ? 'T' : (w.length == 1 ? w[0].substring(0, math.min(2, w[0].length)) : '${w[0][0]}${w[1][0]}').toUpperCase();
    return Container(width: size, height: size, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .18), border: Border.all(color: Colors.white54, width: 2)),
        child: Text(i, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: size * .36)));
  }
}

/// The shift-end reminder: within an hour after today's (or last night's) shift ends, a prefilled handover.
String? shiftEndText(DateTime now, String name) {
  for (final d in [DateTime(now.year, now.month, now.day), DateTime(now.year, now.month, now.day - 1)]) {
    try { final sp = ShiftStore.i.effective(d)?.span(d); final m = shiftEndPrompt(now, sp?.$2, name: name.split(' ').first); if (m != null) return m; } catch (_) {}
  }
  return null;
}

/// v2.33 Home: a small Crew card. Team, who's nearby, anything waiting for you, and game night. Tap opens Crew.
class HomeCrewCard extends StatelessWidget {
  final VoidCallback onTap;
  const HomeCrewCard({super.key, required this.onTap});
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: Listenable.merge([TeamStore.i, CrewDrop.i, GameNight.i, DolphinNetplay.i, FreeLink.i, crewLinkListenable()]),
      builder: (_, _) {
        final t = TeamStore.i, n = GameNight.i.current, near = CrewScreen.nearby();
        final waiting = CrewDrop.i.pending.length + FileShare.i.transfers.values.where((x) => x.incoming && x.state == TState.offered).length + DolphinNetplay.i.invites.length + FreeLink.i.offers.length;
        final tt = Theme.of(c).textTheme;
        return Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0), child: Material(
            key: const Key('home_crew_card'), color: Theme.of(c).colorScheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(Radii.l),
            child: InkWell(borderRadius: BorderRadius.circular(Radii.l), onTap: onTap, child: Padding(padding: const EdgeInsets.all(Space.m), child: Row(children: [
              Container(width: 40, height: 40, decoration: const BoxDecoration(shape: BoxShape.circle, color: crewColour), child: const Icon(Icons.groups, color: Colors.white)),
              const SizedBox(width: Space.m),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [Flexible(child: Text(t.teamName, style: tt.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis)), const SizedBox(width: Space.s), const CrewLinkDot(key: Key('home_link_dot'))]),
                Text([
                  '${t.active.length} in the team',
                  crewLinkLine(),
                  if (near.isNotEmpty && crewLinkState() != LinkState.connected) '${near.length} nearby',
                  if (waiting > 0) '$waiting waiting for you',
                  if (n != null) 'game night ${whenText(n.at)}',
                ].join(' · '), key: const Key('home_crew_line'), style: tt.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
              ])),
              if (waiting > 0) Badge(label: Text('$waiting'), child: const Icon(Icons.notifications_none)) else const Icon(Icons.chevron_right),
            ])))));
      });
}

/// v2.35.1: spinners delete quietly: long-press › slide-up panel › Delete, with undo.
Future<void> wheelOptions(BuildContext c, Wheel w) async {
  final v = await pickOption(c, w.name, [const Opt('del', 'Delete spinner', Icons.delete_outline, danger: true, key: Key('wheel_del'))]);
  if (v != 'del' || !c.mounted) return;
  final s = CrewStore.i, at = s.wheels.indexOf(w);
  s.wheels.remove(w); await s.save();
  if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('Deleted ${w.name}'), action: SnackBarAction(label: 'Undo', onPressed: () async { s.wheels.insert(at.clamp(0, s.wheels.length), w); await s.save(); })));
}
