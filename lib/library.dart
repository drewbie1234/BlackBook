// v2.28 One game library. Games the user owns, from both places they can live:
//  - built-in consoles (Game Boy family, SNES, Mega Drive, PS1): the file is copied into the app and played here;
//  - GameCube / Wii and PS2: Black Book keeps only a link and opens the game in Dolphin / NetherSX2.
// Shown as one list grouped by console, with one Add game button that detects the console from the file.
// Black Book never downloads, supplies or links to games or BIOS files.
import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'main.dart' show openUrl;
import 'ds.dart';
import 'emu_cores.dart';
import 'emu_store.dart';
import 'ext_emu.dart';
import 'game_folders.dart';
import 'find_games.dart' show sniff;
import 'dolphin_netplay.dart' show netplayResumed;
import 'players.dart';
import 'presets.dart';
import 'setup_flow.dart';
import 'seasons.dart';
import 'team.dart';

class Console {
  final String id, name, short;
  final int color;
  final List<String> systems; // built-in system ids
  final String app;           // external app id ('' = built in)
  final bool later;           // shown, not playable yet
  const Console(this.id, this.name, this.short, this.color, {this.systems = const [], this.app = '', this.later = false});
  bool get external => app.isNotEmpty;
}

const kConsoles = [
  Console('gb', 'Game Boy', 'GB', 0xFF9CCC65, systems: ['gb']),
  Console('gbc', 'Game Boy Color', 'GBC', 0xFF26A69A, systems: ['gbc']),
  Console('gba', 'Game Boy Advance', 'GBA', 0xFF7E57C2, systems: ['gba']),
  Console('snes', 'Super Nintendo', 'SNES', 0xFF5C6BC0, systems: ['snes']),
  Console('md', 'Mega Drive / Genesis', 'MD', 0xFFEF5350, systems: ['md']),
  Console('psx', 'PlayStation', 'PS1', 0xFF78909C, systems: ['psx']),
  Console('gcwii', 'GameCube / Wii', 'GC/Wii', 0xFF29B6F6, app: 'dolphin'),
  Console('ps2', 'PlayStation 2', 'PS2', 0xFF3949AB, app: 'nethersx2'),
  Console('n64', 'Nintendo 64', 'N64', 0xFF8D6E63, later: true),
];
Console consoleById(String id) => kConsoles.firstWhere((c) => c.id == id, orElse: () => kConsoles.first);
Console consoleOfSystem(String sys) => kConsoles.firstWhere((c) => c.systems.contains(sys), orElse: () => kConsoles.first);
Console consoleOfApp(String app) => kConsoles.firstWhere((c) => c.app == app, orElse: () => kConsoles[6]);

const _cd = 900 << 20; // bigger than any CD image: a DVD game
/// Consoles a file could belong to, by its extension and size (size < 0 = unknown). More than one = ask.
List<Console> detectConsoles(String name, int size) {
  final n = name.trim();
  final e = n.contains('.') ? n.split('.').last.toLowerCase() : '';
  // v2.30.2: NKit (shrunk GameCube / Wii images) are often CD-sized, so the size rule below would call them PS1
  if (RegExp(r'\.nkit\.(iso|gcz)$', caseSensitive: false).hasMatch(n)) return [consoleById('gcwii')];
  final big = size > _cd, small = size >= 0 && size <= _cd;
  final out = <Console>[];
  for (final c in kConsoles.where((c) => !c.external && !c.later)) {
    final exts = {for (final s in c.systems) ...?systemById(s)?.extensions};
    if (exts.contains(e) && !(c.id == 'psx' && big)) out.add(c);
  }
  for (final a in kExtApps) {
    if (!a.exts.contains(e)) continue;
    final shared = const {'iso', 'bin', 'chd'}.contains(e); // also PS1
    // v2.30.2: a CD-sized .iso can still be a GameCube disc (small games, NKit): offer both, the header decides
    if (shared && small && !(a.id == 'dolphin' && e == 'iso')) continue;
    out.add(consoleOfApp(a.id));
  }
  return out;
}

/// One tile in My games.
class GameItem {
  final Rom? rom;
  final ExtGame? ext;
  GameItem.rom(Rom r) : rom = r, ext = null;
  GameItem.ext(ExtGame g) : rom = null, ext = g;
  String get id => rom?.id ?? ext!.id;
  String get name => rom?.name ?? titleOf(ext!.name);
  Console get console => rom != null ? consoleOfSystem(rom!.system) : consoleOfApp(ext!.app);
  DateTime? get played => rom?.played ?? ext?.played;
  bool get external => ext != null;
  bool get present => rom?.present ?? true;
}

List<GameItem> allGames() => [for (final r in EmuStore.i.roms) if (r.partOf == null) GameItem.rom(r), for (final g in ExtStore.i.games) GameItem.ext(g)];

/// My games: consoles in a fixed order, newest played first inside each.
List<(Console, List<GameItem>)> library([List<GameItem>? games]) {
  final g = games ?? allGames();
  return [
    for (final c in kConsoles)
      if (g.any((x) => x.console.id == c.id))
        (c, g.where((x) => x.console.id == c.id).toList()..sort((a, b) => (b.played ?? DateTime(2000)).compareTo(a.played ?? DateTime(2000)) != 0 ? (b.played ?? DateTime(2000)).compareTo(a.played ?? DateTime(2000)) : naturalCompare(a.name, b.name))),
  ];
}

