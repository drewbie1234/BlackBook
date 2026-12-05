// v2.33.1 Crew Link on/off, in plain sight: one button with a status light (off / searching / connected + who) on
// the Crew hero, the Arcade hero and the Home Crew card. The first time, "Set up Crew Link" turns on team security
// (if it isn't yet). Anything that needs Crew Link asks "Turn on Crew Link?" and carries on by itself after.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'crewlink/link.dart';
import 'crewlink/sync.dart' show CrewLinkService;
import 'ds.dart';
import 'team_link.dart' show ensureTeamLink;
import 'emu_link.dart' show CableLink;
import 'team.dart';

/// Bumped whenever the hub is made, started or stopped (the hub itself notifies peers and sessions).
final crewLinkTick = ValueNotifier<int>(0);
enum LinkState { off, searching, connected }

CrewLink? get _hub => CableLink.i.hub;
LinkState crewLinkState() {
  final h = _hub;
  if (h == null || (!h.running && !h.napping)) return LinkState.off;
  return h.sessions.any((s) => s.state == SessionState.open) ? LinkState.connected : LinkState.searching;
}
List<String> crewLinkPeople() => [for (final s in _hub?.sessions ?? const <LinkSession>[]) if (s.state == SessionState.open && s.peerName.isNotEmpty) s.peerName];

/// Listen to this to redraw a status light.
final _listen = _CLListen();
Listenable crewLinkListenable() => _listen;
class _CLListen extends ChangeNotifier {
  CrewLink? _h;
  _CLListen() { crewLinkTick.addListener(_re); CableLink.i.addListener(_re); _attach(); }
  void _attach() { if (_h != _hub) { _h?.removeListener(notifyListeners); _h = _hub; _h?.addListener(notifyListeners); } }
  void _re() { _attach(); notifyListeners(); }
}

Color crewLinkColour(LinkState s) => switch (s) { LinkState.off => const Color(0xFF9E9E9E), LinkState.searching => const Color(0xFFFFB300), LinkState.connected => const Color(0xFF66BB6A) };
String crewLinkLabel() {
  final st = crewLinkState();
  if (st == LinkState.off) return 'Team Link: off';
  if (st == LinkState.searching) return 'Team Link: searching';
  final p = crewLinkPeople();
  return 'Team Link: ${p.isEmpty ? 'connected' : p.length == 1 ? p.first : '${p.first} +${p.length - 1}'}';
}
String crewLinkLine() {
  final st = crewLinkState();
  if (st == LinkState.off) return 'Team Link is off';
  if (st == LinkState.searching) return 'Team Link is on, looking for your team';
  return 'Linked with ${crewLinkPeople().join(', ')}';
}

const _kSetup = 'bb_crewlink_setup_v2331';
/// Test hooks.
Future<CrewLink?> Function(BuildContext c) startHub = ensureTeamLink;
bool Function() hubSupported = () => CrewLinkService.supported;

