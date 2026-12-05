// v2.30.1 Find games on my phone (Arcade › Folders). Looks through a folder the user picks (or Downloads, with
// All files access the user turns on), works out each file's console from its type and, where the type is shared,
// its header. Shows a checklist; Move / Copy uses the same checked copy as Add game. Local only: nothing is sent.
import 'dart:async';
import 'dart:convert' show latin1;
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'ds.dart';
import 'emu_cores.dart' show pcsxCore, extOf;
import 'emu_store.dart';
import 'ext_emu.dart';
import 'game_folders.dart';
import 'library.dart';

class FEntry {
  final String id, uri, name;
  final bool dir;
  final int size;
  final String folder; // path inside the searched folder, for showing
  const FEntry(this.id, this.uri, this.name, {this.dir = false, this.size = -1, this.folder = ''});
}

/// Where files come from: a picked folder (SAF), a plain path (Downloads with All files access), or a test fake.
abstract class FindSource {
  String get label;
  String get rootId;
  Future<List<FEntry>> children(String id);
  Future<Uint8List> read(FEntry f, int off, int len);
  Future<String?> hash(FEntry f);
}

class SafSource implements FindSource {
  final String tree;
  SafSource(this.tree);
  @override String get label => treePath(tree);
  @override String get rootId => '';
  @override Future<List<FEntry>> children(String id) async => [
        for (final m in await ExtHost.ch.invokeMethod<List>('children', {'tree': tree, if (id.isNotEmpty) 'doc': id}) ?? const [])
          FEntry('${m['doc']}', '${m['uri']}', '${m['name']}', dir: m['dir'] == true, size: (m['size'] as num?)?.toInt() ?? -1)
      ];
  @override Future<Uint8List> read(FEntry f, int off, int len) async => await ExtHost.ch.invokeMethod<Uint8List>('readChunk', {'uri': f.uri, 'off': off, 'len': len}) ?? Uint8List(0);
  @override Future<String?> hash(FEntry f) => ExtHost.ch.invokeMethod<String>('hash', {'uri': f.uri});
}

class FileSource implements FindSource {
  final String root;
  FileSource(this.root);
  @override String get label => root;
  @override String get rootId => root;
  @override Future<List<FEntry>> children(String id) async {
    final out = <FEntry>[];
    try {
      await for (final e in Directory(id).list(followLinks: false)) {
        final n = e.path.split('/').last;
        if (e is Directory) { out.add(FEntry(e.path, e.path, n, dir: true)); }
        else if (e is File) { out.add(FEntry(e.path, e.path, n, size: await e.length())); }
      }
    } catch (_) {}
    return out;
  }
  @override Future<Uint8List> read(FEntry f, int off, int len) async {
    final r = await File(f.uri).open();
    try { await r.setPosition(off); return await r.read(len); } finally { await r.close(); }
  }
  @override Future<String?> hash(FEntry f) async => (await sha1.bind(File(f.uri).openRead()).first).toString();
}

const kUnsure = 'Unsure';
const kDownloads = '/storage/emulated/0/Download';

/// One line in the checklist: a game (maybe several files: cue + bins, or discs) or a BIOS file.
class FoundGame {
  Console console;
  /// v2.30.2: the header didn't say (e.g. an .iso with no known header): listed under "Unsure" for the user to choose
  bool unsure;
  final String title;
  final List<FEntry> files;   // everything that moves
  final List<FEntry> play;    // what goes into the library (not cues)
  final String? biosFolder;   // BIOS/PS1 … for a BIOS file (not added to the library)
  String sub;           // 'GameCube' / 'Wii' for Dolphin games
  String? discTitle;
  /// v2.30.3: the cue sheet's text, for a PS1 game started through its cue (all tracks)
  String? cueText;
  bool picked = true;
  FoundGame(this.console, this.title, this.files, {List<FEntry>? play, this.biosFolder, this.sub = '', this.unsure = false}) : play = play ?? files { if (unsure) picked = false; }
  int get size => files.fold(0, (a, f) => a + (f.size < 0 ? 0 : f.size));
  bool get bios => biosFolder != null;
  String get group => bios ? 'BIOS' : unsure ? kUnsure : console.name;
}