/// v2.29.1: every platform, even with no games yet (N64 last, coming later).
/// v2.30.3: "Game 2" before "Game 10"; case doesn't matter.
int naturalCompare(String a, String b) {
  final re = RegExp(r'(\d+)|(\D+)');
  final x = re.allMatches(a.toLowerCase()).toList(), y = re.allMatches(b.toLowerCase()).toList();
  for (var i = 0; i < x.length && i < y.length; i++) {
    final p = x[i].group(0)!, q = y[i].group(0)!;
    final c = x[i].group(1) != null && y[i].group(1) != null ? BigInt.parse(p).compareTo(BigInt.parse(q)) : p.compareTo(q);
    if (c != 0) return c;
  }
  return x.length.compareTo(y.length);
}

List<(Console, List<GameItem>)> platforms([List<GameItem>? games]) {
  final have = {for (final (k, v) in library(games)) k.id: v};
  return [for (final c in kConsoles) (c, have[c.id] ?? const <GameItem>[])];
}

/// What a platform tile says about how it runs.
class PlatformInfo {
  final String engine, licence, runs;
  final bool? installed; // null = built in
  final bool link, bios;
  final int players;
  const PlatformInfo(this.engine, this.licence, this.runs, this.installed, {this.link = false, this.bios = false, this.players = 1});
}
PlatformInfo platformInfo(Console k) {
  if (k.later) return const PlatformInfo('Not built in yet', '', 'Coming later', null);
  if (k.external) {
    final a = extApp(k.app);
    return PlatformInfo(a.name, a.licence.replaceAll(' (separate app)', ''), 'Opens in ${a.name.split(' ').first}', ExtLauncher.pkgFor(a) != null, players: 4);
  }
  final core = kCores.firstWhere((x) => x.systems.any((y) => k.systems.contains(y.id)));
  return PlatformInfo(core.name, core.licence, 'Built in', null, link: core.netplay || core.linkCapable, bios: core.bios != null, players: maxLocalPlayers(core));
}

GameItem? lastPlayed([List<GameItem>? games]) {
  final g = [for (final x in games ?? allGames()) if (x.played != null && x.present) x]..sort((a, b) => b.played!.compareTo(a.played!));
  return g.firstOrNull;
}

/// Your head-to-head and link wins this season (counted ones only).
int seasonWins([TeamStore? st]) {
  final s = st ?? TeamStore.i;
  final se = Seasons(s).current;
  return s.scores.values.where((e) => !e.off && e.member == s.selfId && (e.kind == 'duel' || e.kind == 'link') && se.contains(e.at)).fold<int>(0, (a, e) => a + e.value.round());
}

