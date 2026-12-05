// v2.19 – Arcade: library (grouped by system), full-screen player with on-screen controls, pause panel,
// core options and licence notices. Generic over the core registry in emu_cores.dart.
import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'ds.dart';
import 'emu_cores.dart';
import 'emu_store.dart';
import 'game_folders.dart';
import 'dolphin_netplay.dart';
import 'crew_link_switch.dart';
import 'file_share.dart' show TransfersCard, sendSave;
import 'arcade_transfer.dart' show sendArcadePanel;
import 'crew.dart' show CrewStore, CrewTile, ReactionScreen, coinFlip, diceRoll, editGameLink;
import 'hub.dart' show askText, confirm;
import 'main.dart';
import 'duel_screen.dart';
import 'ext_emu.dart';
import 'emu_link.dart';
import 'emu_link_screen.dart';
import 'team.dart' show TeamStore;
import 'library.dart';
import 'players.dart';
import 'versus.dart';
import 'free.dart';
import 'tournament.dart';
import 'controllers.dart';

const arcadeColor = Color(0xFF7E57C2);
const ownGamesNote = 'Use only games you own. Black Book never downloads or supplies games; files you import stay on this phone.';

String _ago(DateTime? t) {
  if (t == null) return 'not played yet';
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'played just now';
  if (d.inHours < 1) return 'played ${d.inMinutes} min ago';
  if (d.inDays < 1) return 'played ${d.inHours} h ago';
  return 'played ${d.inDays} d ago';
}

String _mb(int b) => b >= 1 << 20 ? '${(b / (1 << 20)).toStringAsFixed(b >= 10 << 20 ? 0 : 1)} MB' : '${(b / 1024).ceil()} KB';

Future<void> importRetroGame(BuildContext c) async {
    try {
      final r = await FilePicker.pickFiles(dialogTitle: 'Import a game you own', type: FileType.any);
      if (r.isEmpty) return;
      var n = 0;
      String? err;
      for (final f in r) {
        final bytes = Uint8List.fromList(await f.readAsBytes());
        try { await EmuStore.i.importBytes(f.name, bytes); n++; } catch (e) { err = '$e'; }
      }
      if (c.mounted) snack(c, n > 0 ? 'Added $n game${n == 1 ? '' : 's'}' : (err ?? 'Nothing imported'));
    } catch (e) {
      if (c.mounted) snack(c, 'Could not import: $e');
    }
  }

class ArcadeScreen extends StatefulWidget {
  const ArcadeScreen({super.key, this.initialScroll = 0});
  final double initialScroll;
  static Future<void> importGame(BuildContext c, {Console? only}) => addGame(c, fallback: importRetroGame, only: only);
  @override
  State<ArcadeScreen> createState() => _ArcadeState();
}

/// v2.28 Arcade by intent: Continue + season wins, My games (one library), Versus, Quick games, Game links.
/// v2.30.3: game rows shown per console before 'Show all'.
const kRowsShown = 8;