// ───── telling what a file is ─────
String _ascii(Uint8List b, int off, int len) => off + len > b.length ? '' : latin1.decode(b.sublist(off, off + len), allowInvalid: true);
int _u32be(Uint8List b, int o) => o + 4 > b.length ? -1 : (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
int _u32le(Uint8List b, int o) => o + 4 > b.length ? -1 : b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);
const _gbLogo = [0xCE, 0xED, 0x66, 0x66, 0xCC, 0x0D, 0x00, 0x0B];
const _gbaLogo = [0x24, 0xFF, 0xAE, 0x51, 0x69, 0x9A, 0xA2, 0x21];
bool _has(Uint8List b, int o, List<int> m) { if (o + m.length > b.length) return false; for (var i = 0; i < m.length; i++) { if (b[o + i] != m[i]) return false; } return true; }

/// A BIOS dumped from the user's own console, by its usual file names and sizes. Returns its BIOS folder.
String? biosKind(String name, int size) {
  final n = name.toLowerCase();
  if (pcsxCore.bios!.knownNames.contains(n) && (size < 0 || size == pcsxCore.bios!.size)) return '$kBiosDir/PS1';
  if (RegExp(r'^scph[-_]?\d+.*\.(bin|rom)$').hasMatch(n) && size == 4 << 20) return '$kBiosDir/PS2';
  if (RegExp(r'^(ps2|bios).*\.(bin|rom)$').hasMatch(n) && size == 4 << 20) return '$kBiosDir/PS2';
  if (n == 'ipl.bin' && (size < 0 || size == 2 << 20)) return '$kBiosDir/GC';
  return null;
}

const kFindExts = {'gb', 'gbc', 'gba', 'sfc', 'smc', 'md', 'gen', 'smd', 'bin', 'img', 'iso', 'cue', 'chd', 'pbp', 'gcm', 'rvz', 'wia', 'wbfs', 'gcz', 'ciso', 'cso', 'zso', 'wad', 'rom'};