bool get onAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Which console(s) a picked file goes to. With [only] (that console's own Add), an unknown type is accepted
/// with a gentle warning instead of refused. Returns the candidates and an optional warning.
(List<Console>, String?) addChoice(String name, int size, Console? only) {
  final cands = detectConsoles(name, size);
  if (only == null) return (cands, null);
  if (cands.any((k) => k.id == only.id)) return ([only], null);
  return ([only], 'Black Book doesn\'t recognise that file type for ${only.short}. Added anyway; if it won\'t start, check it is a ${only.short} game file.');
}

/// The single Add game button. Picks a file, works out the console, then copies it in (built-in) or keeps a link (external).
Future<void> addGame(BuildContext c, {Future<void> Function(BuildContext)? fallback, Console? only}) async {
  if (!onAndroid) { await fallback?.call(c); return; }
  final r = await ExtHost.pick();
  if (r == null || !c.mounted) return;
  final name = '${r['name']}', uri = '${r['uri']}';
  final size = (r['size'] as num?)?.toInt() ?? -1;
  final (cands, warn) = addChoice(name, size, only);
  if (warn != null && c.mounted) snack(c, warn);
  if (cands.isEmpty) {
    await ExtHost.forget(uri);
    if (c.mounted) snack(c, 'Black Book doesn\'t know that file type. Use a game file you own for one of: ${kConsoles.map((k) => k.short).join(', ')}.');
    return;
  }
  // v2.30.2: more than one console: let the file's header decide before asking
  var pick = cands.length == 1 ? cands.first : null;
  if (pick == null) {
    final k = await sniff(name, size, (o, l) async => await ExtHost.ch.invokeMethod<Uint8List>('readChunk', {'uri': uri, 'off': o, 'len': l}) ?? Uint8List(0)).catchError((_) => null);
    pick = cands.where((x) => x.id == k?.$1).firstOrNull;
  }
  if (!c.mounted) return;
  final con = pick ?? await pickConsole(c, name, cands);
  if (con == null || !c.mounted) { await ExtHost.forget(uri); return; }
  if (con.id == 'psx' && extOf(name) == 'cue') {
    await ExtHost.forget(uri);
    if (c.mounted) snack(c, 'Pick the .bin file instead. Black Book makes the cue for you.');
    return;
  }
  final gf = GameFolders.i;
  if (gf.ready || gf.tree.isNotEmpty) { if (await gf.usable(c) && c.mounted) { await moveGameIn(c, con, name, uri, size); return; } if (gf.tree.isNotEmpty) { await ExtHost.forget(uri); return; } }
  if (con.external) {
    ExtStore.i.games.add(ExtGame(id: 'X${DateTime.now().microsecondsSinceEpoch}', app: con.app, name: name, uri: uri, size: size));
    await ExtStore.i.save();
    if (c.mounted) snack(c, 'Added to ${con.name}. It plays in ${extApp(con.app).name}.');
    return;
  }
  try {
    final tmp = File('${(await EmuStore.i.dir('tmp')).path}/import${DateTime.now().microsecondsSinceEpoch}');
    await ExtHost.ch.invokeMethod('copy', {'uri': uri, 'dest': tmp.path});
    final sys = systemById(con.systems.first)!;
    final rom = await EmuStore.i.importFile(name, tmp, as: (kCores.firstWhere((k) => k.systems.contains(sys)), sys));
    final g = rom.partOf == null ? null : EmuStore.i.roms.where((x) => x.id == rom.partOf).firstOrNull;
    if (c.mounted) snack(c, g != null ? 'Added ${rom.name}. ${g.name} now has ${g.discs.length} disc${g.discs.length == 1 ? '' : 's'}' : 'Added ${rom.name} to ${con.name}');
  } catch (e) {
    if (c.mounted) snack(c, 'Could not add it. ${friendlyError(e)}');
  } finally {
    await ExtHost.forget(uri);
  }
}

(EmuCore, EmuSystem) coreFor(Console k) { final sys = systemById(k.systems.first)!; return (kCores.firstWhere((x) => x.systems.contains(sys)), sys); }

/// v2.29.4: move a picked game into its BlackBook folder (copy, check, then remove the original when allowed).
Future<void> moveGameIn(BuildContext c, Console con, String name, String uri, int size) async {
  final gf = GameFolders.i;
  final dn = con.id == 'psx' ? discNo(name) : null;
  final folder = folderFor(con, name, discTitle: dn != null ? titleOf(name) : null)!;
  try {
    if (c.mounted) snack(c, 'Moving $name into BlackBook/$folder…');
    final m = await gf.moveIn(uri, folder, name);
    final nu = '${m['uri']}', sz = (m['size'] as num).toInt();
    String what;
    if (con.external) {
      ExtStore.i.games.add(ExtGame(id: 'X${DateTime.now().microsecondsSinceEpoch}', app: con.app, name: name, uri: nu, size: sz));
      await ExtStore.i.save();
      what = 'Added to ${con.name}. It plays in ${extApp(con.app).name}';
    } else {
      final rom = await EmuStore.i.addLinked(name, nu, sz, '${m['sha']}', coreFor(con));
      final g = rom.partOf == null ? null : EmuStore.i.roms.where((x) => x.id == rom.partOf).firstOrNull;
      what = g != null ? 'Added ${rom.name}. ${g.name} now has ${g.discs.length} disc${g.discs.length == 1 ? '' : 's'}' : 'Added ${rom.name} to ${con.name}';
    }
    if (!c.mounted) return;
    if (m['how'] == 'inPlace') { snack(c, '$what. It was already in BlackBook/$folder, so it stays there.'); }
    else if (m['how'] == 'moved') { snack(c, '$what. Moved inside BlackBook to $folder.'); }
    else if (m['how'] == 'already' && m['canDelete'] != true) { snack(c, '$what. The same file was already in BlackBook/$folder, so nothing was copied.'); }
    else if (m['deleted'] == true) { snack(c, '$what. Moved to BlackBook/$folder.'); }
    else { await offerRemoveOriginal(c, name, uri, canDelete: m['canDelete'] == true, done: what); }
  } catch (e) {
    if (c.mounted) snack(c, 'Could not add $name. ${friendlyError(e)}');
  } finally {
    await ExtHost.forget(uri);
  }
}

/// The copy is in BlackBook but the original couldn't be removed automatically.
Future<void> offerRemoveOriginal(BuildContext c, String name, String uri, {required bool canDelete, required String done}) async {
  final rm = await showPanel<bool>(context: c, title: 'Copied into BlackBook', builder: (d) => ListView(key: const Key('remove_original'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        Text('$done. The original $name is still where it was, so it takes up space twice.', style: Theme.of(d).textTheme.bodySmall),
        if (!canDelete) Padding(padding: const EdgeInsets.only(top: Space.s), child: Text('The app it came from doesn\'t let Black Book delete it. Remove it in your Files app if you don\'t need it.', style: Theme.of(d).textTheme.bodySmall)),
        const SizedBox(height: Space.m),
        Row(children: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Keep both')),
          const Spacer(),
          if (canDelete) FilledButton(key: const Key('remove_original_yes'), onPressed: () => Navigator.pop(d, true), child: const Text('Remove original')),
        ]),
      ]));
  if (rm == true) { final ok = await ExtHost.ch.invokeMethod<bool>('deleteDoc', {'uri': uri}) ?? false; if (c.mounted) snack(c, ok ? 'Original removed' : 'Couldn\'t remove it. Use your Files app.'); }
}