class _ArcadeState extends State<ArcadeScreen> with WidgetsBindingObserver, VersusWatch {
  final _open = <String>{};
  @override
  void initState() {
    super.initState();
    watchStart();
    ExtLauncher.refresh().then((_) { if (mounted) setState(() {}); });
    TournamentScreen.playHook = (c, t, m) => switch (t.game) {
          'duel' => go(c, const DuelLobby()),
          'link' => go(c, const LinkUpScreen()),
          _ => snack(c, 'Start the game from My games, then come back and say who won'),
        };
  }
  late final _sc = ScrollController(initialScrollOffset: widget.initialScroll);
  @override
  void dispose() { _sc.dispose(); watchStop(); super.dispose(); }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: Listenable.merge([EmuStore.i, CrewStore.i, ExtStore.i, TeamStore.i, FreeLink.i, crewLinkListenable()]),
      builder: (_, _) {
        final cs = CrewStore.i;
        final games = allGames();
                final last = lastPlayed(games);
        const quickCol = Color(0xFF4FC3F7);
        return Scaffold(
            appBar: topBar(c, 'Arcade'),
            body: ListView(key: const Key('arcade_list'), controller: _sc, padding: const EdgeInsets.only(bottom: Space.xl), children: [
              HeroHeader(
                  section: true,
                  heroKey: const Key('arcade_hero'),
                  eyebrow: 'Break room · offline',
                  title: last == null ? 'Arcade' : 'Continue ${last.name}',
                  subtitle: last == null ? 'Add a game you own, play a duel with a team mate, or a quick game. Nothing goes online unless you tap a link.' : '${last.console.name} · ${_ago(last.played)}',
                  icon: Icons.sports_esports,
                  color: arcadeColor,
                  stats: [HeroStat('consoles', value: games.map((g) => g.console.name).toSet().length), HeroStat('my games', value: games.length), HeroStat('best reaction', text: cs.best == 0 ? '–' : '${cs.best} ms')],
                  quick: [
                    if (last != null) HeroQuick('Continue', Icons.play_arrow_rounded, () => playItem(c, last), key: const Key('arcade_continue')),
                    crewLinkQuick(c, key: const Key('arcade_link')), // v2.33.1: link play needs it
                    HeroQuick(TeamStore.i.me.freeAt(TeamStore.now()) ? 'Free till ${hhmm(TeamStore.i.me.freeUntil)}' : 'Free to play', Icons.sports_esports, () => freeToPlayPanel(c, ensureHub: () async { await needCrewLink(c, 'Free to play'); }), key: const Key('arcade_free')),
                    HeroQuick('Add game', Icons.add, () => ArcadeScreen.importGame(c), key: const Key('arcade_import')),
                    HeroQuick('Arcade transfer', Icons.send_to_mobile, () => sendArcadePanel(c), key: const Key('arcade_transfer')),
                    HeroQuick('Controllers', Icons.gamepad, () => showPlayersPanel(c), key: const Key('arcade_players')),
                    HeroQuick('Game folders', Icons.folder_outlined, () => gameFoldersPanel(c, importScanned: importScanned, moveExisting: moveExistingGames, toMove: privateGames().length), key: const Key('arcade_folders')),
                    HeroQuick('Cores & licences', Icons.memory, () => showCores(c), key: const Key('arcade_cores')),
                  ],
                  bottom: Row(key: const Key('arcade_hero_line'), children: [const Icon(Icons.history, size: 16, color: Colors.white70), const SizedBox(width: 6), Expanded(child: Text(last == null ? 'No game played yet' : 'Last played: ${last.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12.5, fontWeight: FontWeight.w600)))])),
              const FreeBanner(onJoin: joinFree),
              const TransfersCard(all: false),
              const NetplayBanner(),
              ListenableBuilder(listenable: GameFolders.i, builder: (_, _) => GameFolders.i.ready || !onAndroid ? const SizedBox.shrink() : Padding(
                  padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0),
                  child: CrewTile(Icons.folder_outlined, 'Set up your BlackBook folder', 'Keeps your games where you and other emulators can see them', arcadeColor, () => gameFoldersPanel(c, importScanned: importScanned, moveExisting: moveExistingGames, toMove: privateGames().length), key: const Key('folders_nudge')))),
              _sec(c, 'My games', trailing: TextButton.icon(key: const Key('mygames_add'), onPressed: () => ArcadeScreen.importGame(c), icon: const Icon(Icons.add, size: 18), label: const Text('Add game'))),
              Padding(
                  padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xs),
                  child: Row(key: const Key('own_note'), children: [
                    Icon(Icons.info_outline, size: 16, color: Theme.of(c).colorScheme.onSurfaceVariant),
                    const SizedBox(width: Space.s),
                    Expanded(child: Text(ownGamesNote, style: Theme.of(c).textTheme.bodySmall)),
                  ])),
              for (final (k, items) in platforms(games)) ...[
                _pad(PlatformTile(k, items.length, games: [
                  // v2.30.3: a long console shows its first rows; the rest are only built when asked for
                  for (final x in _open.contains(k.id) ? items : items.take(kRowsShown)) _GameRow(x),
                  if (items.length > kRowsShown) Align(alignment: Alignment.centerLeft, child: TextButton(key: Key('more_${k.id}'), onPressed: () => setState(() => _open.contains(k.id) ? _open.remove(k.id) : _open.add(k.id)), child: Text(_open.contains(k.id) ? 'Show fewer' : 'Show all ${items.length}'))),
                ], onAdd: () => ArcadeScreen.importGame(c, only: k), onSettings: () => consoleSettings(c, k, about: PlatformTile.about(c, k), coreInfo: (x) => Column(children: [CoreNotice(x), if (x.bios != null) BiosSlot(x.bios!)]), options: (x) => coreOptions(c, x, live: false)))),
              ],
              _sec(c, 'Versus'),
              _pad(CrewTile(Icons.sports_kabaddi, 'Duels', 'Reaction, quiz, Make 24, steady hand, torque, artillery · built in', arcadeColor, () => go(c, const DuelLobby()), key: const Key('game_duels'))),
              _pad(CrewTile(Icons.link, 'Link up', 'Pick a game from My games: link cable or player 1 v player 2, picked for you', arcadeColor, () => go(c, const LinkUpScreen()), key: const Key('game_linkup'))),
              _pad(CrewTile(Icons.account_tree, 'Tournaments', () { final n = Tourneys().all.where((t) => !t.done).length; return n == 0 ? 'Knockout, double knockout, league, round robin' : '$n on now'; }(), arcadeColor, () => go(c, const TournamentsScreen()), key: const Key('game_tourneys'))),
              _sec(c, 'Quick games'),
              _pad(CrewTile(Icons.bolt, 'Reaction test', cs.best == 0 ? 'Tap when it turns green' : 'Your best: ${cs.best} ms · on the team leaderboard', quickCol, () => go(c, const ReactionScreen()), key: const Key('game_reaction'))),
              _pad(Row(children: [
                Expanded(child: CrewTile(Icons.casino, 'Dice', 'Two dice', quickCol, () => diceRoll(c), key: const Key('game_dice'))),
                const SizedBox(width: Space.s),
                Expanded(child: CrewTile(Icons.toll, 'Coin flip', 'Heads or tails', quickCol, () => coinFlip(c), key: const Key('game_coin'))),
              ])),
              _sec(c, 'Game links', trailing: TextButton.icon(key: const Key('add_link'), onPressed: () => editGameLink(c, null), icon: const Icon(Icons.add, size: 18), label: const Text('New'))),
              for (final l in cs.links)
                _pad(Material(
                    color: Theme.of(c).colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(Radii.l),
                    child: ListTile(
                        leading: const Icon(Icons.open_in_new, color: quickCol),
                        title: Text(l.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(l.url, maxLines: 1, overflow: TextOverflow.ellipsis),
                        trailing: IconButton(tooltip: 'Edit', icon: const Icon(Icons.more_horiz), onPressed: () => editGameLink(c, l)),
                        onTap: () => openUrl(l.url)))),
              if (cs.links.isEmpty) const Padding(padding: EdgeInsets.all(Space.l), child: Text('No links yet')),
            ]));
      });

  static Widget _pad(Widget w) => Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: w);
  static Widget _sec(BuildContext c, String t, {Widget? trailing}) => Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.s, Space.xs),
      child: SizedBox(height: 36, child: Row(children: [Expanded(child: Text(t.toUpperCase(), style: AppText.section)), ?trailing])));
}

/// Join a crew mate who is free to play: straight into the duel lobby on the same connection.
Future<void> joinFree(BuildContext c, FreeOffer o) async {
  FreeLink.i.dismiss(o);
  if (await needCrewLink(c, 'Joining a game') && c.mounted) go(c, const DuelLobby());
}

/// Tap = play, wherever the game runs (built in, or in Dolphin / NetherSX2).
Future<void> playItem(BuildContext c, GameItem g) async {
  if (g.external) { await ExtLauncher.play(c, g.ext!); return; }
  if (g.rom!.present) { await play(c, g.rom!); } else { await ArcadeScreen.importGame(c); }
}

