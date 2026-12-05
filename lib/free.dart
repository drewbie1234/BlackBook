// v2.29 Free to play: one tap says you're up for a game, for a while. Crew phones connected over Crew Link get a
// gentle in-app note with Join; it also travels in your crew profile at the next sync. It switches itself off after
// the time you chose, or when your next shift starts. Only your name, the game you typed and the end time are sent.
import 'dart:typed_data';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'crewlink/link.dart';
import 'ds.dart';
import 'file_share.dart';
import 'crew_drop.dart' show CrewDrop;
import 'game_night.dart' show GameNight;
import 'dolphin_netplay.dart' show DolphinNetplay;
import 'shift.dart';
import 'team.dart';
import 'tournament.dart';

/// Every channel that rides on the shared Crew Link hub besides the cable and duels.
void registerExtraChannels(CrewLink h) { CrewDrop.i.useHub(h); GameNight.i.useHub(h); FreeLink.i.useHub(h); TourneyLink.i.useHub(h); FileShare.i.useHub(h); DolphinNetplay.i.useHub(h); }

/// Next shift start after [now] from the shift pattern (null = no pattern).
DateTime? nextShiftStart(DateTime now) {
  for (var d = 0; d < 3; d++) {
    final day = DateTime(now.year, now.month, now.day + d);
    final sp = ShiftStore.i.effective(day)?.span(day);
    if (sp != null && sp.$1.isAfter(now)) return sp.$1;
  }
  return null;
}

class FreeOffer {
  final String member, name, game;
  final int until;
  final LinkSession? from;
  FreeOffer(this.member, this.name, this.game, this.until, this.from);
}

class FreeLink extends ChangeNotifier implements LinkChannel {
  @override
  Future<void> onBulk(LinkSession s, Uint8List data) async {}
  static final i = FreeLink();
  @override
  String get name => 'free';
  CrewLink? hub;
  final offers = <FreeOffer>[];
  Timer? _off;
  void useHub(CrewLink h) { if (h.channels.containsKey(name)) return; hub = h; h.register(this); }

  /// Until when: the duration, cut short by the next shift start.
  static int untilFor(Duration d, {DateTime? now}) {
    final n = now ?? DateTime.fromMillisecondsSinceEpoch(TeamStore.now());
    final end = n.add(d);
    final sh = nextShiftStart(n);
    return (sh != null && sh.isBefore(end) ? sh : end).millisecondsSinceEpoch;
  }

  Future<void> start({required Duration d, String game = '', required String audience}) async {
    final st = TeamStore.i;
    st.updateMe(freeUntil: untilFor(d), freeGame: game, freeAud: audience);
    _arm();
    await _broadcast();
    notifyListeners();
  }

  Future<void> stop() async {
    _off?.cancel();
    TeamStore.i.updateMe(freeUntil: 0, freeGame: '');
    await _broadcast();
    notifyListeners();
  }

  void _arm() {
    _off?.cancel();
    final left = TeamStore.i.me.freeUntil - TeamStore.now();
    if (left > 0) _off = Timer(Duration(milliseconds: math.min(left, 1 << 31)), stop);
  }

  Map<String, dynamic> _msg() { final m = TeamStore.i.me; return {'u': m.freeUntil, 'g': m.freeGame, 'a': m.freeAud, 'sh': m.shift}; }
  Future<void> _broadcast() async {
    final h = hub; if (h == null) return;
    for (final s in h.sessions.where((s) => s.state == SessionState.open)) { try { await s.send(name, 'free', _msg()); } catch (_) {} }
  }

  @override
  Future<void> onOpen(LinkSession s) async { if (TeamStore.i.me.freeAt(TeamStore.now())) await s.send(name, 'free', _msg()); }

  /// Should this phone hear about it? Audience 'shift' = only people on the same shift.
  static bool forMe(Map body, TeamStore st) => body['a'] != 'shift' || '${body['sh']}' == st.me.shift;