/// Games still in app storage that could move to the BlackBook folder.
List<Rom> privateGames() => [for (final r in EmuStore.i.roms) if (r.uri == null && r.present && r.ext != 'm3u') r];

/// One tap: move games already in app storage into their BlackBook folders. Returns how many moved.
Future<int> moveExistingGames(BuildContext c) async {
  final gf = GameFolders.i, st = EmuStore.i;
  if (!await gf.usable(c)) return 0;
  var n = 0;
  for (final r in privateGames()) {
    final df = await st.dataFile(r);
    if (df == null) continue;
    final con = consoleOfSystem(r.system);
    final group = r.partOf == null ? null : st.roms.where((x) => x.id == r.partOf).firstOrNull;
    final name = '${r.name}.${df.$2}';
    try {
      final m = await gf.moveIn(df.$1.path, folderFor(con, name, discTitle: group?.name)!, name);
      await st.movedOut(r, '${m['uri']}', df.$2);
      n++;
    } catch (_) {}
  }
  return n;
}

Future<Console?> pickConsole(BuildContext c, String file, List<Console> cands) => showPanel<Console>(
    context: c,
    title: 'Which console is it for?',
    builder: (d) => ListView(shrinkWrap: true, children: [
          Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), child: Text('$file could be for more than one console.', style: Theme.of(d).textTheme.bodySmall)),
          for (final k in cands) ListTile(key: Key('pick_${k.id}'), leading: Icon(Icons.videogame_asset, color: Color(k.color)), title: Text(k.name), onTap: () => Navigator.pop(d, k)),
        ]));

// ───────────── external games: launch, and Who won? when you come back ─────────────
class ExtLauncher {
  static Set<String> have = {};
  static ExtGame? pending;
  static DateTime? startedAt;
  static const quick = Duration(seconds: 20);
  /// v2.30.2: start Dolphin games with the plain file path (only offered with All files access on)
  static bool usePath = false;
  /// v2.31.2: how Black Book starts Dolphin (GameCube ⚙ › Launch method), for trying on the phone.
  static String dolphinMethod = 'auto';
  static const _km = 'bb_dolphin_method_v2312';
  static Future<void> setDolphinMethod(String m) async { dolphinMethod = m; try { (await SharedPreferences.getInstance()).setString(_km, m); } catch (_) {} }
  static bool demo = false;
  /// v2.29.3: an app the user picked by hand with "Choose app" (app id → package), remembered.
  static Map<String, String> chosen = {};
  static const _k = 'bb_extpick_v2293';
  static Future<void> refresh() async {
    if (demo) return;
    try { final p = await SharedPreferences.getInstance(); dolphinMethod = p.getString(_km) ?? dolphinMethod; chosen = {for (final a in kExtApps) if (p.getString('$_k.${a.id}') != null) a.id: p.getString('$_k.${a.id}')!}; } catch (_) {}
    try { have = (await ExtHost.installed([for (final a in kExtApps) ...a.pkgs, ...chosen.values])).toSet(); } catch (_) {}
  }
  static Future<void> choose(ExtApp a, String? pkg) async {
    if (pkg == null) { chosen.remove(a.id); } else { chosen[a.id] = pkg; have.add(pkg); }
    try { final p = await SharedPreferences.getInstance(); pkg == null ? await p.remove('$_k.${a.id}') : await p.setString('$_k.${a.id}', pkg); } catch (_) {}
  }
  static String? pkgFor(ExtApp a) { final c = chosen[a.id]; if (c != null && have.contains(c)) return c; return a.pkgs.where(have.contains).firstOrNull; }

  static Future<void> play(BuildContext c, ExtGame g0) async {
    var g = g0;
    await refresh();
    final a = extApp(g.app);
    final p = pkgFor(a);
    if (!c.mounted) return;
    if (p == null) { snack(c, '${a.name} wasn\'t found. Open ${consoleOfApp(a.id).short} settings to get it or choose the app.'); return; }
    // v2.31.12: set-up not finished: show the guided set-up once, then carry on
    if (!demo && realAndroid) { await maybeAutoSetup(c, a, 'play'); if (!c.mounted) return; }
    final dolphin = a.id == 'dolphin';
    // v2.31.4: launch the real file, never a stored name. A stale link (e.g. "Game.iso (1)") is found again and repaired.
    if (realAndroid && GameFolders.i.ready) {
      final nu = await GameFolders.i.resolve(g.uri, g.size);
      if (nu == null && g.uri.startsWith('content://') && !await ExtHost.ch.invokeMethod<bool>('docExists', {'uri': g.uri}).catchError((_) => false).then((v) => v == true)) {
        if (c.mounted) snack(c, '${titleOf(g.name)} isn\'t in your BlackBook folder any more. Put it back or tap Scan in Folders.');
        return;
      }
      if (nu != null && nu != g.uri) {
        final k = ExtStore.i.games.indexOf(g);
        g = g.copyWith(uri: nu, name: nameOfDoc(nu) ?? cleanGameName(g.name));
        if (k >= 0) ExtStore.i.games[k] = g;
        await ExtStore.i.save();
      }
    }
    if (!c.mounted) return;
    String? path; var uri = g.uri; var mode = modeForPkg(p, a);
    if (dolphin) {
      final m = usePath && dolphinMethod == 'auto' ? 'path' : dolphinMethod;
      final (kind, v) = dolphinLaunchArgs(m, g.uri);
      if (kind == 'open') { mode = 'dolphin_open'; } else if (kind == 'path') { path = v; } else { uri = v ?? g.uri; if (kind == 'esde' && mode == 'dolphin') mode = 'dolphin_esde'; }
    }
    if (dolphin) { final ap = await autoApplyBeforeLaunch(); if (ap != null && c.mounted) snack(c, 'Controls: "$ap" re-applied'); }
    final r = await ExtHost.launch(p, mode, uri, path: path, orig: g.uri);
    if (!c.mounted) return;
    if (dolphin && r != 'ok' && mode != 'dolphin_open') { await dolphinTrouble(c, g, launched: false); return; }
    if (r == 'opened') snack(c, 'Opened the app. It didn\'t take the game directly, so open ${titleOf(g.name)} from inside it.');
    if (r != 'ok' && r != 'opened') { snack(c, r == 'missing' ? 'This version of ${a.name} can\'t be started from another app' : 'Could not start: $r'); return; }
    g.plays++; g.played = DateTime.now(); pending = g; startedAt = DateTime.now();
    await ExtStore.i.save();
  }