class _GameRow extends StatelessWidget {
  final GameItem g;
  const _GameRow(this.g);
  @override
  Widget build(BuildContext c) {
    final k = g.console;
    final col = Color(k.color);
    final r = g.rom;
    final sub = r != null
        ? (r.present ? '${systemById(r.system)?.short ?? k.short} · ${_mb(r.bytes)} · ${_ago(r.played)}' : 'Needs the game file: ask for it again or add it')
        : '${extApp(g.ext!.app).name}${ExtLauncher.pkgFor(extApp(g.ext!.app)) == null && !ExtLauncher.demo ? ' (not installed)' : ''} · ${g.ext!.size > 0 ? '${_mb(g.ext!.size)} · ' : ''}${_ago(g.played)}';
    return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Material(
            color: col.withValues(alpha: .07),
            borderRadius: BorderRadius.circular(Radii.m),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
                key: Key('rom_${g.id}'),
                onTap: () => playItem(c, g),
                onLongPress: () => _menu(c),
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(Space.s, 4, 4, 4),
                    child: Row(children: [
                      Container(width: 32, height: 32, decoration: BoxDecoration(color: col.withValues(alpha: .16), borderRadius: BorderRadius.circular(8)),
                          child: Icon(Icons.videogame_asset, color: col, size: 18)),
                      const SizedBox(width: Space.s),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(c).textTheme.bodySmall),
                      ])),
                      IconButton(tooltip: 'More', visualDensity: VisualDensity.compact, onPressed: () => _menu(c), icon: const Icon(Icons.more_vert, size: 20)),
                      IconButton(key: Key('play_${g.id}'), tooltip: g.present ? 'Play' : 'Add again', visualDensity: VisualDensity.compact, onPressed: () => playItem(c, g), icon: Icon(g.present ? Icons.play_arrow_rounded : Icons.file_open, color: col)),
                    ])))));
  }

  void _menu(BuildContext c) => showPanel(
      context: c,
      title: g.name,
      builder: (d) => ListView(shrinkWrap: true, children: [
            ListTile(leading: const Icon(Icons.play_arrow), title: const Text('Play'), enabled: g.present, onTap: () { Navigator.pop(d); playItem(c, g); }),
            if (g.ext != null && g.ext!.app == 'dolphin') ListTile(key: const Key('netplay_challenge'), leading: const Icon(Icons.wifi_tethering), title: const Text('Host Dolphin netplay'), subtitle: const Text('Same Wi-Fi or over the internet; Black Book fills in Dolphin'), onTap: () async { Navigator.pop(d); if (c.mounted) await hostNetplay(c, g.ext!); }),
            if (g.rom != null && g.present) ListTile(key: const Key('send_save'), leading: const Icon(Icons.save_alt), title: const Text('Send save to a team mate'), subtitle: const Text('Save file or save state only, over Team Link'), onTap: () async { Navigator.pop(d); if (c.mounted) await sendSave(c, g.rom!); }),
            if (g.rom != null) ListTile(leading: const Icon(Icons.edit), title: const Text('Rename'), onTap: () async {
              Navigator.pop(d);
              final n = await askText(c, 'Rename game', initial: g.rom!.name, ok: 'Save');
              if (n != null && n.trim().isNotEmpty) { g.rom!.name = n.trim(); await EmuStore.i.save(); }
            }),
            if (g.ext != null) ListTile(leading: const Icon(Icons.emoji_events_outlined), title: const Text('Log who won'), onTap: () { Navigator.pop(d); whoWonLocal(c, g.name, note: '${g.console.name}: ${g.name}'); }),
            ListTile(leading: const Icon(Icons.delete_outline, color: AppColors.danger), title: const Text('Remove from library'),
                subtitle: Text(g.rom != null ? 'Keeps its saves, so adding it again picks up where you left off' : 'Only the link is removed. The game file stays where it is.'),
                onTap: () async {
                  Navigator.pop(d);
                  if (!await confirm(c, 'Remove ${g.name}?', g.rom != null ? 'The game file is deleted from this phone. Saves are kept.' : 'Only the link is removed.', 'Remove')) return;
                  if (g.rom != null) { await EmuStore.i.remove(g.rom!); } else {
                    ExtStore.i.games.remove(g.ext);
                    if (g.ext!.uri.isNotEmpty && onAndroid) { try { await ExtHost.forget(g.ext!.uri); } catch (_) {} }
                    await ExtStore.i.save();
                  }
                }),
          ]));
}

Future<void> play(BuildContext c, Rom r) => Navigator.of(c, rootNavigator: true).push(MaterialPageRoute(builder: (_) => PlayScreen(rom: r), fullscreenDialog: true));

void showCores(BuildContext c) => showPanel(
    context: c,
    title: 'Cores & licences',
    size: PanelSize.half,
    builder: (d) => ListView(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
          for (final k in kCores) ...[CoreNotice(k), if (k.bios != null) BiosSlot(k.bios!)],
        ]));

/// v2.23 BIOS import slot. The user picks a BIOS file they dumped from their own console; it is checked for size
/// and copied into the core's system folder. Nothing is downloaded, bundled or shared.
class BiosSlot extends StatefulWidget {
  final BiosSpec bios;
  final List<String>? demo;
  const BiosSlot(this.bios, {super.key, this.demo});
  @override
  State<BiosSlot> createState() => _BiosSlotState();
}

class _BiosSlotState extends State<BiosSlot> {
  List<String> files = [];
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final f = widget.demo ?? await EmuStore.i.biosFiles(widget.bios);
    if (mounted) setState(() => files = f);
  }
  Future<void> _import() async {
    try {
      final r = await FilePicker.pickFiles(dialogTitle: 'Pick your own PlayStation BIOS file', type: FileType.any);
      if (r.isEmpty) return;
      final n = await EmuStore.i.importBios(widget.bios, r.first.name, Uint8List.fromList(await r.first.readAsBytes()));
      // v2.29.4: a copy goes in BlackBook/BIOS/PS1 too (the core reads its own copy in app storage)
      final shared = !GameFolders.i.ready || await GameFolders.i.treeState() != 'ok' ? null : await GameFolders.i.copyIn('${await EmuStore.i.sysDir()}/$n', '$kBiosDir/PS1', n).catchError((_) => null);
      if (mounted) snack(context, shared != null ? 'BIOS added: $n (also in BlackBook/BIOS/PS1)' : 'BIOS added: $n');
    } catch (e) { if (mounted) snack(context, '$e'); }
    await _load();
  }
  @override
  Widget build(BuildContext c) => Card(
      key: const Key('bios_slot'),
      margin: const EdgeInsets.only(bottom: Space.m),
      child: Padding(padding: const EdgeInsets.all(Space.m), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.memory, size: 18), const SizedBox(width: Space.s),
          Expanded(child: Text('PlayStation BIOS', style: Theme.of(c).textTheme.titleSmall)),
          TextButton(key: const Key('bios_import'), onPressed: widget.demo != null ? () {} : _import, child: const Text('Import')),
        ]),
        Text(files.isEmpty
            ? 'None: using the built-in replacement. Most games run; a BIOS from your own console (e.g. ${widget.bios.knownNames.take(2).join(' or ')}, 512 KB) improves compatibility.'
            : 'Using your BIOS: ${files.join(', ')}. Restart the game after changing it.', style: Theme.of(c).textTheme.bodySmall),
        for (final f in files)
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: widget.demo != null ? () {} : () async { await EmuStore.i.removeBios(f); await _load(); }, icon: const Icon(Icons.delete_outline, size: 16), label: Text('Remove $f'))),
        Text('Black Book never downloads or supplies a BIOS.', style: Theme.of(c).textTheme.bodySmall),
      ])));
}

class CoreNotice extends StatelessWidget {
  final EmuCore core;
  const CoreNotice(this.core, {super.key});
  @override
  Widget build(BuildContext c) => Padding(
      padding: const EdgeInsets.only(bottom: Space.m),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${core.name} ${core.version}', style: Theme.of(c).textTheme.titleSmall),
        Text('${core.licence} · ${core.systems.map((s) => s.short).join(', ')}', style: Theme.of(c).textTheme.bodySmall),
        const SizedBox(height: 4),
        Text(core.notice, style: Theme.of(c).textTheme.bodySmall),
        Text('Source: ${core.sourceUrl}', style: Theme.of(c).textTheme.bodySmall),
      ]));
}

void controlSettings(BuildContext c) => showPanel(
    context: c,
    title: 'Controls',
    builder: (d) => StatefulBuilder(builder: (d, set) {
          final s = EmuStore.i;
          return ListView(shrinkWrap: true, children: [
            SwitchListTile(title: const Text('On-screen controls'), subtitle: const Text('Hide them when a controller is connected'), value: s.showControls, onChanged: (v) { set(() => s.showControls = v); s.save(); }),
            SwitchListTile(title: const Text('Haptics'), subtitle: const Text('A light tick on every button press'), value: s.haptics, onChanged: (v) { set(() => s.haptics = v); s.save(); }),
            ListTile(title: const Text('Button opacity'), subtitle: Slider(value: s.controlsOpacity, min: .2, max: 1, onChanged: (v) => set(() => s.controlsOpacity = v), onChangeEnd: (_) => s.save())),
            const ListTile(dense: true, leading: Icon(Icons.sports_esports), title: Text('Bluetooth and USB controllers work automatically. Keyboard: arrows, Z = B, X = A, A/S = L/R, Enter = Start.')),
          ]);
        }));