/// Console of one file: (console id, Dolphin sub-folder). null = not a game. Header checks where the type is shared.
Future<(String, String)?> sniff(String name, int size, Future<Uint8List> Function(int off, int len) read) async {
  final e = extOf(name);
  Future<Uint8List> h(int off, int len) async { try { return await read(off, len); } catch (_) { return Uint8List(0); } }
  switch (e) {
    case 'gb': case 'gbc':
      final b = await h(0x100, 0x50);
      if (!_has(b, 4, _gbLogo)) return null;
      return ((b[0x43] & 0x80) != 0 ? 'gbc' : 'gb', '');
    case 'gba':
      return _has(await h(0, 16), 4, _gbaLogo) ? ('gba', '') : null;
    case 'sfc': case 'smc':
      final cop = size > 0 && size % 1024 == 512 ? 0x200 : 0;
      for (final o in [0x7FC0, 0xFFC0, 0x40FFC0]) {
        final b = await h(o + cop, 0x20);
        if (b.length == 0x20 && ((b[0x1C] | b[0x1D] << 8) ^ (b[0x1E] | b[0x1F] << 8)) == 0xFFFF) return ('snes', '');
      }
      return null;
    case 'md': case 'gen':
      return _ascii(await h(0x100, 4), 0, 4) == 'SEGA' ? ('md', '') : null;
    case 'smd':
      return ('md', ''); // interleaved: the header isn't readable as is
    case 'rvz': case 'wia':
      final b = await h(0, 0x50);
      final m = _ascii(b, 0, 3);
      if (m != 'RVZ' && m != 'WIA') return null;
      return ('gcwii', _u32be(b, 0x48) == 2 ? 'Wii' : 'GameCube');
    case 'wbfs':
      return _ascii(await h(0, 4), 0, 4) == 'WBFS' ? ('gcwii', 'Wii') : null;
    case 'wad': return ('gcwii', 'Wii');
    case 'gcz':
      return _u32le(await h(0, 4), 0) == 0xB10BC001 || nkitName(name) ? ('gcwii', 'GameCube') : null;
    case 'ciso':
      return _ascii(await h(0, 4), 0, 4) == 'CISO' ? ('gcwii', 'GameCube') : null;
    case 'cso': case 'zso':
      final m = _ascii(await h(0, 4), 0, 4);
      return m == 'CISO' || m == 'ZISO' ? ('ps2', '') : null;
    case 'chd':
      if (_ascii(await h(0, 8), 0, 8) != 'MComprHD') return null;
      return (size > 900 << 20 ? 'ps2' : 'psx', ''); // CD-sized: PS1; DVD-sized: PS2
    case 'pbp':
      return _ascii(await h(0, 4), 1, 3) == 'PBP' ? ('psx', '') : null;
    case 'gcm': case 'iso': case 'bin': case 'img':
      final d = await h(0, 0x204);
      final wii = _u32be(d, 0x18) == 0x5D1C9EA3;
      if (_u32be(d, 0x1C) == 0xC2339F3D) return ('gcwii', 'GameCube');
      if (wii) return ('gcwii', 'Wii');
      // v2.30.2: NKit images (marker at 0x200, or .nkit in the name) and discs whose magic is missing but which
      // start with a 6-character game ID (e.g. GM4E01) as every GameCube / Wii disc header does
      if (e != 'bin' && e != 'img') {
        if (_ascii(d, 0x200, 4) == 'NKIT' || nkitName(name)) return ('gcwii', 'GameCube');
        if (gameId(d)) return ('gcwii', 'GameCube');
      }
      if (e == 'gcm') return null;
      if (e != 'iso' && _ascii(await h(0x100, 4), 0, 4) == 'SEGA') return ('md', '');
      // PlayStation: 'PLAYSTATION' in the system area. 2048-byte sectors (iso) or raw 2352-byte (bin/img).
      for (final (ss, skip) in [(2048, 0), (2352, 24)]) {
        final pvd = await h(16 * ss + skip, 2048);
        if (_ascii(pvd, 1, 5) != 'CD001' || !_ascii(pvd, 8, 32).startsWith('PLAYSTATION')) continue;
        return (await _isPs2(pvd, ss, skip, h) || size > 900 << 20 ? 'ps2' : 'psx', '');
      }
      return null;
  }
  return null;
}

bool nkitName(String name) => RegExp(r'\.nkit\.(iso|gcz)$', caseSensitive: false).hasMatch(name);

/// GameCube / Wii disc header: game ID at 0 = 6 upper-case letters or digits, then disc number and version bytes.
/// The first letter is a system code (G GameCube, D demo, R / S Wii, …) so a blank or text file doesn't match.
bool gameId(Uint8List d) {
  if (d.length < 8) return false;
  final id = _ascii(d, 0, 6);
  return RegExp(r'^[GDPURSWH][A-Z0-9]{3}[A-Z0-9]{2}$').hasMatch(id) && d[6] < 8;
}

/// PS2 discs boot with BOOT2 in SYSTEM.CNF (PS1 discs say BOOT).
Future<bool> _isPs2(Uint8List pvd, int ss, int skip, Future<Uint8List> Function(int, int) h) async {
  final lba = _u32le(pvd, 156 + 2), len = _u32le(pvd, 156 + 10);
  if (lba <= 0) return false;
  final dir = await h(lba * ss + skip, len.clamp(0, 2048));
  var o = 0;
  while (o < dir.length) {
    final rl = dir[o];
    if (rl == 0) break;
    final nl = o + 32 < dir.length ? dir[o + 32] : 0;
    final n = _ascii(dir, o + 33, nl).toUpperCase();
    if (n.startsWith('SYSTEM.CNF')) {
      final t = await h(_u32le(dir, o + 2) * ss + skip, 256);
      return latin1.decode(t, allowInvalid: true).toUpperCase().contains('BOOT2');
    }
    o += rl;
  }
  return false;
}

