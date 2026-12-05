// v2.33 Game night lobby (Crew › Play): one game night at a time for the crew: the game, when, who's in and who's
// ready. It travels phone to phone over Crew Link (crew scores and trackers only; no work data). Ends by itself
// 12 hours after the start time.
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'crewlink/link.dart';
import 'ds.dart';
import 'hub.dart' show askText;
import 'team.dart';
import 'whatsapp.dart' show openWhatsApp;

class NightPlayer { final String id, name; bool ready, out; int u; NightPlayer(this.id, this.name, {this.ready = false, this.out = false, required this.u});
  Map toJson() => {'n': name, 'r': ready, if (out) 'x': true, 'u': u};
  static NightPlayer fromJson(String id, Map j) => NightPlayer(id, '${j['n'] ?? 'Crew mate'}', ready: j['r'] == true, out: j['x'] == true, u: (j['u'] as num? ?? 0).toInt()); }

class Night {
  final String id, host, hostName;
  String game; int at, u; bool ended;
  final Map<String, NightPlayer> players;
  Night(this.id, this.host, this.hostName, this.game, this.at, this.u, {this.ended = false, Map<String, NightPlayer>? players}) : players = players ?? {};
  List<NightPlayer> get inNow => players.values.where((p) => !p.out).toList();
  int get readyCount => inNow.where((p) => p.ready).length;
  Map<String, dynamic> toJson() => {'id': id, 'h': host, 'hn': hostName, 'g': game, 'at': at, 'u': u, if (ended) 'e': true, 'p': {for (final p in players.values) p.id: p.toJson()}};
  static Night fromJson(Map j) => Night('${j['id']}', '${j['h']}', '${j['hn'] ?? ''}', '${j['g'] ?? ''}', (j['at'] as num? ?? 0).toInt(), (j['u'] as num? ?? 0).toInt(), ended: j['e'] == true,
      players: {for (final e in ((j['p'] as Map?) ?? const {}).entries) '${e.key}': NightPlayer.fromJson('${e.key}', e.value as Map)});
}

class GameNight extends ChangeNotifier implements LinkChannel {
  static final i = GameNight();
  @override
  String get name => 'gn';
  CrewLink? hub;
  Night? night;
  bool persist = true;
  static const _k = 'bb_game_night_v233';
  void useHub(CrewLink h) { if (h.channels.containsKey(name)) return; hub = h; h.register(this); }
  int get _now => TeamStore.now();
  Night? get current { final n = night; if (n == null || n.ended || _now > n.at + const Duration(hours: 12).inMilliseconds) return null; return n; }
  bool get iAmIn { final n = current; final p = n?.players[TeamStore.i.selfId]; return p != null && !p.out; }

  Future<void> load() async { try { final s = (await SharedPreferences.getInstance()).getString(_k); if (s != null) night = Night.fromJson(jsonDecode(s)); } catch (_) {} notifyListeners(); }
  Future<void> _save() async { if (persist) { try { await (await SharedPreferences.getInstance()).setString(_k, jsonEncode(night?.toJson())); } catch (_) {} } notifyListeners(); await _broadcast(); }

  Future<void> start(String game, DateTime when) async {
    final me = TeamStore.i.me;
    night = Night(TeamStore.i.newId('N'), me.id, me.name, game.trim().isEmpty ? 'Games' : game.trim(), when.millisecondsSinceEpoch, _now, players: {me.id: NightPlayer(me.id, me.name, u: _now)});
    await _save();
  }
  Future<void> _me({bool? ready, bool? out}) async {
    final n = current; if (n == null) return;
    final me = TeamStore.i.me;
    final p = n.players[me.id] ?? NightPlayer(me.id, me.name, u: _now);
    if (ready != null) p.ready = ready; if (out != null) { p.out = out; if (out) p.ready = false; }
    p.u = _now; n.players[me.id] = p; n.u = _now;
    await _save();
  }
  Future<void> join() => _me(out: false);
  Future<void> leave() => _me(out: true);
  Future<void> setReady(bool r) => _me(ready: r, out: false);
  Future<void> setGame(String g) async { final n = current; if (n == null || n.host != TeamStore.i.selfId) return; n..game = g..u = _now; await _save(); }
  Future<void> end() async { final n = current; if (n == null || n.host != TeamStore.i.selfId) return; n..ended = true..u = _now; await _save(); }

  /// Merge: newest night wins; within the same night, each player's newest entry wins.
  void merge(Night x) {
    final n = night;
    if (n == null || n.id != x.id) { if (n == null || x.u > n.u || n.ended) night = x; notifyListeners(); return; }
    if (x.u > n.u) { n..game = x.game..at = x.at..ended = x.ended || n.ended..u = x.u; }
    for (final p in x.players.values) { final m = n.players[p.id]; if (m == null || p.u > m.u) n.players[p.id] = p; }
    notifyListeners();
  }