// ───────────────────────── player ─────────────────────────
class PlayScreen extends StatefulWidget {
  final Rom rom;
  /// Screenshot / test mode: show this frame instead of the native texture and never touch the host.
  final ImageProvider? demoFrame;
  final bool demoPaused;
  /// Screenshot mode: show the link-cable chip as if linked with this crew mate.
  final String? demoLinked;
  const PlayScreen({super.key, required this.rom, this.demoFrame, this.demoPaused = false, this.demoLinked});
  @override
  State<PlayScreen> createState() => PlayScreenState();
}

class PlayScreenState extends State<PlayScreen> with WidgetsBindingObserver {
  bool away = false; // v2.30.3: app in the background
  int? texture;
  double aspect = 3 / 2;
  String? error;
  bool fast = false, paused = false, twoPlayers = false;
  final touch = <int>{};   // on-screen buttons held
  final keys = <int>{};    // controller / keyboard held
  int sent = -1;
  Timer? autosave;
  final focus = FocusNode();
  late final EmuCore core = coreById(widget.rom.core) ?? mgbaCore;
  late final EmuSystem sys = systemById(widget.rom.system) ?? sysGba;
  bool get demo => widget.demoFrame != null;
  Timer? linkPoll;
  CableLink get cable => CableLink.i;
  bool get linked => widget.demoLinked != null || cable.linked;
  void _cableChanged() { if (mounted) setState(() {}); if (cable.linked && fast) setFast(false); versusClaims(this); }
  /// v2.28 controllers connected: on-screen buttons hide (TV-friendly).
  bool pads = false;
  /// v2.31 controller events while playing: disconnect pause, reconnect, press to join, Start+Select, low battery.
  StreamSubscription? padSub;
  Timer? batteryPoll;
  late final session = PadSession(maxLocalPlayers(core));
  bool waitingPad = false;
  String? note;

  Future<void> _padEvent((String, Map) e) async {
    final r = session.on(e.$1, e.$2);
    if (r == null || !mounted) return;
    switch (r.$1) {
      case 'pause':
        if (paused) { snack(context, '${r.$2} (Player ${r.$3 + 1}) disconnected.'); return; }
        waitingPad = true;
        await pauseMenu(note: '${r.$2} (Player ${r.$3 + 1}) disconnected. Turn it back on or plug it in: it comes back as Player ${r.$3 + 1}.');
      case 'back':
        await Players.i.apply(core); await Controllers.i.push(sys.id, join: true);
        if (!mounted) return;
        snack(context, '${r.$2} is back as Player ${r.$3 + 1}');
        if (waitingPad && paused) { waitingPad = false; Navigator.of(context).maybePop(); }
      case 'join':
        await Players.i.apply(core); await Controllers.i.push(sys.id, join: true);
        if (mounted) snack(context, '${r.$2} joined as Player ${r.$3 + 1}');
      case 'full':
        snack(context, 'All ${maxLocalPlayers(core)} player${maxLocalPlayers(core) == 1 ? '' : 's'} are taken. Change players in the pause menu.');
      case 'menu':
        await pauseMenu();
    }
  }

  @override
  void initState() {
    super.initState();
    aspect = sys.aspect;
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    cable.addListener(_cableChanged);
    versusHostAdd(this);
    Players.i.refresh().then((p) { if (mounted) setState(() => pads = p.isNotEmpty); });
    linkPoll = Timer.periodic(const Duration(seconds: 1), (_) async { if (!demo && cable.busy) { await cable.poll(); if (mounted) setState(() {}); } });
    if (demo) {
      if (widget.demoPaused) WidgetsBinding.instance.addPostFrameCallback((_) => pauseMenu());
    } else {
      _start();
    }
  }

  Future<void> _start() async {
    final s = EmuStore.i, r = widget.rom;
    try {
      if (await EmuHost.loadCore(core.id) == null) throw 'This game system is not installed on this phone';
      await Players.i.refresh();
      for (final e in {...core.defaults, ...?s.options[core.id], ...core.fixed, ...Players.i.startOptions(core)}.entries) { await EmuHost.setOption(e.key, e.value); }
      if (core.portDevice != 1) { for (var port = 0; port < 2; port++) { await EmuHost.portDevice(port, core.portDevice); } }
      await ensureGameFile(s, r);
      final av = await EmuHost.start(rom: await s.playPath(r, (u) async => (await ExtHost.ch.invokeMethod<String>('fdPath', {'uri': u}))!), sys: await s.sysDir(), saveDir: (await s.dir('saves')).path, sram: await s.sramPath(r));
      if (av == null) throw 'Could not start this game';
      r.played = DateTime.now();
      unawaited(s.save());
      autosave = Timer.periodic(const Duration(seconds: 30), (_) { if (!paused && !away) EmuHost.saveSram(); }); // v2.30.3: not while paused or away (saved on pause)
      await Players.i.apply(core); // v2.28 players 2-4 on their own controllers
      await Controllers.i.refresh(); await Controllers.i.push(sys.id, join: true); // v2.31 profiles, keyboard player, press to join
      EmuHost.listenPads();
      padSub = EmuHost.padEvents.stream.listen(_padEvent);
      batteryPoll = Timer.periodic(const Duration(minutes: 1), (_) async {
        if (paused || away) return;
        for (final n in session.lowOnes(await EmuHost.padBattery())) { if (mounted) snack(context, '$n is low on battery. Charge it soon.'); }
      });
      unawaited(cable.gameStarted(true)); // attaches the link cable if a crew mate is waiting
      if (mounted) setState(() { texture = av['texture']; aspect = ((av['aspect'] as num?)?.toDouble() ?? sys.aspect).clamp(.5, 3); });
    } catch (e) {
      if (mounted) setState(() => error = playErrorText(e));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (demo) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive || state == AppLifecycleState.hidden) { if (!away) EmuHost.saveSram(); away = true; if (!paused) EmuHost.pause(true); }
    if (state == AppLifecycleState.resumed) { away = false; if (!paused) EmuHost.pause(false); }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    autosave?.cancel();
    linkPoll?.cancel();
    padSub?.cancel(); batteryPoll?.cancel();
    cable.removeListener(_cableChanged);
    versusHostRemove(this);
    if (!demo) { unawaited(cable.gameStarted(false)); }
    if (!demo) EmuHost.stop().then((_) => ExtHost.ch.invokeMethod('closeFds')).catchError((_) {}); // native side writes the battery save before unloading
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    focus.dispose();
    super.dispose();
  }

  void _send() {
    final m = maskOf({...touch, ...keys});
    if (m == sent) return;
    sent = m;
    if (!demo) EmuHost.input(m);
  }

  void press(int id, bool down) {
    final had = touch.contains(id);
    if (down) { touch.add(id); } else { touch.remove(id); }
    if (down && !had && EmuStore.i.haptics) HapticFeedback.selectionClick();
    _send();
    setState(() {});
  }