/// FILE "x.bin" lines of a cue sheet.
List<String> cueFiles(String cue) => [for (final m in RegExp(r'^\s*FILE\s+"?([^"\r\n]+?)"?\s+\w+\s*$', multiLine: true, caseSensitive: false).allMatches(cue)) m.group(1)!.trim()];

// ───── the search ─────
enum FindState { idle, scanning, done }

class FindGames extends ChangeNotifier {
  static final i = FindGames();
  FindState state = FindState.idle;
  String where = '', now = '';
  int dirs = 0, files = 0;
  bool _stop = false;
  List<FoundGame> found = [];
  int skippedHave = 0, skippedDup = 0;
  FindSource? src;

  void cancel() { _stop = true; }
  void changed() => notifyListeners();

  /// v2.30.3 battery: the search waits while Black Book is in the background and carries on when it's back.
  Future<void> _whileAway() async {
    AppLifecycleState? b;
    try { b = WidgetsBinding.instance.lifecycleState; } catch (_) { return; } // no app around (tests)
    if (b != AppLifecycleState.paused && b != AppLifecycleState.hidden) return;
    final back = Completer<void>();
    final l = AppLifecycleListener(onResume: () { if (!back.isCompleted) back.complete(); });
    await back.future;
    l.dispose();
  }
  void reset() { state = FindState.idle; found = []; notifyListeners(); }