  /// Called when the app comes back to the front.
  static Future<void> resumed(BuildContext c) async {
    if (await netplayResumed(c)) { pending = null; return; }
    final g = pending; pending = null;
    // v2.30.2: back from Dolphin within seconds = the game most likely didn't start
    if (g != null && g.app == 'dolphin' && startedAt != null && DateTime.now().difference(startedAt!) < quick && c.mounted) { await dolphinTrouble(c, g, launched: true); return; }
    if (g != null && c.mounted) await whoWonLocal(c, titleOf(g.name), note: '${consoleOfApp(g.app).name}: ${titleOf(g.name)}');
  }
}

/// "Who won?" for a game played on one phone (external app or local players). Picks from the crew members given
/// to the controllers, else the whole crew. Logged on this phone only, so the win is marked unconfirmed.
Future<String?> whoWonLocal(BuildContext c, String game, {String note = '', bool demo = false}) async {
  final ts = TeamStore.i;
  final picked = Players.i.members().where((id) => ts.members[id] != null && !ts.members[id]!.deleted).toList();
  final list = picked.length >= 2 ? picked : [for (final m in ts.active) m.id];
  final w = await showPanel<String>(context: c, title: 'Who won $game?', builder: (d) => ListView(key: const Key('whowon_local'), shrinkWrap: true, children: [
        Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xs), child: Text(picked.length >= 2 ? 'Players on the controllers' : 'Pick from your team. Played on one phone, so the win is marked unconfirmed.', style: Theme.of(d).textTheme.bodySmall)),
        for (final id in list)
          ListTile(key: Key('won_$id'), leading: Icon(id == ts.selfId ? Icons.emoji_events : Icons.emoji_events_outlined, color: id == ts.selfId ? AppColors.accent : null), title: Text(id == ts.selfId ? 'I won' : '${ts.members[id]!.name} won'), onTap: () => Navigator.pop(d, id)),
        ListTile(key: const Key('won_none'), leading: const Icon(Icons.close), title: const Text('Just played, no result'), onTap: () => Navigator.pop(d, '')),
      ]));
  if (w == null || w.isEmpty || !c.mounted) return null;
  if (!demo) ts.addScore(w, 'duel', 1, note: note.isEmpty ? game : note, status: 'unconfirmed');
  snack(c, '${w == ts.selfId ? 'Win logged for you' : 'Win logged for ${ts.members[w]?.name ?? 'team mate'}'} (unconfirmed)');
  return w;
}

