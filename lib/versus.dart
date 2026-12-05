// v2.28 Versus: Link up (pick a game from My games; the app picks link cable or two-player netplay) and agreed results.
import 'dart:async';
import 'package:flutter/material.dart';
import 'ds.dart';
import 'emu_cores.dart';
import 'emu_link.dart';
import 'emu_link_screen.dart';
import 'emu_screen.dart' show arcadeColor;
import 'ext_emu.dart';
import 'library.dart';
import 'main.dart';
import 'team.dart';

/// What Link up does with a game, in plain words.
String linkModeOf(GameItem g) {
  if (g.external) return 'Local only · log who won';
  final fam = linkFamily(g.rom!.system);
  return usesCable(fam) ? 'Link cable · trade and battle' : 'Two players · player 1 v player 2';
}

/// Screens that can show a crew mate's result claim / the Who won? after an external game. Newest on top wins.
final _hosts = <State>[];
final _shown = <String>{};

/// Mix into a screen's State: shows result claims from the crew mate and Who won? on return from an external game.
mixin VersusWatch<T extends StatefulWidget> on State<T>, WidgetsBindingObserver {
  void watchStart() { WidgetsBinding.instance.addObserver(this); _hosts.add(this); CableLink.i.addListener(_claims); WidgetsBinding.instance.addPostFrameCallback((_) => _claims()); }
  void watchStop() { WidgetsBinding.instance.removeObserver(this); _hosts.remove(this); CableLink.i.removeListener(_claims); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) { if (state == AppLifecycleState.resumed && versusTop(this)) ExtLauncher.resumed(context); }
  void _claims() => versusClaims(this);
}

/// For screens that can't use the mixin (the game screen).
void versusHostAdd(State s) => _hosts.add(s);
void versusHostRemove(State s) => _hosts.remove(s);
bool versusTop(State s) => _hosts.isNotEmpty && identical(_hosts.last, s) && s.mounted;
void versusClaims(State s) {
  if (!versusTop(s)) return;
  for (final c in [...CableLink.i.claims]) {
    if (_shown.add(c.id)) confirmClaim(s.context, c);
  }
}

/// The other phone said who won: agree or not. Both must agree for it to count.
Future<void> confirmClaim(BuildContext c, ResultClaim cl, {bool demo = false}) async {
  final ts = TeamStore.i;
  final who = cl.winner == ts.selfId ? 'you' : (ts.members[cl.winner]?.name ?? cl.peerName);
  final ok = await showPanel<bool>(context: c, title: 'Who won?', builder: (d) => ListView(key: const Key('claim_panel'), shrinkWrap: true, children: [
        Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: Text('${cl.peerName} says $who won. It only counts if you both agree.')),
        ListTile(key: const Key('claim_yes'), leading: const Icon(Icons.check_circle_outline, color: AppColors.parts), title: const Text('Yes, that\'s right'), onTap: () => Navigator.pop(d, true)),
        ListTile(key: const Key('claim_no'), leading: const Icon(Icons.cancel_outlined), title: const Text('No, that\'s wrong'), subtitle: const Text('Logged as disputed and not counted'), onTap: () => Navigator.pop(d, false)),
      ]));
  if (ok == null) return; // stays pending (not counted)
  if (!demo) await CableLink.i.answer(cl, ok, game: CableLink.i.gameNote);
  if (c.mounted) snack(c, ok ? 'Agreed: win logged' : 'Disputed: not counted');
}

/// Who won? after a linked game (on finish or unlink). The crew mate's phone must agree.
Future<bool> linkedWhoWon(BuildContext c, {required String peer, String game = '', bool demo = false}) async {
  final won = await showPanel<bool>(context: c, title: 'Who won?', builder: (d) => ListView(key: const Key('whowon_linked'), shrinkWrap: true, children: [
        Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xs), child: Text('$peer is asked to agree. If you both agree it goes on the team leaderboard.', style: Theme.of(d).textTheme.bodySmall)),
        ListTile(key: const Key('result_me'), leading: const Icon(Icons.emoji_events, color: AppColors.accent), title: const Text('I won'), onTap: () => Navigator.pop(d, true)),
        ListTile(key: const Key('result_them'), leading: const Icon(Icons.emoji_events_outlined), title: Text('$peer won'), onTap: () => Navigator.pop(d, false)),
        ListTile(key: const Key('result_none'), leading: const Icon(Icons.close), title: const Text('No result'), onTap: () => Navigator.pop(d)),
      ]));
  if (won == null || !c.mounted) return false;
  if (demo) { snack(c, 'Asked $peer to agree'); return true; }
  snack(c, 'Waiting for $peer to agree…');
  CableLink.i.gameNote = game.isEmpty ? 'Link battle' : game;
  final r = await CableLink.i.propose(iWon: won, game: game);
  if (c.mounted) snack(c, r == true ? '$peer agreed: win logged' : r == false ? '$peer disagreed: logged as disputed, not counted' : 'No answer from $peer: not counted');
  return true;
}