  /// Walk [s] (all subfolders), sort out what each file is, group cues and discs, drop what's already in the
  /// library or found twice (same SHA-1; only files of a matching size are hashed).
  Future<void> run(FindSource s, {Set<String> haveIds = const {}, Set<String> haveUris = const {}, Set<int> haveSizes = const {}, Set<String> haveShas = const {}, int maxFiles = 50000}) async {
    src = s; where = s.label; dirs = 0; files = 0; _stop = false; found = []; skippedHave = 0; skippedDup = 0;
    state = FindState.scanning; notifyListeners();
    final byDir = <String, List<FEntry>>{};
    final queue = <(String, String)>[(s.rootId, '')];
    while (queue.isNotEmpty && !_stop && files < maxFiles) {
      await _whileAway();
      final (id, rel) = queue.removeAt(0);
      now = rel.isEmpty ? s.label : rel; dirs++; notifyListeners();
      for (final e in await s.children(id)) {
        if (e.dir) {
          final l = e.name.toLowerCase();
          if (l == 'blackbook' || l.startsWith('.') || (rel.isEmpty && l == 'android')) continue; // already in BlackBook / app data
          queue.add((e.id, rel.isEmpty ? e.name : '$rel/${e.name}'));
        } else {
          files++;
          if (kFindExts.contains(extOf(e.name)) && !haveUris.contains(e.uri)) (byDir[rel] ??= []).add(FEntry(e.id, e.uri, e.name, size: e.size, folder: rel));
        }
      }
    }
    final out = <FoundGame>[];
    for (final list in byDir.values) {
      if (_stop) break;
      final used = <String>{};
      // cue sheets first: they take their bins with them
      for (final c in list.where((f) => extOf(f.name) == 'cue')) {
        final text = latin1.decode(await s.read(c, 0, 16384), allowInvalid: true);
        final names = cueFiles(text).map((n) => n.split(RegExp(r'[\\/]')).last.toLowerCase()).toList();
        final bins = [for (final n in names) ...list.where((f) => f.name.toLowerCase() == n)];
        if (bins.isEmpty) continue;
        final k = await sniff(bins.first.name, bins.first.size, (o, l) => s.read(bins.first, o, l));
        final con = consoleById(k?.$1 == 'ps2' ? 'ps2' : 'psx');
        used..add(c.id)..addAll(bins.map((b) => b.id));
        out.add(FoundGame(con, titleOf(c.name), [c, ...bins], play: con.external ? [c] : [bins.first])..cueText = con.external ? null : text);
      }
      for (final f in list.where((f) => !used.contains(f.id))) {
        if (_stop) break;
        now = f.name; notifyListeners();
        final b = biosKind(f.name, f.size);
        if (b != null) { out.add(FoundGame(consoleById(b.endsWith('PS1') ? 'psx' : b.endsWith('PS2') ? 'ps2' : 'gcwii'), f.name, [f], biosFolder: b)); continue; }
        if (extOf(f.name) == 'cue') continue;
        final k = await sniff(f.name, f.size, (o, l) => s.read(f, o, l));
        if (k == null) {
          // v2.30.2: an .iso with no header we know isn't dropped: its folder's console, else Unsure
          if (extOf(f.name) != 'iso') continue;
          final byFolder = consoleOfFolder(f.folder);
          final con = byFolder ?? consoleById(f.size > 900 << 20 ? 'ps2' : 'gcwii');
          out.add(FoundGame(con, titleOf(f.name), [f], unsure: byFolder == null, sub: con.id == 'gcwii' ? (f.folder.toLowerCase().split('/').contains('wii') ? 'Wii' : 'GameCube') : ''));
          continue;
        }
        out.add(FoundGame(consoleById(k.$1), titleOf(f.name), [f], sub: k.$2));
      }
    }
    // multi-disc: "(Disc 1)", "(Disc 2)" of one title become one line, moved into their own folder
    final discs = <String, List<FoundGame>>{};
    for (final g in out.where((g) => !g.bios && g.console.id == 'psx' && discNo(g.files.last.name) != null)) { (discs['${g.files.first.folder}|${g.title}'] ??= []).add(g); }
    for (final l in discs.values.where((l) => l.length > 1)) {
      l.sort((a, b) => discNo(a.files.last.name)!.compareTo(discNo(b.files.last.name)!));
      final g = FoundGame(l.first.console, l.first.title, [for (final x in l) ...x.files], play: [for (final x in l) ...x.play])..discTitle = l.first.title;
      out.removeWhere(l.contains); out.add(g);
    }
    // same file twice, or already in the library: compare SHA-1, only for files whose size matches another
    final sizes = <int, int>{};
    for (final g in out) { sizes[g.size] = (sizes[g.size] ?? 0) + 1; }
    final seen = <String>{};
    final keep = <FoundGame>[];
    for (final g in out) {
      if (_stop) break;
      if (g.size > 0 && (sizes[g.size]! > 1 || haveSizes.contains(g.size))) {
        now = 'Checking ${g.play.first.name}'; notifyListeners();
        final h = await s.hash(g.play.first);
        if (h != null) {
          if (haveIds.contains(h.substring(0, 16)) || haveShas.contains(h)) { skippedHave++; continue; }
          if (!seen.add(h)) { skippedDup++; continue; }
        }
      }
      keep.add(g);
    }
    int rank(FoundGame g) => g.bios ? 999 : g.unsure ? 998 : kConsoles.indexOf(g.console);
    keep.sort((a, b) => a.group == b.group ? a.title.toLowerCase().compareTo(b.title.toLowerCase()) : rank(a).compareTo(rank(b)));
    found = keep;
    state = FindState.done; now = _stop ? 'Stopped' : ''; notifyListeners();
  }

  Map<String, List<FoundGame>> get groups { final m = <String, List<FoundGame>>{}; for (final g in found) { (m[g.group] ??= []).add(g); } return m; }
}

/// A console named by any folder on the way ("Games/GameCube/…", "roms/PS2"): GameCube, Wii, PS2, PS1 …
Console? consoleOfFolder(String folder) {
  const names = {'gamecube': 'gcwii', 'gc': 'gcwii', 'wii': 'gcwii', 'ngc': 'gcwii', 'ps2': 'ps2', 'playstation 2': 'ps2', 'ps1': 'psx', 'psx': 'psx', 'playstation': 'psx'};
  for (final p in folder.toLowerCase().split('/').reversed) { final id = names[p.trim()]; if (id != null) return consoleById(id); }
  return null;
}

/// What's already in the library, for skipping.
({Set<String> ids, Set<String> uris, Set<int> sizes, Set<String> shas}) libraryKeys() => (
      ids: {for (final r in EmuStore.i.roms) r.id},
      uris: {for (final r in EmuStore.i.roms) ?r.uri, for (final g in ExtStore.i.games) g.uri},
      sizes: {for (final r in EmuStore.i.roms) r.bytes, for (final g in ExtStore.i.games) g.size},
      shas: {for (final g in ExtStore.i.games) ?g.sha},
    );