  /// v2.23 on-screen analogue stick: x, y in -1..1.
  void stick(double x, double y) {
    int b(double v) => ((v.clamp(-1.0, 1.0) * 127).round() + 128).clamp(0, 255);
    if (!demo) EmuHost.analog(b(x) | b(y) << 8 | 128 << 16 | 128 << 24);
  }

  /// D-pad: replaces all four directions at once (so sliding a thumb works).
  void dpad(Set<int> dirs) {
    final before = touch.where((d) => d >= Pad.up && d <= Pad.right).toSet();
    if (setEquals(before, dirs)) return;
    touch.removeAll([Pad.up, Pad.down, Pad.left, Pad.right]);
    touch.addAll(dirs);
    if (dirs.difference(before).isNotEmpty && EmuStore.i.haptics) HapticFeedback.selectionClick();
    _send();
    setState(() {});
  }

  KeyEventResult onKey(FocusNode n, KeyEvent e) {
    if (e.logicalKey == LogicalKeyboardKey.gameButtonMode || e.logicalKey == LogicalKeyboardKey.escape) {
      if (e is KeyDownEvent) pauseMenu();
      return KeyEventResult.handled;
    }
    final id = padKeys[e.logicalKey];
    if (id == null) return KeyEventResult.ignored;
    if (e is KeyDownEvent || e is KeyRepeatEvent) { keys.add(id); } else if (e is KeyUpEvent) { keys.remove(id); }
    _send();
    return KeyEventResult.handled;
  }

  Future<void> setTwoPlayers(bool v) async {
    setState(() => twoPlayers = v);
    if (!demo) await EmuHost.twoPlayers(v);
  }

  Future<void> setFast(bool v) async {
    setState(() => fast = v);
    if (!demo) await EmuHost.speed(v ? 4 : 1);
  }

  Future<void> pauseMenu({String? note}) async {
    if (paused) return;
    this.note = note;
    setState(() => paused = true);
    if (!demo) { await EmuHost.pause(true); await EmuHost.saveSram(); }
    if (!mounted) return;
    final quit = await showPanel<Object>(context: context, title: widget.rom.name, builder: (d) => _PausePanel(this));
    if (!mounted) return;
    note = null;
    if (quit == true) {
      // v2.28 Who won? on finish: linked = the crew mate must agree; local players = pick from the controllers' crew members
      if (linked) { await linkedWhoWon(context, peer: widget.demoLinked ?? cable.peerName, game: widget.rom.name, demo: demo); }
      else if (Players.i.activePlayers(core) >= 2 || twoPlayers) { await whoWonLocal(context, widget.rom.name, demo: demo); }
      if (mounted) Navigator.pop(context);
      return;
    }
    if (quit == 'link') { await Navigator.push(context, MaterialPageRoute(builder: (_) => LinkCableScreen(hostRom: widget.rom, netplay: core.netplay))); if (!mounted) return; }
    setState(() => paused = false);
    if (!demo) await EmuHost.pause(false);
  }

  Future<String> stateMsg(int slot, bool save) async {
    if (demo) return save ? 'Saved to slot $slot' : 'Loaded slot $slot';
    final p = await EmuStore.i.statePath(widget.rom, slot);
    final r = save ? await EmuHost.saveState(p) : await EmuHost.loadState(p);
    return r == 0 ? (save ? 'Saved to slot $slot' : 'Loaded slot $slot') : (save ? 'Could not save state' : 'Slot $slot is empty');
  }

  Widget screen() {
    final img = demo
        ? Image(image: widget.demoFrame!, fit: BoxFit.fill, filterQuality: FilterQuality.none)
        : texture == null
            ? Center(child: error == null ? const CircularProgressIndicator() : Padding(padding: const EdgeInsets.all(Space.l), child: Text(error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70))))
            : Texture(textureId: texture!, filterQuality: FilterQuality.none);
    return Center(child: AspectRatio(key: const Key('emu_screen'), aspectRatio: aspect, child: ColoredBox(color: Colors.black, child: img)));
  }

  @override
  Widget build(BuildContext c) {
    final land = MediaQuery.of(c).orientation == Orientation.landscape;
    final show = EmuStore.i.showControls && !pads && Controllers.i.touchPlayer >= 0;
    final pad = PadOverlay(layout: sys.layout, held: touch, press: press, dpad: dpad, stick: stick, opacity: EmuStore.i.controlsOpacity, landscape: land, color: Color(sys.color));
    final top = SafeArea(
        bottom: false,
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.s),
            child: Row(children: [
              _TopBtn(Icons.menu, 'Pause menu', pauseMenu, key: const Key('emu_menu')),
              Expanded(child: Center(child: (linked || cable.busy) ? _LinkChip(widget.demoLinked != null ? '${core.netplay ? 'Player ${cable.role + 1} · ' : 'Linked · '}${widget.demoLinked} · 28 ms' : cable.health(), ok: linked && (widget.demoLinked != null || cable.lastStats[4] < 3000)) : const SizedBox())),
              if (!linked) _TopBtn(Icons.fast_forward, fast ? 'Normal speed' : 'Fast-forward', () => setFast(!fast), on: fast, key: const Key('emu_ff')) else const SizedBox(width: 48),
            ])));
    return PopScope(
        canPop: false,
        onPopInvokedWithResult: (did, _) { if (!did) pauseMenu(); },
        child: Focus(
            focusNode: focus,
            autofocus: true,
            onKeyEvent: onKey,
            child: Scaffold(
                backgroundColor: const Color(0xFF0B0B0D),
                body: land
                    ? Stack(children: [Positioned.fill(child: screen()), if (show) Positioned.fill(child: pad), Positioned(top: 0, left: 0, right: 0, child: top)])
                    : Column(children: [
                        top,
                        Padding(padding: const EdgeInsets.symmetric(horizontal: Space.s), child: screen()),
                        Expanded(child: show ? pad : const Center(child: Text('Controller mode', style: TextStyle(color: Colors.white38)))),
                      ]))));
  }
}

class _LinkChip extends StatelessWidget {
  final String text;
  final bool ok;
  const _LinkChip(this.text, {this.ok = true});
  @override
  Widget build(BuildContext c) => Container(
      key: const Key('link_chip'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: (ok ? arcadeColor : AppColors.accent).withValues(alpha: .22), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(ok ? Icons.cable : Icons.hourglass_top, size: 15, color: ok ? const Color(0xFFB39DDB) : AppColors.accent),
        const SizedBox(width: 6),
        Flexible(child: Text(text, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600))),
      ]));
}

class _TopBtn extends StatelessWidget {
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  final bool on;
  const _TopBtn(this.icon, this.tip, this.onTap, {super.key, this.on = false});
  @override
  Widget build(BuildContext c) => IconButton(
      tooltip: tip,
      onPressed: onTap,
      style: IconButton.styleFrom(backgroundColor: on ? AppColors.accent.withValues(alpha: .28) : Colors.white.withValues(alpha: .06)),
      icon: Icon(icon, color: on ? AppColors.accent : Colors.white70));
}