  @override
  Future<void> onMessage(LinkSession s, LinkMessage m) async {
    if (m.type != 'free') return;
    final st = TeamStore.i;
    final until = (m.body['u'] as num? ?? 0).toInt();
    final mem = st.members[s.peerId];
    if (mem != null) { mem.freeUntil = until; mem.freeGame = '${m.body['g'] ?? ''}'; mem.freeAud = m.body['a'] == 'shift' ? 'shift' : 'crew'; st.save(); }
    offers.removeWhere((o) => o.member == s.peerId);
    if (until > TeamStore.now() && forMe(m.body, st)) offers.add(FreeOffer(s.peerId, s.peerName, '${m.body['g'] ?? ''}', until, s));
    notifyListeners();
  }

  void dismiss(FreeOffer o) { offers.remove(o); notifyListeners(); }
}

String hhmm(int ms) { final t = DateTime.fromMillisecondsSinceEpoch(ms); return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}'; }

/// One-tap panel: optional game, how long, and who hears about it (asked each time).
Future<void> freeToPlayPanel(BuildContext c, {Future<void> Function()? ensureHub, bool demo = false}) async {
  final me = TeamStore.i.me;
  if (me.freeAt(TeamStore.now()) && !demo) { await FreeLink.i.stop(); if (c.mounted) snack(c, 'Free to play is off'); return; }
  final game = TextEditingController();
  var dur = 30;
  var aud = 'crew';
  final go = await showPanel<bool>(context: c, title: 'Free to play', builder: (d) => StatefulBuilder(builder: (d, ss) => ListView(key: const Key('free_panel'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        TextField(key: const Key('free_game'), controller: game, decoration: const InputDecoration(labelText: 'Game (optional)', hintText: 'e.g. Make 24, kart racer, pool')),
        const SizedBox(height: Space.m),
        Text('For how long', style: Theme.of(d).textTheme.titleSmall),
        Wrap(spacing: 6, children: [for (final m in [15, 30, 60]) ChoiceChip(key: Key('free_d$m'), label: Text('$m min'), selected: dur == m, onSelected: (_) => ss(() => dur = m))]),
        const SizedBox(height: Space.s),
        Text('Who hears about it', style: Theme.of(d).textTheme.titleSmall),
        Wrap(spacing: 6, children: [
          ChoiceChip(key: const Key('free_crew'), label: const Text('Whole team'), selected: aud == 'crew', onSelected: (_) => ss(() => aud = 'crew')),
        ]),
        const SizedBox(height: Space.s),
        Text('Switches off by itself after that, or when your next shift starts.', style: Theme.of(d).textTheme.bodySmall),
        const SizedBox(height: Space.m),
        FilledButton.icon(key: const Key('free_go'), onPressed: () => Navigator.pop(d, true), icon: const Icon(Icons.sports_esports), label: const Text('I\'m free to play')),
      ])));
  if (go != true || demo) return;
  await ensureHub?.call();
  await FreeLink.i.start(d: Duration(minutes: dur), game: game.text.trim(), audience: aud);
  if (c.mounted) snack(c, 'Free to play until ${hhmm(TeamStore.i.me.freeUntil)}');
}

/// Gentle note at the top of Arcade / Crew: who is free, with Join.
class FreeBanner extends StatelessWidget {
  final void Function(BuildContext c, FreeOffer o) onJoin;
  final List<FreeOffer>? demo;
  const FreeBanner({super.key, required this.onJoin, this.demo});
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: FreeLink.i,
      builder: (_, _) {
        final now = TeamStore.now();
        final list = demo ?? FreeLink.i.offers.where((o) => o.until > now).toList();
        if (list.isEmpty) return const SizedBox.shrink();
        return Column(children: [
          for (final o in list)
            Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0),
                child: Material(
                    key: Key('free_offer_${o.member}'),
                    color: Color.lerp(Theme.of(c).colorScheme.surfaceContainerHigh, AppColors.parts, .12),
                    borderRadius: BorderRadius.circular(Radii.l),
                    child: ListTile(
                        leading: const Icon(Icons.sports_esports, color: AppColors.parts),
                        title: Text('${o.name} is free to play${o.game.isEmpty ? '' : ': ${o.game}'}'),
                        subtitle: Text('Until ${hhmm(o.until)}'),
                        trailing: Wrap(children: [
                          IconButton(tooltip: 'Not now', onPressed: () => FreeLink.i.dismiss(o), icon: const Icon(Icons.close, size: 18)),
                          TextButton(key: Key('free_join_${o.member}'), onPressed: () => onJoin(c, o), child: const Text('Join')),
                        ])))),
        ]);
      });
}