/// Folder inside BlackBook for a found line.
String targetFolder(FoundGame g) {
  if (g.bios) return g.biosFolder!;
  if (g.console.id == 'gcwii') return '$kGamesDir/${g.sub.isEmpty ? 'GameCube' : g.sub}';
  return folderFor(g.console, g.files.first.name, discTitle: g.discTitle)!;
}

/// Move (or copy) the picked lines into BlackBook with the checked copy, then add them to the library.
/// Returns (added, originals left behind).
Future<(int, int)> moveFound(List<FoundGame> picked, {required bool move, void Function(String)? onFile, void Function(FoundGame, String)? onError}) async {
  final gf = GameFolders.i;
  var n = 0, left = 0;
  for (final g in picked) {
    final folder = targetFolder(g);
    final moved = <String, Map>{};
    try {
      for (final f in g.files) {
        onFile?.call(f.name);
        final m = await gf.moveIn(f.uri, folder, f.name, delete: move);
        moved[f.id] = m;
        if (move && m['deleted'] != true) left++;
      }
      if (!g.bios && g.cueText != null && g.discTitle == null && !g.console.external) {
        // v2.30.3: a PS1 cue (one or many tracks): one game, started through the cue with every track
        final bins = g.files.where((f) => extOf(f.name) != 'cue').toList();
        final cueF = g.files.firstWhere((f) => extOf(f.name) == 'cue');
        final names = cueFiles(g.cueText!);
        final tracks = <String, String>{};
        for (final b in bins) { final n = names.firstWhere((x) => x.split(RegExp(r'[\\/]')).last.toLowerCase() == b.name.toLowerCase(), orElse: () => b.name); tracks[n] = '${moved[b.id]!['uri']}'; }
        final m = moved[bins.first.id]!;
        await EmuStore.i.addLinkedCue(cueF.name, g.cueText!, tracks, bins.fold<int>(0, (a, b) => a + (b.size < 0 ? 0 : b.size)), '${m['sha']}', coreFor(g.console), cueUri: '${moved[cueF.id]!['uri']}');
      } else if (!g.bios) {
        for (final p in g.play) {
          final m = moved[p.id]!;
          if (g.console.external) {
            ExtStore.i.games.add(ExtGame(id: 'X${DateTime.now().microsecondsSinceEpoch}', app: g.console.app, name: p.name, uri: '${m['uri']}', size: (m['size'] as num).toInt(), sha: '${m['sha']}'));
          } else {
            await EmuStore.i.addLinked(p.name, '${m['uri']}', (m['size'] as num).toInt(), '${m['sha']}', coreFor(g.console));
          }
        }
      }
      n++;
    } catch (e) { onError?.call(g, friendlyError(e)); }
  }
  await ExtStore.i.save();
  return (n, left);
}

String mb(int b) => b >= 1 << 30 ? '${(b / (1 << 30)).toStringAsFixed(1)} GB' : '${(b / (1 << 20)).toStringAsFixed(b < 10 << 20 ? 1 : 0)} MB';