class LinkUpScreen extends StatefulWidget {
  final List<GameItem>? demo;
  const LinkUpScreen({super.key, this.demo});
  @override
  State<LinkUpScreen> createState() => _LinkUpState();
}

class _LinkUpState extends State<LinkUpScreen> with WidgetsBindingObserver, VersusWatch {
  @override
  void initState() { super.initState(); watchStart(); }
  @override
  void dispose() { watchStop(); super.dispose(); }

  void _pick(GameItem g) {
    if (g.external) { _local(g); return; }
    final r = g.rom!;
    if (!r.present) { snack(context, 'Add the game again first: only its saves are on this phone'); return; }
    final fam = linkFamily(r.system);
    final core = coreById(r.core);
    if (usesCable(fam) && !(core?.linkCapable ?? false) || !usesCable(fam) && !(core?.netplay ?? false)) { snack(context, 'This game can\'t link up yet'); return; }
    if (widget.demo != null) return;
    go(context, LinkCableScreen(netplay: !usesCable(fam), pick: r));
  }

  Future<void> _local(GameItem g) async {
    final k = g.console;
    final play = await showPanel<bool>(context: context, title: g.name, builder: (d) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
        child: Column(key: const Key('local_only'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${k.name} games play in ${extApp(k.app).name}, so there is no link-up between phones. Play together on this phone (or on a TV), then log who won when you come back. A win logged on one phone is marked unconfirmed.'),
          const SizedBox(height: Space.m),
          FilledButton.icon(key: const Key('local_play'), onPressed: () => Navigator.pop(d, true), icon: const Icon(Icons.play_arrow), label: const Text('Play here')),
        ])));
    if (play == true && mounted && widget.demo == null) await ExtLauncher.play(context, g.ext!);
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: Listenable.merge([ExtStore.i]),
      builder: (_, _) {
        final lib = library(widget.demo);
        final n = lib.fold<int>(0, (a, e) => a + e.$2.length);
        return Scaffold(
            appBar: bar('Link up'),
            body: ListView(key: const Key('linkup_list'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
              HeroHeader(
                  section: true,
                  heroKey: const Key('linkup_hero'),
                  eyebrow: 'Versus · Team Link',
                  title: 'Link up',
                  subtitle: 'Pick a game you both own. Game Boy games use the link cable, other built-in consoles play player 1 v player 2. Only button presses or link signals travel, encrypted.',
                  icon: Icons.link,
                  color: arcadeColor,
                  stats: [HeroStat('your games', value: n), HeroStat('link-up', value: lib.where((e) => !e.$1.external).fold<int>(0, (a, e) => a + e.$2.length)), HeroStat('local only', value: lib.where((e) => e.$1.external).fold<int>(0, (a, e) => a + e.$2.length))]),
              for (final (k, games) in lib) ...[
                Padding(
                    padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.xs),
                    child: Row(children: [
                      Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: Color(k.color).withValues(alpha: .18), borderRadius: BorderRadius.circular(6)),
                          child: Text(k.short, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(k.color), letterSpacing: .5))),
                      const SizedBox(width: Space.s),
                      Text(k.name, style: Theme.of(c).textTheme.titleSmall),
                    ])),
                for (final g in games)
                  ListTile(
                      key: Key('linkup_${g.id}'),
                      leading: Icon(g.external ? Icons.tv : Icons.link, color: Color(k.color)),
                      title: Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(linkModeOf(g)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _pick(g)),
              ],
              if (lib.isEmpty) const Padding(padding: EdgeInsets.all(Space.l), child: Text('No games yet. Add a game you own in Arcade › My games first.')),
            ]));
      });
}