/// Turn Crew Link on. The first time, a one-time "Set up Crew Link" panel explains it and turns on team security.
Future<bool> turnOnCrewLink(BuildContext c) async {
  if (crewLinkState() != LinkState.off) {
    // The permission check may just have succeeded in the join wizard or the
    // diagnostic screen. Recover missing/failed Nearby without replacing the
    // hub or disconnecting an existing Wi-Fi session.
    await startHub(c);
    return crewLinkState() != LinkState.off;
  }
  final p = await SharedPreferences.getInstance();
  final s = TeamStore.i;
  // v2.35.1: while joining (or in no team) don't make this phone an admin of its own team: that broke joining
  final joining = s.joining != null || s.noTeam;
  if (p.getBool(_kSetup) != true || (!s.upgraded && !joining)) {
    if (!c.mounted) return false;
    final ok = await showPanel<bool>(context: c, useRootNavigator: true, title: 'Set up Team Link', builder: (d) => SingleChildScrollView(key: const Key('cl_setup'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          const Text('Team Link connects your phone straight to your team\'s phones nearby (Bluetooth, Wi-Fi or a hotspot). No internet, no server.'),
          const SizedBox(height: Space.s),
          Text(joining ? 'You are joining a team: the admin\'s phone will add you.' : s.upgraded ? 'Team security is already on.' : 'This also turns on team security: your phone gets its own keys and becomes the team admin. Teammates move over the next time they link with you.', style: Theme.of(d).textTheme.bodySmall),
          const SizedBox(height: Space.xs),
          Text('Turn it off any time with the same Team Link button.', style: Theme.of(d).textTheme.bodySmall),
          const SizedBox(height: Space.m),
          Row(children: [
            Expanded(child: TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Not now'))),
            Expanded(flex: 2, child: FilledButton.icon(key: const Key('cl_setup_go'), onPressed: () => Navigator.pop(d, true), icon: const Icon(Icons.link, size: 18), label: oneLine('Set up and turn on'))),
          ]),
        ])));
    if (ok != true) return false;
    if (!s.upgraded && !joining) { try { await s.upgrade(); } catch (e) { if (c.mounted) snack(c, '$e'); } }
    await p.setBool(_kSetup, true);
  }
  if (!c.mounted) return false;
  if (!hubSupported()) { snack(c, 'Team Link needs the Android app'); return false; }
  await startHub(c);
  crewLinkTick.value++;
  return crewLinkState() != LinkState.off;
}

Future<void> turnOffCrewLink() async { await _hub?.stop(); crewLinkTick.value++; }

/// One tap on the Crew Link button: on if off, off if on (asks first when someone is connected).
Future<void> toggleCrewLink(BuildContext c) async {
  final st = crewLinkState();
  if (st == LinkState.off) { if (await turnOnCrewLink(c) && c.mounted) snack(c, 'Team Link is on'); return; }
  if (st == LinkState.connected && !await _ask(c, 'Turn off Team Link?', 'You\'re linked with ${crewLinkPeople().join(', ')}. Turning it off disconnects them.', 'Turn off')) return;
  await turnOffCrewLink();
  if (c.mounted) snack(c, 'Team Link is off');
}

Future<bool> _ask(BuildContext c, String t, String b, String ok) async => await showPanel<bool>(context: c, useRootNavigator: true, title: t, builder: (d) => SingleChildScrollView(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text(b), const SizedBox(height: Space.m),
      Row(children: [Expanded(child: TextButton(key: const Key('cl_no'), onPressed: () => Navigator.pop(d, false), child: const Text('Not now'))), Expanded(child: FilledButton(key: const Key('cl_yes'), onPressed: () => Navigator.pop(d, true), child: Text(ok)))]),
    ]))) == true;

/// Gate for features that need Crew Link. On → true straight away. Off → "Turn on Crew Link?"; yes turns it on
/// and returns true so the caller carries on with what the user asked for.
Future<bool> needCrewLink(BuildContext c, String what) async {
  if (crewLinkState() != LinkState.off) return true;
  if (!await _ask(c, 'Turn on Team Link?', '$what needs Team Link, which connects you to your team\'s phones nearby. Turn it on now?', 'Turn on')) return false;
  if (!c.mounted) return false;
  return turnOnCrewLink(c);
}

/// The hero pill: label + status light, one tap toggles.
HeroQuick crewLinkQuick(BuildContext c, {Key key = const Key('hq_link')}) => HeroQuick(crewLinkLabel(), crewLinkState() == LinkState.off ? Icons.link_off : Icons.link, () => toggleCrewLink(c), key: key, dot: crewLinkColour(crewLinkState()));

/// A small status light for cards and tiles.
class CrewLinkDot extends StatelessWidget {
  const CrewLinkDot({super.key});
  @override
  Widget build(BuildContext c) => ListenableBuilder(listenable: crewLinkListenable(), builder: (_, _) {
        final col = crewLinkColour(crewLinkState());
        return Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, color: col, boxShadow: [BoxShadow(color: col.withValues(alpha: .6), blurRadius: 4)]));
      });
}