// ───── the panel ─────
Future<void> findGamesPanel(BuildContext c, {bool demo = false}) async {
  final f = FindGames.i;
  if (!demo && f.state == FindState.done && f.found.isEmpty) f.reset();
  await showPanel(context: c, title: 'Find games on my phone', size: PanelSize.full, builder: (d) => ListenableBuilder(listenable: f, builder: (d, _) {
        final t = Theme.of(d).textTheme;
        if (f.state == FindState.idle) {
          return ListView(key: const Key('find_start'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
            Text('Black Book looks through a folder for games and BIOS files from your own consoles, and shows you what it found. Nothing leaves your phone.', style: t.bodySmall),
            const SizedBox(height: Space.m),
            FilledButton.icon(key: const Key('find_downloads'), onPressed: () => _scanDownloads(d), icon: const Icon(Icons.download_outlined, size: 18), label: const Text('Scan Downloads')),
            const SizedBox(height: Space.s),
            OutlinedButton.icon(key: const Key('find_folder'), onPressed: () => _scanPicked(d), icon: const Icon(Icons.folder_open, size: 18), label: const Text('Choose a folder to search')),
            const SizedBox(height: Space.s),
            Text('Android doesn\'t let apps pick the whole of Internal storage or the Download folder itself in the folder picker. Pick a folder inside them (for example Download › Games), or use Scan Downloads.', style: t.bodySmall),
          ]);
        }
        if (f.state == FindState.scanning) {
          return ListView(key: const Key('find_progress'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
            Text('Searching ${f.where}', style: t.titleSmall),
            const SizedBox(height: Space.s),
            const LinearProgressIndicator(),
            const SizedBox(height: Space.s),
            Text('${f.dirs} folder${f.dirs == 1 ? '' : 's'} · ${f.files} file${f.files == 1 ? '' : 's'} looked at', style: t.bodySmall),
            Text(f.now, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
            const SizedBox(height: Space.s),
            Text('You can close this panel: the search carries on.', style: t.bodySmall),
            Align(alignment: Alignment.centerLeft, child: TextButton(key: const Key('find_cancel'), onPressed: f.cancel, child: const Text('Cancel'))),
          ]);
        }
        return _results(d, f, demo);
      }));
}

Widget _results(BuildContext d, FindGames f, bool demo) {
  final t = Theme.of(d).textTheme, gf = GameFolders.i;
  final g = f.groups;
  final sel = f.found.where((x) => x.picked).toList();
  final skipped = [if (f.skippedHave > 0) '${f.skippedHave} already in Black Book', if (f.skippedDup > 0) '${f.skippedDup} duplicate${f.skippedDup == 1 ? '' : 's'}'];
  return Column(key: const Key('find_results'), children: [
    Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s), children: [
      Text(f.found.isEmpty ? 'No new games found in ${f.where}.' : 'Found ${f.found.length} in ${f.where}${f.now == 'Stopped' ? ' (stopped early)' : ''}.', style: t.bodySmall),
      if (skipped.isNotEmpty) Text('Skipped ${skipped.join(' and ')}.', style: t.bodySmall),
      for (final MapEntry(key: name, value: list) in g.entries) ...[
        const SizedBox(height: Space.s),
        Row(children: [
          Expanded(child: Text('$name · ${list.length} · ${mb(list.fold(0, (a, x) => a + x.size))}', style: t.titleSmall)),
          TextButton(key: Key('find_all_$name'), onPressed: name == kUnsure ? null : () { final all = list.every((x) => x.picked); for (final x in list) { x.picked = !all; } f.changed(); }, child: Text(name == kUnsure ? 'Choose each' : list.every((x) => x.picked) ? 'Select none' : 'Select all')),
        ]),
        for (final x in list)
          ListTile(key: Key('find_item_${x.title}'), dense: true, contentPadding: EdgeInsets.zero, visualDensity: VisualDensity.compact,
              leading: Checkbox(value: x.picked, onChanged: x.unsure ? null : (v) { x.picked = v ?? false; f.changed(); }),
              title: Text(x.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: x.unsure ? Text('${mb(x.size)} · not sure which console. Tap to choose', maxLines: 1, overflow: TextOverflow.ellipsis) : Text([mb(x.size), if (x.files.length > 1) '${x.files.length} files', if (x.discTitle != null) '${x.play.length} discs', if (x.sub.isNotEmpty) x.sub, x.files.first.folder.isEmpty ? 'top folder' : x.files.first.folder].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () async {
                if (!x.unsure) { x.picked = !x.picked; f.changed(); return; }
                final k = await pickConsole(d, x.files.first.name, [for (final k in kConsoles) if (!k.later && (k.external || k.id == 'psx')) k]);
                if (k == null) return;
                x..console = k..unsure = false..picked = true..sub = k.id == 'gcwii' ? 'GameCube' : '';
                f.changed();
              }),
      ],
    ])),
    Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: !gf.ready && !demo
        ? Row(children: [Expanded(child: Text('Set up your BlackBook folder first, so the games have somewhere to go.', style: t.bodySmall)), TextButton(onPressed: () async { await gf.setUp(); f.changed(); }, child: const Text('Choose folder'))])
        : Row(children: [
            TextButton(key: const Key('find_again'), onPressed: f.reset, child: const Text('Search again')),
            const Spacer(),
            OutlinedButton(key: const Key('find_copy'), onPressed: sel.isEmpty ? null : () => _go(d, sel, false, demo), child: const Text('Copy')),
            const SizedBox(width: Space.s),
            FilledButton(key: const Key('find_move'), onPressed: sel.isEmpty ? null : () => _go(d, sel, true, demo), child: Text('Move ${sel.length}')),
          ])),
  ]);
}