class _PausePanel extends StatefulWidget {
  final PlayScreenState p;
  const _PausePanel(this.p);
  @override
  State<_PausePanel> createState() => _PausePanelState();
}

class _PausePanelState extends State<_PausePanel> {
  final times = <int, DateTime?>{};
  @override
  void initState() {
    super.initState();
    _times();
  }

  Future<void> _times() async {
    if (widget.p.demo) { times[1] = DateTime.now().subtract(const Duration(minutes: 12)); }
    else { for (var s = 1; s <= 3; s++) { times[s] = await EmuStore.i.slotTime(widget.p.widget.rom, s); } }
    if (mounted) setState(() {});
  }

  String _t(DateTime? t) => t == null ? 'empty' : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext c) {
    final p = widget.p;
    final cs = Theme.of(c).colorScheme;
    Widget slot(int s) => Expanded(
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Material(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(Radii.m),
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, Space.s, 4, 2),
                    child: Column(children: [
                      Text('Slot $s', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(_t(times[s]), key: Key('slot_time_$s'), style: Theme.of(c).textTheme.bodySmall),
                      const SizedBox(height: 4),
                      Row(children: [
                        Expanded(child: TextButton(key: Key('save_slot_$s'), style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: EdgeInsets.zero, minimumSize: const Size(0, 36), tapTargetSize: MaterialTapTargetSize.shrinkWrap), onPressed: () async {
                          final m = await p.stateMsg(s, true);
                          if (c.mounted) { snack(c, m); Navigator.pop(c); }
                        }, child: const Text('Save'))),
                        Expanded(child: TextButton(key: Key('load_slot_$s'), style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: EdgeInsets.zero, minimumSize: const Size(0, 36), tapTargetSize: MaterialTapTargetSize.shrinkWrap), onPressed: times[s] == null ? null : () async {
                          final m = await p.stateMsg(s, false);
                          if (c.mounted) { snack(c, m); Navigator.pop(c); }
                        }, child: const Text('Load'))),
                      ]),
                    ])))));
    return ListView(key: const Key('pause_panel'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.m, 0, Space.m, Space.m), children: [
      if (p.note != null) Padding(padding: const EdgeInsets.only(bottom: Space.s), child: Row(key: const Key('pad_gone_note'), children: [const Icon(Icons.sports_esports_outlined, size: 18), const SizedBox(width: Space.s), Expanded(child: Text(p.note!, style: Theme.of(c).textTheme.bodySmall))])),
      FilledButton.icon(key: const Key('emu_resume'), onPressed: () => Navigator.pop(c), icon: const Icon(Icons.play_arrow), label: const Text('Resume')),
      const SizedBox(height: Space.m),
      if (p.linked) ...[
        ListTile(key: const Key('emu_linked'), leading: Icon(p.core.netplay ? Icons.sports_esports : Icons.cable, color: arcadeColor),
            title: Text(p.core.netplay ? 'Playing with ${p.widget.demoLinked ?? p.cable.peerName} · you are player ${p.cable.role + 1}' : p.widget.demoLinked != null ? 'Linked with ${p.widget.demoLinked}' : 'Linked with ${p.cable.peerName}'),
            subtitle: Text(p.core.netplay
                ? 'Pausing pauses their game too. Save states, fast-forward and reset are off. Your own save is untouched: quit and reopen the game afterwards to carry on with it.'
                : 'Pausing pauses their game too. Save states and fast-forward are off while linked.')),
        ListTile(key: const Key('emu_log_result'), leading: const Icon(Icons.emoji_events), title: const Text('Log result'), subtitle: const Text('Wins go on the team leaderboard'), onTap: () => logLinkResult(c, p)),
        ListTile(key: const Key('emu_unlink'), leading: const Icon(Icons.link_off), title: const Text('Unlink'), subtitle: const Text('Asks who won first'), onTap: () async {
          await linkedWhoWon(c, peer: p.widget.demoLinked ?? p.cable.peerName, game: p.widget.rom.name, demo: p.demo);
          if (!p.demo) await p.cable.unlink();
          if (c.mounted) Navigator.pop(c);
        }),
      ] else ...[
        Padding(padding: const EdgeInsets.only(left: 3, bottom: 4), child: Text('Save states', style: Theme.of(c).textTheme.titleSmall)),
        Row(children: [slot(1), slot(2), slot(3)]),
        const SizedBox(height: Space.s),
        SwitchListTile(key: const Key('emu_ff_switch'), secondary: const Icon(Icons.fast_forward), title: const Text('Fast-forward'), subtitle: const Text('4× speed, sound off'),
            value: p.fast, onChanged: (v) { p.setFast(v); setState(() {}); }),
        if (p.core.linkCapable && const {'gb', 'gbc', 'gba'}.contains(p.widget.rom.system))
          ListTile(key: const Key('emu_link'), leading: const Icon(Icons.cable), title: const Text('Link with team mate'), subtitle: const Text('Battle or trade over Team Link'), onTap: () => Navigator.pop(c, 'link')),
        if (maxLocalPlayers(p.core) > 1) ListTile(key: const Key('emu_players'), leading: const Icon(Icons.people), title: const Text('Players & controllers'), subtitle: Text('Up to ${maxLocalPlayers(p.core)} controllers on this phone'), onTap: () => showPlayersPanel(c, core: p.core, console: p.sys.id, consoleName: p.sys.name)),
        if (p.core.netplay) ...[
          ListTile(key: const Key('emu_link'), leading: const Icon(Icons.sports_esports), title: const Text('Play with team mate'), subtitle: const Text('Player 1 v player 2 over Team Link. Starts the game from power-on.'), onTap: () => Navigator.pop(c, 'link')),
          SwitchListTile(key: const Key('emu_two_players'), secondary: const Icon(Icons.people), title: const Text('Two players on this phone'), subtitle: const Text('Pair or plug in two controllers. The second one is player 2.'),
              value: p.twoPlayers, onChanged: (v) { p.setTwoPlayers(v); setState(() {}); }),
        ],
      ],
      ListTile(leading: const Icon(Icons.tune), title: const Text('Core options'), subtitle: Text('${p.core.name} settings'), onTap: () => coreOptions(c, p.core, live: !p.demo)),
      ListTile(leading: const Icon(Icons.gamepad), title: const Text('Controls'), subtitle: const Text('On-screen buttons, haptics, opacity'), onTap: () async { controlSettings(c); }),
      if (!p.linked) ListTile(leading: const Icon(Icons.restart_alt), title: const Text('Reset game'), onTap: () async {
        if (await confirm(c, 'Reset the game?', 'Unsaved progress since your last in-game save is lost.', 'Reset')) { if (!p.demo) await EmuHost.reset(); if (c.mounted) Navigator.pop(c); }
      }),
      ListTile(key: const Key('emu_quit'), leading: const Icon(Icons.logout), title: const Text('Save & quit'), subtitle: const Text('In-game saves are kept automatically'), onTap: () => Navigator.pop(c, true)),
    ]);
  }
}