/// Console settings: what plays it, licences, and for external consoles the Test check for each game.
Future<void> consoleSettings(BuildContext c, Console k, {Widget? about, required Widget Function(EmuCore) coreInfo, Future<void> Function(EmuCore)? options}) async {
  await ExtLauncher.refresh();
  if (!c.mounted) return;
  // v2.31.12: the first time, open the guided set-up instead; settings follow when it's closed
  if (k.external && realAndroid && !ExtLauncher.demo) { await maybeAutoSetup(c, extApp(k.app), 'settings'); if (!c.mounted) return; }
  await SetupMarks.i.load();
  if (!c.mounted) return;
  await showPanel(context: c, title: '${k.name} settings', size: PanelSize.half, builder: (d) {
    if (!k.external) {
      final cores = {for (final s in k.systems) ...kCores.where((x) => x.systems.any((y) => y.id == s))}.toList();
      return ListView(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        ?about,
        for (final core in cores) ...[
          coreInfo(core),
          if (options != null) ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.tune), title: Text('${core.name} options'), onTap: () => options(core)),
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.people), title: const Text('Players & controllers'), subtitle: Text('Up to ${maxLocalPlayers(core)} on this phone'), onTap: () => showPlayersPanel(d, core: core)),
        ],
      ]);
    }
    final a = extApp(k.app);
    final p = ExtLauncher.pkgFor(a);
    return ListView(key: const Key('ext_settings'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        ?about,
        ListTile(key: const Key('ext_status'), contentPadding: EdgeInsets.zero, leading: Icon(p != null ? Icons.check_circle : Icons.error_outline, color: p != null ? AppColors.parts : AppColors.accent),
            title: Text(p != null ? '${a.name} found' : '${a.name} not found on this phone'), subtitle: Text(p != null ? '$p${ExtLauncher.chosen[a.id] == p ? ' (chosen by you)' : ''} · ${a.licence}' : 'Install it from below, or if it\'s already installed tap Choose app. ${a.licence}.')),
        // v2.31.12: guided set-up first
        if (a.id == 'dolphin' || a.id == 'nethersx2') Padding(padding: const EdgeInsets.only(bottom: Space.s), child: SetupRow(a)),
        if (a.id == 'dolphin') StatefulBuilder(builder: (d2, set) => ListTile(key: const Key('dolphin_method'), contentPadding: EdgeInsets.zero, dense: true, leading: const Icon(Icons.rocket_launch_outlined, size: 20),
            title: const Text('Launch method'), subtitle: Text('${kDolphinMethods[ExtLauncher.dolphinMethod]} · try another if a game won\'t start'),
            onTap: () async {
              final m = await showPanel<String>(context: d2, title: 'Launch method', builder: (d3) => ListView(key: const Key('dolphin_methods'), shrinkWrap: true, children: [
                    for (final e in kDolphinMethods.entries)
                      ListTile(key: Key('dm_${e.key}'), leading: Icon(e.key == ExtLauncher.dolphinMethod ? Icons.radio_button_checked : Icons.radio_button_off, size: 20), title: Text(e.value),
                          subtitle: Text(switch (e.key) { 'auto' => 'Recommended: the same as Like ES-DE', 'saf' => 'A link inside your GameCube / Wii folder. Add that folder in Dolphin first', 'esde' => 'Exactly how ES-DE starts Dolphin', 'path' => 'Only if Dolphin itself has All files access (Android Settings › Apps › Dolphin › Permissions). Otherwise Dolphin can\'t read the file', _ => 'Just opens Dolphin; pick the game there' }),
                          onTap: () => Navigator.pop(d3, e.key)),
                  ]));
              if (m != null) { await ExtLauncher.setDolphinMethod(m); set(() {}); }
            })),
        if (a.id == 'dolphin') ListTile(key: const Key('dolphin_direction'), contentPadding: EdgeInsets.zero, dense: true, leading: const Icon(Icons.screen_rotation, size: 20),
            title: const Text('Screen direction'), subtitle: const Text('Landscape, portrait, reverse or auto · GameCube and Wii'),
            onTap: () => dolphinScreenDirection(d, p ?? a.pkgs.first)),
        Align(alignment: Alignment.centerLeft, child: TextButton.icon(key: const Key('ext_getopen'), onPressed: () => getOrOpenApp(d, a), icon: Icon(p != null ? Icons.open_in_new : Icons.download_for_offline_outlined, size: 18), label: Text(p != null ? 'Open ${a.name.split(' ').first}' : 'Get app'))),
        for (final s in a.sources)
          ListTile(key: Key('ext_src_${s.play.isNotEmpty ? 'play' : 'web'}'), contentPadding: EdgeInsets.zero, dense: true, leading: Icon(s.play.isNotEmpty ? Icons.shop : Icons.open_in_new, size: 20),
              title: Text(s.play.isNotEmpty ? 'Open in Play Store' : 'Open ${s.label}'), subtitle: Text([if (s.play.isNotEmpty) s.play, if (s.note.isNotEmpty) s.note].join(' · ')),
              onTap: () => s.play.isNotEmpty ? (onAndroid ? ExtHost.store(s.play) : openUrl('https://play.google.com/store/apps/details?id=${s.play}')) : openUrl(s.url)),
        ListTile(key: const Key('ext_choose'), contentPadding: EdgeInsets.zero, dense: true, leading: const Icon(Icons.apps, size: 20), title: const Text('Choose app'),
            subtitle: Text(ExtLauncher.chosen[a.id] != null ? 'Using ${ExtLauncher.chosen[a.id]} · tap to change' : 'Installed but not found? Pick it from your apps'),
            onTap: () async { await chooseExtApp(d, a); if (d.mounted) Navigator.pop(d); }),
        // v2.31.12 Extra tools
        if (a.id == 'dolphin' || a.id == 'nethersx2') ...[
          const Padding(padding: EdgeInsets.fromLTRB(0, Space.m, 0, Space.xs), child: Text('EXTRA TOOLS', key: Key('extra_tools'), style: AppText.section)),
          ListTile(key: const Key('ext_presets'), contentPadding: EdgeInsets.zero, dense: true, leading: const Icon(Icons.tune, size: 20),
              title: const Text('Controller presets'), subtitle: const Text('Keep, share and put back controller profiles'),
              onTap: () => presetsPanel(d, a, pkg: p)),
          if (a.id == 'dolphin') ListTile(key: const Key('ext_dolphin_ini'), contentPadding: EdgeInsets.zero, dense: true, leading: const Icon(Icons.description_outlined, size: 20),
              title: const Text('Dolphin settings file'), subtitle: const Text('Copy, save, share or put back Dolphin.ini'),
              onTap: () => dolphinIniPanel(d, p ?? a.pkgs.first)),
          ListTile(key: const Key('ext_controls'), contentPadding: EdgeInsets.zero, dense: true, leading: const Icon(Icons.sports_esports_outlined, size: 20),
              title: Text('Controls in ${a.id == 'dolphin' ? 'Dolphin' : 'NetherSX2'}'), subtitle: const Text('Opens the app\'s own controller settings'),
              onTap: () async {
                if (p == null) { snack(d, 'Install ${a.name} first.'); return; }
                final r = onAndroid ? await ExtHost.openControls(p).catchError((_) => 'missing') : 'main';
                if (!d.mounted) return;
                if (r == 'main') snack(d, 'Opened ${a.id == 'dolphin' ? 'Dolphin' : 'NetherSX2'}. Its controller settings are in its Settings menu.');
                if (r == 'missing') snack(d, 'Could not open ${a.name}.');
              }),
          if (a.id == 'dolphin') ListTile(key: const Key('dolphin_log'), contentPadding: EdgeInsets.zero, dense: true, leading: const Icon(Icons.receipt_long_outlined, size: 20),
            title: const Text('Launch tools: launch log'), subtitle: Text(LaunchLog.entries.isEmpty ? 'What Black Book sent to Dolphin. Nothing yet' : 'Last: ${LaunchLog.entries.first.split('\n').first}'),
            onTap: () => showPanel(context: d, title: 'Launch log', builder: (d3) => ListView(key: const Key('dolphin_log_panel'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
                  Text('Tip: force stop Dolphin (Settings › Apps › Dolphin › Force stop) before each try, so an old game isn\'t still running.', style: Theme.of(d3).textTheme.bodySmall),
                  const SizedBox(height: Space.s),
                  SelectableText(LaunchLog.text, key: const Key('dolphin_log_text'), style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                  const SizedBox(height: Space.s),
                  Align(alignment: Alignment.centerLeft, child: TextButton.icon(key: const Key('dolphin_log_copy'), icon: const Icon(Icons.copy, size: 18), label: const Text('Copy'),
                      onPressed: () { Clipboard.setData(ClipboardData(text: LaunchLog.text)); snack(d3, 'Launch log copied'); })),
                ]))),
        ],
        const SizedBox(height: Space.s),
        Text('Games play in ${a.name}, on this phone (local only: no link-up with a team mate). When you come back you can log who won; it is marked unconfirmed.', style: Theme.of(d).textTheme.bodySmall),
        const SizedBox(height: Space.s),
        for (final g in ExtStore.i.games.where((g) => g.app == a.id))
          _TestRow(g, a),
        if (!ExtStore.i.games.any((g) => g.app == a.id)) const Padding(padding: EdgeInsets.symmetric(vertical: Space.s), child: Text('No games yet. Use Add game in Arcade.')),
      ]);
  });
}