  Future<void> _broadcast() async {
    final n = night; if (n == null) return;
    for (final s in hub?.sessions ?? const <LinkSession>[]) { if (s.state == SessionState.open) { try { await s.send(name, 'night', n.toJson()); } catch (_) {} } }
  }
  @override
  Future<void> onOpen(LinkSession s) async { final n = current; if (n != null) { try { await s.send(name, 'night', n.toJson()); } catch (_) {} } }
  @override
  Future<void> onMessage(LinkSession s, LinkMessage m) async {
    if (m.type != 'night') return;
    try { merge(Night.fromJson(m.body)); if (persist) { try { await (await SharedPreferences.getInstance()).setString(_k, jsonEncode(night?.toJson())); } catch (_) {} } } catch (_) {}
  }
  @override
  Future<void> onBulk(LinkSession s, Uint8List data) async {}
}

String whenText(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms), n = DateTime.fromMillisecondsSinceEpoch(TeamStore.now());
  final day = d.year == n.year && d.month == n.month && d.day == n.day ? 'Tonight' : d.difference(DateTime(n.year, n.month, n.day)).inDays == 1 ? 'Tomorrow' : '${d.day}/${d.month}';
  return '$day ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

/// Crew › Play › Game night. Start one, or say you're in / ready.
Future<void> gameNightPanel(BuildContext c, {Future<Object?> Function()? ensureHub, VoidCallback? netplay}) async {
  await ensureHub?.call();
  if (!c.mounted) return;
  await showPanel(context: c, title: 'Game night', builder: (d) => ListenableBuilder(listenable: GameNight.i, builder: (d, _) {
        final g = GameNight.i, n = g.current, tt = Theme.of(d).textTheme, me = TeamStore.i.selfId;
        Widget row(String k, IconData i, String t, String s, VoidCallback on) => ListTile(key: Key(k), contentPadding: EdgeInsets.zero, leading: Icon(i, color: AppColors.accent), title: Text(t), subtitle: s.isEmpty ? null : Text(s), onTap: on);
        return SingleChildScrollView(key: const Key('night_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          if (n == null) ...[
            Text('No game night planned. Start one and your linked team see it straight away.', style: tt.bodySmall),
            row('night_start', Icons.celebration, 'Start a game night', 'Pick the game and the time', () async {
              final game = await askText(d, 'What are you playing?', hint: 'e.g. Mario Kart, darts, Melee netplay', ok: 'Next');
              if (game == null || !d.mounted) return;
              final now = DateTime.now();
              final t = await showTimePicker(context: d, initialTime: const TimeOfDay(hour: 19, minute: 30));
              if (t == null) return;
              var at = DateTime(now.year, now.month, now.day, t.hour, t.minute); if (at.isBefore(now.subtract(const Duration(hours: 1)))) at = at.add(const Duration(days: 1));
              await g.start(game, at);
            }),
          ] else ...[
            Text('${n.game} · ${whenText(n.at)}', key: const Key('night_title'), style: tt.titleMedium),
            Text('Hosted by ${n.host == me ? 'you' : n.hostName} · ${n.inNow.length} in · ${n.readyCount} ready', style: tt.bodySmall),
            const SizedBox(height: Space.s),
            for (final p in n.inNow) ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(p.ready ? Icons.check_circle : Icons.schedule, color: p.ready ? AppColors.parts : null), title: Text(p.id == me ? '${p.name} (you)' : p.name), trailing: Text(p.ready ? 'Ready' : 'In')),
            const Divider(),
            if (!g.iAmIn) row('night_join', Icons.how_to_reg, 'I\'m in', '', g.join)
            else ...[
              row('night_ready', n.players[me]!.ready ? Icons.check_circle : Icons.radio_button_unchecked, n.players[me]!.ready ? 'Ready ✓' : 'I\'m ready', 'Tell everyone you\'re set up', () => g.setReady(!n.players[me]!.ready)),
              row('night_leave', Icons.logout, 'I\'m out', '', g.leave),
            ],
            if (netplay != null) row('night_netplay', Icons.wifi_tethering, 'Dolphin netplay', 'Host, send the host code or paste an invite', () { Navigator.pop(d); netplay(); }),
            row('night_wa', Icons.chat, 'Tell the WhatsApp group', 'Opens WhatsApp with it typed; you tap Send', () => openWhatsApp(c, 'Game night: ${n.game}, ${whenText(n.at)}. Say you\'re in on Black Book › Team › Game night.')),
            if (n.host == me) row('night_end', Icons.stop_circle_outlined, 'End game night', '', g.end),
          ],
        ]));
      }));
}