/// Win / loss after a linked battle: the crew mate's phone must agree (v2.28).
Future<void> logLinkResult(BuildContext c, PlayScreenState p) => linkedWhoWon(c, peer: p.widget.demoLinked ?? p.cable.peerName, game: p.widget.rom.name, demo: p.demo);

/// Core options panel: the core's own settings, stored per core and applied live (or at next start).
Future<void> coreOptions(BuildContext c, EmuCore core, {bool live = true, List<Map>? demo}) async {
  final opts = [for (final o in demo ?? (live ? await EmuHost.options() : <Map>[])) if (!core.fixed.containsKey(o['key'])) o];
  if (!c.mounted) return;
  final saved = EmuStore.i.options.putIfAbsent(core.id, () => {});
  await showPanel(
      context: c,
      title: '${core.name} options',
      size: PanelSize.half,
      builder: (d) => StatefulBuilder(
          builder: (d, set) => opts.isEmpty
              ? const Padding(padding: EdgeInsets.all(Space.l), child: Text('Options appear here once a game is running.'))
              : ListView(children: [
                  for (final o in opts)
                    ListTile(
                        title: Text(o['desc'] ?? o['key']),
                        subtitle: Text(saved[o['key']] ?? o['value'] ?? ''),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          final v = await showPanel<String>(context: d, title: o['desc'], builder: (e) => ListView(shrinkWrap: true, children: [
                                for (final x in (o['values'] as List).cast<String>())
                                  ListTile(title: Text(x), trailing: x == (saved[o['key']] ?? o['value']) ? const Icon(Icons.check, color: AppColors.accent) : null, onTap: () => Navigator.pop(e, x)),
                              ]));
                          if (v == null) return;
                          set(() => saved[o['key']] = v);
                          if (live) await EmuHost.setOption(o['key'], v);
                          await EmuStore.i.save();
                        }),
                ])));
}

// ───────────────────────── on-screen controls ─────────────────────────
class PadOverlay extends StatelessWidget {
  final ControlLayout layout;
  final Set<int> held;
  final void Function(int id, bool down) press;
  final void Function(Set<int> dirs) dpad;
  final double opacity;
  final bool landscape;
  final Color color;
  final void Function(double, double)? stick;
  const PadOverlay({super.key, this.stick, required this.layout, required this.held, required this.press, required this.dpad, required this.opacity, required this.landscape, required this.color});

  @override
  Widget build(BuildContext c) => LayoutBuilder(builder: (c, box) {
        final s = (landscape ? box.maxHeight * .42 : box.maxWidth * .40).clamp(110.0, 190.0);
        final shoulders = Row(children: [
          for (final (i, k) in layout.shoulders.indexed) ...[
            if (i > 0) const Spacer(),
            _Btn(k, held.contains(k.id), press, w: layout.shoulders.length > 2 ? 72 : 96, h: 38, radius: 12, opacity: opacity, color: color),
          ],
        ]);
        final middle = Row(mainAxisSize: MainAxisSize.min, children: [
          for (final k in layout.middle) Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: _Btn(k, held.contains(k.id), press, w: 70, h: 28, radius: 14, opacity: opacity, small: true, color: color)),
        ]);
        // button size fits the cluster: two big buttons (GB/GBA), four (SNES) or six (Mega Drive) smaller ones
        final b = [.45, for (final k in layout.face) 1 - k.dx, for (final k in layout.face) 1 - k.dy].reduce((a, x) => a < x ? a : x);
        final face = SizedBox(width: s, height: s, child: Stack(children: [
          for (final k in layout.face)
            Positioned(left: k.dx * s, top: k.dy * s, child: _Btn(k, held.contains(k.id), press, w: s * b, h: s * b, radius: s, opacity: opacity, color: color)),
        ]));
        final d = DPad(size: s, held: held, onChange: dpad, opacity: opacity, color: color);
        final st = layout.stick && stick != null ? AnalogStick(size: s * .7, onMove: stick!, opacity: opacity, color: color) : null;
        if (landscape) {
          return SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(Space.m, 56, Space.m, Space.m), child: Column(children: [
            shoulders,
            const Spacer(),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [d, if (st != null) ...[const SizedBox(width: Space.m), st], const Spacer(), middle, const Spacer(), face]),
          ])));
        }
        return SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.l), child: Column(children: [
          shoulders,
          const Spacer(),
          Row(children: [d, const Spacer(), face]),
          const Spacer(),
          if (st != null) Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.end, children: [st, middle, SizedBox(width: s * .7)]) else middle,
        ])));
      });
}

class _Btn extends StatelessWidget {
  final PadKey k;
  final bool on, small;
  final void Function(int, bool) press;
  final double w, h, radius, opacity;
  final Color color;
  const _Btn(this.k, this.on, this.press, {required this.w, required this.h, required this.radius, required this.opacity, this.small = false, required this.color});
  @override
  Widget build(BuildContext c) => Listener(
      key: Key('pad_${k.label}'),
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => press(k.id, true),
      onPointerUp: (_) => press(k.id, false),
      onPointerCancel: (_) => press(k.id, false),
      child: AnimatedContainer(
          duration: const Duration(milliseconds: 60),
          width: w,
          height: h,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: (on ? AppColors.accent.withValues(alpha: .55) : Colors.white.withValues(alpha: .07 + .08 * opacity)),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: (on ? AppColors.accent : Color.lerp(color, Colors.white, .5)!).withValues(alpha: opacity))),
          child: Text(k.label, style: TextStyle(color: Colors.white.withValues(alpha: .35 + .6 * opacity), fontWeight: FontWeight.w800, fontSize: small ? 11 : 18, letterSpacing: small ? 1 : 0))));
}

/// v2.23 left analogue stick for DualShock games: drag the knob; it springs back to the centre.
class AnalogStick extends StatefulWidget {
  final double size, opacity;
  final Color color;
  final void Function(double x, double y) onMove;
  const AnalogStick({super.key, required this.size, required this.onMove, required this.opacity, required this.color});
  @override
  State<AnalogStick> createState() => _StickState();
}

class _StickState extends State<AnalogStick> {
  Offset k = Offset.zero;
  void _at(Offset p) {
    final r = widget.size / 2;
    var v = (p - Offset(r, r)) / r;
    if (v.distance > 1) v = v / v.distance;
    setState(() => k = v);
    widget.onMove(v.dx, v.dy);
  }
  void _end() { setState(() => k = Offset.zero); widget.onMove(0, 0); }
  @override
  Widget build(BuildContext c) {
    final s = widget.size;
    return Opacity(opacity: widget.opacity, child: Listener(
        key: const Key('pad_stick'),
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => _at(e.localPosition), onPointerMove: (e) => _at(e.localPosition), onPointerUp: (_) => _end(), onPointerCancel: (_) => _end(),
        child: SizedBox(width: s, height: s, child: Stack(children: [
          Container(decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .06), border: Border.all(color: widget.color.withValues(alpha: .5)))),
          Positioned(left: s * .3 + k.dx * s * .3, top: s * .3 + k.dy * s * .3,
              child: Container(width: s * .4, height: s * .4, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .18), border: Border.all(color: Colors.white24)))),
        ]))));
  }
}