class _TestRow extends StatefulWidget {
  final ExtGame g;
  final ExtApp a;
  const _TestRow(this.g, this.a);
  @override
  State<_TestRow> createState() => _TestRowState();
}

class _TestRowState extends State<_TestRow> {
  String? msg;
  @override
  Widget build(BuildContext c) => ListTile(
      key: Key('ext_test_${widget.g.id}'),
      contentPadding: EdgeInsets.zero,
      title: Text(titleOf(widget.g.name), maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(msg ?? 'Tap Test to check it opens'),
      trailing: OutlinedButton(onPressed: () async {
        final r = ExtLauncher.demo ? {'installed': true, 'readable': true, 'size': widget.g.size} : await ExtHost.test(ExtLauncher.pkgFor(widget.a) ?? widget.a.pkgs.first, widget.g.uri);
        if (mounted) setState(() => msg = testMessage(widget.a, r));
      }, child: const Text('Test')));
}

/// v2.29.3: pick the emulator by hand from the phone's launchable apps; remembered.
Future<void> chooseExtApp(BuildContext c, ExtApp a, {List<(String, String)>? demoApps}) async {
  List<(String, String)> apps;
  try { apps = demoApps ?? await ExtHost.apps(); } catch (_) { apps = const []; }
  apps.sort((x, y) => x.$2.toLowerCase().compareTo(y.$2.toLowerCase()));
  bool likely((String, String) x) => a.pkgs.contains(x.$1) || RegExp(a.id == 'dolphin' ? r'dolphin' : r'sx2|ps2|aether|nether', caseSensitive: false).hasMatch('${x.$1} ${x.$2}');
  final top = [...apps.where(likely), ...apps.where((x) => !likely(x))];
  if (!c.mounted) return;
  final pick = await showPanel<String>(context: c, title: 'Which app plays ${consoleOfApp(a.id).short}?', size: PanelSize.half, builder: (d) => ListView(key: const Key('choose_app'), children: [
        Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xs), child: Text('Black Book will open your games in the app you pick. Likely ones are first.', style: Theme.of(d).textTheme.bodySmall)),
        if (ExtLauncher.chosen[a.id] != null) ListTile(leading: const Icon(Icons.undo), title: const Text('Go back to automatic'), onTap: () => Navigator.pop(d, '')),
        if (top.isEmpty) const ListTile(title: Text('No apps found')),
        for (final x in top) ListTile(key: Key('app_${x.$1}'), leading: Icon(likely(x) ? Icons.star : Icons.android, color: likely(x) ? Color(consoleOfApp(a.id).color) : null), title: Text(x.$2), subtitle: Text(x.$1), onTap: () => Navigator.pop(d, x.$1)),
      ]));
  if (pick == null) return;
  await ExtLauncher.choose(a, pick.isEmpty ? null : pick);
  if (c.mounted) snack(c, pick.isEmpty ? 'Back to automatic' : 'Games for ${consoleOfApp(a.id).short} will open in $pick');
}