Future<void> _go(BuildContext d, List<FoundGame> sel, bool move, bool demo) async {
  if (demo) return;
  if (!await GameFolders.i.usable(d) || !d.mounted) return;
  snack(d, '${move ? 'Moving' : 'Copying'} ${sel.length} into BlackBook…');
  String? err;
  final (n, left) = await moveFound(sel, move: move, onError: (g, m) => err ??= '${g.title}: $m');
  FindGames.i..found.removeWhere((x) => sel.contains(x))..changed();
  if (d.mounted) snack(d, '${move ? 'Moved' : 'Copied'} $n into BlackBook${left > 0 ? '. $left original${left == 1 ? '' : 's'} couldn\'t be removed: delete ${left == 1 ? 'it' : 'them'} in your Files app if you like' : ''}.${err == null ? '' : ' $err'}');
}

Future<void> _start(FindSource s) { final k = libraryKeys(); return FindGames.i.run(s, haveIds: k.ids, haveUris: k.uris, haveSizes: k.sizes, haveShas: k.shas); }

Future<void> _scanPicked(BuildContext d) async {
  final t = await ExtHost.ch.invokeMethod<String>('tree', {'hint': 'Download'});
  if (t == null) { if (d.mounted) snack(d, 'No folder chosen. If Use this folder was greyed out, pick a folder inside it instead.'); return; }
  unawaited(_start(SafSource(t)));
}

/// Scan Downloads: asks for All files access only now, explains why, and falls back to the folder picker.
Future<void> _scanDownloads(BuildContext d) async {
  if (await ExtHost.ch.invokeMethod<bool>('allFiles') ?? false) { unawaited(_start(FileSource(kDownloads))); return; }
  if (!d.mounted) return;
  final go = await showPanel<bool>(context: d, title: 'Allow Black Book to look in Downloads', builder: (p) => ListView(key: const Key('allfiles_ask'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        Text('To search Downloads, Android needs you to turn on All files access for Black Book. Black Book only uses it to find game and BIOS files and move the ones you pick into BlackBook. Everything else still goes through the folders you choose. You can turn it off again in Settings.', style: Theme.of(p).textTheme.bodySmall),
        const SizedBox(height: Space.m),
        Row(children: [
          TextButton(key: const Key('allfiles_no'), onPressed: () => Navigator.pop(p, false), child: const Text('Pick a folder instead')),
          const Spacer(),
          FilledButton(key: const Key('allfiles_yes'), onPressed: () => Navigator.pop(p, true), child: const Text('Open settings')),
        ]),
      ]));
  if (go == true) {
    final back = Completer<void>();
    final l = AppLifecycleListener(onResume: () { if (!back.isCompleted) back.complete(); });
    final opened = await ExtHost.ch.invokeMethod<bool>('askAllFiles') ?? false;
    if (opened) await back.future.timeout(const Duration(minutes: 5), onTimeout: () {});
    l.dispose();
    if (await ExtHost.ch.invokeMethod<bool>('allFiles') ?? false) { unawaited(_start(FileSource(kDownloads))); return; }
  }
  if (!d.mounted) return;
  snack(d, 'No problem. Pick a folder inside Download to search instead.');
  await _scanPicked(d);
}