class DPad extends StatelessWidget {
  final double size, opacity;
  final Set<int> held;
  final void Function(Set<int>) onChange;
  final Color color;
  const DPad({super.key, required this.size, required this.held, required this.onChange, required this.opacity, required this.color});

  /// Which directions a touch at [p] (in a size×size box) means. Centre dead zone; diagonals allowed.
  static Set<int> dirsAt(Offset p, double size) {
    final v = p - Offset(size / 2, size / 2);
    if (v.distance < size * .12) return {};
    final out = <int>{};
    final t = size * .17;
    if (v.dy < -t) out.add(Pad.up);
    if (v.dy > t) out.add(Pad.down);
    if (v.dx < -t) out.add(Pad.left);
    if (v.dx > t) out.add(Pad.right);
    return out;
  }

  @override
  Widget build(BuildContext c) {
    final arm = size / 3;
    Widget part(int id, double l, double t, IconData ic) => Positioned(left: l, top: t, width: arm, height: arm, child: Container(
        decoration: BoxDecoration(
            color: held.contains(id) ? AppColors.accent.withValues(alpha: .55) : Colors.white.withValues(alpha: .07 + .08 * opacity),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: (held.contains(id) ? AppColors.accent : Color.lerp(color, Colors.white, .5)!).withValues(alpha: opacity))),
        child: Icon(ic, color: Colors.white.withValues(alpha: .35 + .6 * opacity))));
    return Listener(
        key: const Key('pad_dpad'),
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => onChange(dirsAt(e.localPosition, size)),
        onPointerMove: (e) => onChange(dirsAt(e.localPosition, size)),
        onPointerUp: (_) => onChange({}),
        onPointerCancel: (_) => onChange({}),
        child: SizedBox(width: size, height: size, child: Stack(children: [
          part(Pad.up, arm, 0, Icons.keyboard_arrow_up),
          part(Pad.left, 0, arm, Icons.keyboard_arrow_left),
          part(Pad.right, arm * 2, arm, Icons.keyboard_arrow_right),
          part(Pad.down, arm, arm * 2, Icons.keyboard_arrow_down),
          Positioned(left: arm, top: arm, width: arm, height: arm, child: Container(color: Colors.white.withValues(alpha: .05))),
        ])));
  }
}


/// v2.29.1: one tile per platform, shown even with no games.
/// v2.31.1 uniform console cards: every card has the same shape. Row 1 badge, name, ⚙; row 2 one short summary line;
/// game rows; one action row (+ Add, and Open / Get app for external consoles). Everything else lives in the ⚙ panel.
class PlatformTile extends StatelessWidget {
  final Console k;
  final int n;
  final VoidCallback onAdd, onSettings;
  final List<Widget> games;
  const PlatformTile(this.k, this.n, {super.key, required this.onAdd, required this.onSettings, this.games = const []});

  static List<String> feats(Console k) { final i = platformInfo(k); return [if (k.id == 'gcwii') 'Netplay', if (i.link) 'Link up', if (i.players > 1) i.players == 2 ? '2 players' : '2–${i.players} players']; }

  /// The single summary line, e.g. "Built in · 1 game · Link up · 2–4 players" or "Dolphin · found · 1 game · Netplay".
  static String summary(Console k, int n) {
    if (k.later) return 'Coming later';
    final i = platformInfo(k);
    return [k.external ? '${i.runs}${i.installed == null ? '' : i.installed! ? ' · found' : ' · not found'}' : 'Built in', n == 1 ? '1 game' : '$n games', ...feats(k)].join(' · ');
  }

  /// Top of the ⚙ panel: what used to crowd the card.
  static Widget about(BuildContext c, Console k) {
    final i = platformInfo(k), t = Theme.of(c).textTheme, muted = Theme.of(c).colorScheme.onSurfaceVariant;
    return Padding(key: Key('about_${k.id}'), padding: const EdgeInsets.only(bottom: Space.s), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${i.engine} · ${i.licence}', style: t.bodyMedium),
      Text([i.installed == null ? i.runs : '${i.runs} · ${i.installed! ? 'found' : 'not found'}', ...feats(k), if (i.bios) 'BIOS optional'].join(' · '), style: t.bodySmall?.copyWith(color: muted)),
      if (k.id == 'gcwii') Padding(key: const Key('netplay_hint'), padding: const EdgeInsets.only(top: 2), child: Text('Netplay: a game\'s ⋮ › Challenge via Dolphin netplay (Dolphin $kDolphinNetplayMin+, same Wi-Fi)', style: t.bodySmall?.copyWith(color: muted))),
    ]));
  }

  @override
  Widget build(BuildContext c) {
    final t = Theme.of(c).textTheme, col = Color(k.color), i = platformInfo(k), muted = Theme.of(c).colorScheme.onSurfaceVariant;
    const dense = VisualDensity(horizontal: -2, vertical: -2);
    return Opacity(
        opacity: k.later ? .55 : 1,
        child: Material(
            key: Key('platform_${k.id}'),
            color: Theme.of(c).colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(Radii.l),
            child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.m, Space.xs, Space.xs, Space.xs),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SizedBox(height: 40 * MediaQuery.textScalerOf(c).scale(1).clamp(1, 1.6), child: Row(children: [
                    Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: col.withValues(alpha: .18), borderRadius: BorderRadius.circular(6)),
                        child: Text(k.short, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: col, letterSpacing: .5))),
                    const SizedBox(width: Space.s),
                    Expanded(child: Text(k.name, key: Key('sys_${k.id}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall)),
                    IconButton(key: Key('console_settings_${k.id}'), tooltip: '${k.name} settings', visualDensity: dense, icon: const Icon(Icons.settings_outlined, size: 20), onPressed: k.later ? null : onSettings),
                  ])),
                  Padding(padding: const EdgeInsets.only(right: Space.s), child: Text(summary(k, n), key: Key('summary_${k.id}'), maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis,
                      style: t.bodySmall?.copyWith(color: i.installed == false ? Colors.amber : muted))),
                  if (games.isNotEmpty) Padding(padding: const EdgeInsets.only(top: Space.s, right: Space.s - 4), child: Column(key: Key('games_${k.id}'), children: games))
                  else Padding(padding: const EdgeInsets.only(top: Space.xs, right: Space.s), child: Text(k.later ? 'Not playable yet.' : 'No games yet.', key: Key('empty_${k.id}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall?.copyWith(color: muted, fontStyle: FontStyle.italic))),
                  Row(key: Key('actions_${k.id}'), children: [
                    TextButton.icon(key: Key('add_${k.id}'), style: TextButton.styleFrom(visualDensity: dense), onPressed: k.later ? null : onAdd, icon: const Icon(Icons.add, size: 18), label: const Text('Add')),
                    if (k.external) TextButton(key: Key('getapp_${k.id}'), style: TextButton.styleFrom(visualDensity: dense), onPressed: () => getOrOpenApp(c, extApp(k.app)), child: Text(i.installed == true ? 'Open' : 'Get app')),
                  ]),
                ]))));
  }
}