/// v2.29.3: the tile's low-key Get app / Open. Dolphin → its official Play listing; NetherSX2 → the project's
/// GitHub releases page. Black Book never downloads an app (or a game) itself.
Future<void> getOrOpenApp(BuildContext c, ExtApp a) async {
  final p = ExtLauncher.pkgFor(a);
  if (p != null) {
    final r = onAndroid ? await ExtHost.open(p) : 'ok';
    if (r != 'ok' && c.mounted) snack(c, 'Could not open ${a.name}');
    return;
  }
  final s = a.getApp;
  if (s.play.isNotEmpty) { onAndroid ? await ExtHost.store(s.play) : await openUrl('https://play.google.com/store/apps/details?id=${s.play}'); } else { await openUrl(s.url); }
}

/// Scan: import what's in BlackBook/Games into the right console. External discs keep their link (never copied);
/// built-in games are copied in. Files already in the library are skipped.
Future<int> importScanned(BuildContext c, List<Map> found) async {
  var n = 0;
  final known = {for (final g in ExtStore.i.games) g.uri, for (final r in EmuStore.i.roms) ?r.uri};
  for (final f in found) {
    final name = '${f['name']}', uri = '${f['uri']}', size = (f['size'] as num?)?.toInt() ?? -1;
    final k = consoleForScan('${f['folder']}', name, size);
    if (k == null || k.later || known.contains(uri)) continue;
    if (k.id == 'psx' && extOf(name) == 'cue') continue; // the .bin gets its own cue
    try {
      if (k.external) {
        ExtStore.i.games.add(ExtGame(id: 'X${DateTime.now().microsecondsSinceEpoch}', app: k.app, name: name, uri: uri, size: size));
      } else {
        // already in the folder: hash it in place (read through, no copy kept) and link it
        final sha = await ExtHost.ch.invokeMethod<String>('hash', {'uri': uri});
        if (sha == null) continue;
        await EmuStore.i.addLinked(name, uri, size, sha, coreFor(k));
      }
      n++;
    } catch (_) {}
  }
  await ExtStore.i.save();
  return n;
}

/// v2.30.2: Dolphin didn't start the game. Offer its game list (with the folder to add there) and, with All files
/// access on, a second try with the file path.
Future<void> dolphinTrouble(BuildContext c, ExtGame g, {required bool launched, bool demo = false, bool demoAllFiles = true}) async {
  final all = demo ? demoAllFiles : await ExtHost.ch.invokeMethod<bool>('allFiles').catchError((_) => false) == true;
  final folder = GameFolders.i.path(folderFor(consoleById('gcwii'), g.name) ?? '$kGamesDir/GameCube');
  if (!c.mounted) return;
  final a = await showPanel<String>(context: c, title: 'Did ${titleOf(g.name)} start?', builder: (d) => ListView(key: const Key('dolphin_trouble'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        Text(launched ? 'You were back quickly, so Dolphin may not have opened the game.' : 'Dolphin couldn\'t be started with the game.', style: Theme.of(d).textTheme.bodySmall),
        const SizedBox(height: Space.s),
        Text('You can always play it from Dolphin\'s own game list. If it isn\'t there, add this folder in Dolphin: Settings › Paths › Game folders › +', style: Theme.of(d).textTheme.bodySmall),
        ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.folder_outlined, size: 20), title: SelectableText(folder, key: const Key('dolphin_folder'))),
        if (all && !ExtLauncher.usePath) Text('Or try again giving Dolphin the file\'s location instead of a link to it.', style: Theme.of(d).textTheme.bodySmall),
        const SizedBox(height: Space.s),
        Wrap(alignment: WrapAlignment.end, spacing: Space.s, children: [
          TextButton(key: const Key('dolphin_trouble_ok'), onPressed: () => Navigator.pop(d, 'ok'), child: const Text('It started')),
          if (all && !ExtLauncher.usePath) OutlinedButton(key: const Key('dolphin_try_path'), onPressed: () => Navigator.pop(d, 'path'), child: const Text('Try again')),
          FilledButton(key: const Key('dolphin_open_list'), onPressed: () => Navigator.pop(d, 'open'), child: const Text('Open Dolphin')),
        ]),
      ]));
  if (demo || !c.mounted) return;
  if (a == 'ok') { await whoWonLocal(c, titleOf(g.name), note: 'GameCube / Wii: ${titleOf(g.name)}'); return; }
  if (a == 'path') { ExtLauncher.usePath = true; await ExtLauncher.play(c, g); return; }
  if (a == 'open') { final p = ExtLauncher.pkgFor(extApp('dolphin')); if (p != null) await ExtHost.open(p); }
}
