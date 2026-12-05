import 'dart:async';
// v2.29.4 The BlackBook folder: one shared folder (Internal storage/BlackBook) the user grants once, so other
// emulators (NetherSX2, Dolphin) can reach the games too. Inside: Games/<console>, BIOS/{PS1,PS2,GC} and Received.
// Added games are moved in (copied, checked, then the original removed when allowed). Nothing is ever downloaded;
// BIOS/ is only for dumps from the user's own console.
import 'dart:io' show Platform;
import 'package:flutter/services.dart' show PlatformException;
import 'emu_store.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'ds.dart';
import 'ext_emu.dart';
import 'library.dart';
import 'find_games.dart';

/// Console id → folder under Games. GameCube and Wii share the Dolphin console but get a folder each.
const kGameFolders = {'gb': 'GB', 'gbc': 'GBC', 'gba': 'GBA', 'snes': 'SNES', 'md': 'MegaDrive', 'psx': 'PS1', 'ps2': 'PS2', 'gc': 'GameCube', 'wii': 'Wii'};
const kGamesDir = 'Games', kBiosDir = 'BIOS', kReceivedDir = 'Received';
const kBiosFolders = ['PS1', 'PS2', 'GC'];
List<String> folderPaths() => [for (final f in kGameFolders.values) '$kGamesDir/$f', for (final b in kBiosFolders) '$kBiosDir/$b', kReceivedDir];

/// Folder (inside BlackBook) for a game. GameCube/Wii by file type; a multi-disc game gets its own subfolder.
String? folderFor(Console k, String fileName, {String? discTitle}) {
  String? f;
  if (k.id == 'gcwii') { final e = fileName.toLowerCase().split('.').last; f = const {'wbfs', 'wad'}.contains(e) ? 'Wii' : 'GameCube'; }
  else { f = kGameFolders[k.id]; }
  if (f == null) return null;
  final sub = discTitle == null ? '' : '/${discTitle.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}';
  return '$kGamesDir/$f$sub';
}

/// Console a scanned file belongs to: its folder decides; otherwise the file type.
Console? consoleForScan(String folder, String name, int size) {
  final top = folder.split('/').first;
  for (final e in kGameFolders.entries) {
    if (e.value.toLowerCase() == top.toLowerCase()) return consoleById(e.key == 'gc' || e.key == 'wii' ? 'gcwii' : e.key);
  }
  final c = detectConsoles(name, size);
  return c.length == 1 ? c.first : null;
}

/// Readable path for a folder tree: "primary:BlackBook" → "/storage/emulated/0/BlackBook".
String treePath(String tree) {
  final id = Uri.decodeComponent(tree.split('/tree/').last.split('/').first);
  final (vol, rel) = id.contains(':') ? (id.split(':').first, id.split(':').skip(1).join(':')) : ('primary', id);
  final base = vol == 'primary' ? '/storage/emulated/0' : '/storage/$vol';
  return rel.isEmpty ? base : '$base/$rel';
}

/// If the picked folder is BlackBook itself, use it; otherwise make (or reuse) BlackBook inside it.
/// v2.30.4: "BlackBook", "Black Book", "black_book" … all count as the BlackBook folder.
bool isBlackBookName(String n) => n.toLowerCase().replaceAll(RegExp(r'[\s_\-.]'), '') == 'blackbook';
bool _isPart(String n) => const {'games', 'bios', 'received'}.contains(n.toLowerCase());

/// Root from the tree name alone (used when the folder can't be listed).
String baseFor(String tree) => isBlackBookName(treePath(tree).split('/').last) ? '' : 'BlackBook';

/// v2.30.4: where the root goes in a picked folder. It IS the root if it's named BlackBook or already holds
/// Games / BIOS / Received; a BlackBook folder already inside it is reused; only a plain parent gets a new BlackBook.
String pickBase(String tree, List<String> childDirs) {
  if (isBlackBookName(treePath(tree).split('/').last) || childDirs.any(_isPart)) return '';
  for (final n in childDirs) { if (isBlackBookName(n)) return n; }
  return 'BlackBook';
}

/// File operations for Tidy up (a hook so tests can run it without a phone).
class TidyOps {
  Future<List<Map>> kids(String doc) async => [for (final m in await ExtHost.ch.invokeMethod<List>('children', {'tree': GameFolders.i.tree, 'doc': doc}) ?? const []) m as Map];
  Future<String?> find(String relPath) => ExtHost.ch.invokeMethod<String>('findRel', {'tree': GameFolders.i.tree, 'path': relPath});
  Future<String?> hash(String uri) => ExtHost.ch.invokeMethod<String>('hash', {'uri': uri});
  Future<Map> copy(String src, String folder, String name, bool delete) async => (await ExtHost.ch.invokeMethod<Map>('importTo', {'tree': GameFolders.i.tree, 'path': folder, 'name': name, 'src': src, 'delete': delete}))!;
  Future<Map> adopt(String uri) async => (await ExtHost.ch.invokeMethod<Map>('adopt', {'uri': uri}))!;
  Future<String?> moveWithin(String doc, String parent, String folder) => ExtHost.ch.invokeMethod<String>('moveWithin', {'tree': GameFolders.i.tree, 'doc': doc, 'parent': parent, 'path': folder});
  Future<bool> del(String uri) async => await ExtHost.ch.invokeMethod<bool>('deleteDoc', {'uri': uri}) ?? false;
}

/// v2.30.4: the document id behind any form of address: a document or tree URI, or a plain file path.
String? docIdOf(String src) {
  if (src.startsWith('content:')) {
    if (!src.startsWith('content://com.android.externalstorage.documents/')) return null; // media / downloads ids say nothing about the place
    if (src.contains('/document/')) return Uri.decodeComponent(src.split('/document/').last.split('?').first);
    if (src.contains('/tree/')) return Uri.decodeComponent(src.split('/tree/').last.split('/').first);
    return null; // e.g. a media id: can't tell where it lives
  }
  var p = src.startsWith('file://') ? Uri.decodeComponent(src.substring(7)) : src;
  p = p.replaceFirst(RegExp(r'^/(sdcard|storage/self/primary)(?=/|$)'), '/storage/emulated/0');
  final m = RegExp(r'^/storage/emulated/0/?(.*)$').firstMatch(p);
  if (m != null) return 'primary:${m[1]}';
  final v = RegExp(r'^/storage/([^/]+)/?(.*)$').firstMatch(p);
  return v == null ? null : '${v[1]}:${v[2]}';
}

/// "Game (1).iso" → "Game.iso" (Android's name for a second copy).
String baseCopyName(String n) => n.replaceFirst(RegExp(r' \(\d+\)(?=\.[^.]+$|$)'), '');

/// Where a source sits inside the BlackBook root (path under it, matched ignoring case), or null if outside.
String? relInRoot(String src, String rootId) {
  final id = docIdOf(src); if (id == null) return null;
  final a = id.toLowerCase(), r = rootId.toLowerCase();
  return a.startsWith('$r/') ? id.substring(rootId.length + 1) : null;
}

class TidyResult { int moved = 0, dupes = 0, kept = 0; bool removedInner = false; }

class GameFolders extends ChangeNotifier {
  static final i = GameFolders();
  static const _k = 'bb_folders_v2294';
  String tree = '', base = '';
  bool granted = true;  // false after a reinstall, if the grant was taken away, or the folder moved / went
  /// v2.30.4: 'ok', 'nogrant' (reinstall), 'missing' (the folder was moved, renamed or deleted), 'readonly'
  String state = 'ok';
  /// Test hook for the native folder check.
  static Future<String> Function(String tree)? stateHook;
  Future<String> treeState() async { try { return stateHook != null ? await stateHook!(tree) : await ExtHost.ch.invokeMethod<String>('treeState', {'tree': tree}) ?? 'missing'; } catch (_) { return 'missing'; } }

  /// v2.30.4: before any folder operation. True when the folder is there and writable; otherwise the plain
  /// "moved or gone" panel opens the picker, and games are re-linked under the new folder.
  Future<bool> usable(BuildContext c) async {
    if (!onAndroid || tree.isEmpty) return ready;
    state = await treeState();
    granted = state == 'ok';
    notifyListeners();
    if (granted) return true;
    if (!c.mounted) return false;
    return folderGonePanel(c);
  }
  bool asked = false;   // the first-run panel has been shown
  bool get ready => tree.isNotEmpty && granted;
  /// Where BlackBook is on the phone (for showing to the user).
  String get root => tree.isEmpty ? '/storage/emulated/0/BlackBook' : base.isEmpty ? treePath(tree) : '${treePath(tree)}/$base';
  String rel(String sub) => base.isEmpty ? sub : '$base/$sub';
  /// The BlackBook folder's document id, from the tree URI (e.g. "primary:BlackBook"), never from a display name.
  String get rootDocId { final id = Uri.decodeComponent(tree.split('/tree/').last.split('/').first); return base.isEmpty ? id : '$id/$base'; }
  int relinked = 0, lost = 0;

  /// Games whose document lives under [oldRoot] are looked up by the same path under the new folder. A link that
  /// still works is kept. Returns how many were re-linked. Native lookups can be swapped in tests ([findHook]).
  static Future<String?> Function(String tree, String path)? findHook;
  static Future<bool> Function(String uri)? existsHook;
  void changed() => notifyListeners();
  static TidyOps? tidyHook;
  TidyOps get _ops => tidyHook ?? TidyOps();

  /// v2.30.4: a BlackBook folder inside the root that holds Games / BIOS / Received (left by the old nesting bug). Its child map, or null.
  Future<Map?> nested() async {
    try {
      for (final m in await _ops.kids(rootDocId)) {
        if (m['dir'] == true && isBlackBookName('${m['name']}') && (await _ops.kids('${m['doc']}')).any((k) => k['dir'] == true && _isPart('${k['name']}'))) return m;
      }
    } catch (_) {}
    return null;
  }

  /// v2.30.4 Tidy up: move everything in the inner BlackBook into the outer one. Verified moves (copy, SHA-1 check, then
  /// delete); a file already there with the same SHA-1 is a duplicate (inner copy removed); a different file with the same
  /// name is never overwritten (left where it is). Empty inner folders are removed. Library links follow the moved files.
  Future<TidyResult> tidy(Map inner) async {
    final o = _ops, r = TidyResult();
    Future<bool> walk(String doc, String relDir) async { // true if the folder ended up empty
      var empty = true;
      for (final k in await o.kids(doc)) {
        final name = '${k['name']}', p = relDir.isEmpty ? name : '$relDir/$name', u = '${k['uri']}';
        if (k['dir'] == true) {
          if (await walk('${k['doc']}', p)) { if (!await o.del(u)) empty = false; } else { empty = false; }
          continue;
        }
        final there = await o.find(rel(p));
        if (there != null) {
          final a = await o.hash(u), b = await o.hash(there);
          if (a != null && a == b) { if (await o.del(u)) { r.dupes++; _swapUri(u, there); continue; } }
          r.kept++; empty = false; continue;
        }
        try {
          final m = await o.copy(u, rel(relDir), name, true);
          r.moved++; _swapUri(u, '${m['uri']}');
          if (m['deleted'] != true) empty = false;
        } catch (_) { r.kept++; empty = false; }
      }
      return empty;
    }
    if (await walk('${inner['doc']}', '')) r.removedInner = await o.del('${inner['uri']}');
    await EmuStore.i.save(); await ExtStore.i.save();
    return r;
  }

  void _swapUri(String from, String to) {
    for (final r in EmuStore.i.roms) {
      if (r.uri == from) r.uri = to;
      for (final e in r.tracks.entries.toList()) { if (e.value == from) r.tracks[e.key] = to; }
    }
    final ex = ExtStore.i.games;
    for (var i = 0; i < ex.length; i++) { final g = ex[i]; if (g.uri == from) ex[i] = ExtGame(id: g.id, app: g.app, name: g.name, uri: to, size: g.size, plays: g.plays, played: g.played, sha: g.sha); }
  }

  Future<int> relink(String oldRoot) async {
    Future<bool> exists(String u) async { try { return existsHook != null ? await existsHook!(u) : await ExtHost.ch.invokeMethod<bool>('docExists', {'uri': u}) ?? false; } catch (_) { return false; } }
    Future<String?> find(String p) async { try { return findHook != null ? await findHook!(tree, p) : await ExtHost.ch.invokeMethod<String>('findRel', {'tree': tree, 'path': p}); } catch (_) { return null; } }
    String? relOf(String uri) {
      if (!uri.contains('/document/')) return null;
      final id = Uri.decodeComponent(uri.split('/document/').last);
      return id.startsWith('$oldRoot/') ? id.substring(oldRoot.length + 1) : null;
    }
    var n = 0;
    lost = 0;
    final st = EmuStore.i, ex = ExtStore.i;
    for (final r in st.roms) {
      final u = r.uri; if (u == null) continue;
      final p = relOf(u); if (p == null || await exists(u)) continue;
      final nu = await find(rel(p));
      if (nu != null) { r.uri = nu; r.present = true; n++; } else { lost++; }
      final tr = {for (final e in r.tracks.entries) e.key: e.value};
      for (final e in tr.entries) { final q = relOf(e.value); if (q == null) continue; final v = await find(rel(q)); if (v != null) r.tracks[e.key] = v; }
    }
    for (var i = 0; i < ex.games.length; i++) {
      final g = ex.games[i]; final p = relOf(g.uri); if (p == null || await exists(g.uri)) continue;
      final nu = await find(rel(p));
      if (nu != null) { ex.games[i] = ExtGame(id: g.id, app: g.app, name: g.name, uri: nu, size: g.size, plays: g.plays, played: g.played, sha: g.sha); n++; } else { lost++; }
    }
    if (n > 0) { await st.save(); await ex.save(); }
    return n;
  }
  String path(String sub) => '$root/$sub';

  Future<void> load({bool check = true}) async {
    try {
      final p = await SharedPreferences.getInstance();
      tree = p.getString('$_k.tree') ?? p.getString('bb_folders_v2293.tree') ?? '';
      base = p.getString('$_k.base') ?? (tree.isEmpty ? '' : (p.getString('$_k.tree') == null ? 'BlackBook' : baseFor(tree)));
      asked = p.getBool('$_k.asked') ?? false;
      if (check && tree.isNotEmpty && onAndroid) { state = await treeState(); granted = state == 'ok'; }
    } catch (_) {}
    notifyListeners();
  }
  /// v2.31.4 one-time repair: files on disk named "Game.ext (N)" (a SAF clash suffix after the extension) are renamed
  /// back when the clean name is free, and every library entry is re-pointed at the real document.
  bool repaired = false;
  Future<Map<String, String>> repairOnce({bool force = false, Future<List> Function()? hook, Future<String?> Function(String uri, int size)? resolveHook}) async {
    final p = await SharedPreferences.getInstance();
    if (!force && (p.getBool('bb_repair_v2314') ?? false)) return {};
    final moved = <String, String>{};
    try {
      for (final m in await (hook ?? () async => await ExtHost.ch.invokeMethod<List>('repairNames', {'tree': tree, 'path': rel(kGamesDir)}) ?? const [])()) {
        moved['${(m as Map)['old']}'] = '${m['new']}';
      }
    } catch (_) {}
    // re-point: renamed files, then any entry whose link no longer opens
    final ext = ExtStore.i.games;
    for (var k = 0; k < ext.length; k++) {
      final g = ext[k];
      final nu = moved[g.uri] ?? await (resolveHook ?? resolve)(g.uri, g.size);
      if (nu != null && nu != g.uri) ext[k] = g.copyWith(uri: nu, name: nameOfDoc(nu) ?? cleanGameName(g.name));
    }
    for (final r in EmuStore.i.roms) {
      if (r.uri != null) { final nu = moved[r.uri] ?? await (resolveHook ?? resolve)(r.uri!, r.bytes); if (nu != null) r.uri = nu; }
      r.tracks = {for (final e in r.tracks.entries) e.key: moved[e.value] ?? e.value};
    }
    await ExtStore.i.save();
    await EmuStore.i.save();
    await p.setBool('bb_repair_v2314', true);
    repaired = true;
    return moved;
  }
  /// The real document for a stored link (null if it can't be found or this isn't the BlackBook folder).
  Future<String?> resolve(String uri, int size) async {
    if (!uri.startsWith('content://') || tree.isEmpty) return null;
    try { return await ExtHost.ch.invokeMethod<String>('resolveDoc', {'tree': tree, 'uri': uri, 'size': size}); } catch (_) { return null; }
  }

  Future<void> save() async {
    try { final p = await SharedPreferences.getInstance(); await p.setString('$_k.tree', tree); await p.setString('$_k.base', base); await p.setBool('$_k.asked', asked); } catch (_) {}
    notifyListeners();
  }

  /// Folder picker (opens at the top of internal storage). Reuses an existing BlackBook folder (e.g. after a reinstall).
  /// v2.30.4: picking a new place re-links games that were in the old one, by their path inside it.
  Future<bool> setUp() async {
    final t = await ExtHost.ch.invokeMethod<String>('tree', {'hint': 'BlackBook'});
    asked = true;
    if (t == null) { await save(); return false; }
    final oldRoot = tree.isEmpty ? null : rootDocId;
    tree = t; granted = true; state = 'ok';
    try {
      final top = [for (final m in await ExtHost.ch.invokeMethod<List>('children', {'tree': t}) ?? const []) if ((m as Map)['dir'] == true) '${m['name']}'];
      base = pickBase(t, top);
    } catch (_) { base = baseFor(t); }
    if (oldRoot != null && oldRoot != rootDocId) relinked = await relink(oldRoot);
    await ExtHost.ch.invokeMethod('mkdirs', {'tree': tree, 'paths': [for (final p in folderPaths()) rel(p)]});
    await save();
    return true;
  }

  /// Move a picked file into its folder: copy, check size and SHA-1, delete the original when allowed.
  /// Returns uri, size, sha, deleted, canDelete.
  /// v2.30.4: a file already in its Games/(console) folder is registered where it is; one elsewhere in BlackBook
  /// (wrong console, Received) is moved on disk, not copied; a file already at the destination (same SHA-1) is not
  /// copied again. Only a file from outside is copied (checked) and, when allowed, its original deleted.
  Future<Map> moveIn(String src, String folder, String name, {bool delete = true}) async {
    final o = _ops, here = relInRoot(src, rootDocId);
    if (here != null) {
      final dir = here.contains('/') ? here.substring(0, here.lastIndexOf('/')) : '';
      final id = '$rootDocId/$here', u = '${tree.split('/document/').first}/document/${Uri.encodeComponent(id)}';
      if (dir.toLowerCase() == folder.toLowerCase()) return {...await o.adopt(u), 'how': 'inPlace'};
      final parent = dir.isEmpty ? rootDocId : '$rootDocId/$dir';
      final nu = await o.moveWithin(id, parent, rel(folder));
      if (nu != null) return {...await o.adopt(nu), 'how': 'moved'};
    }
    for (final n in {name, baseCopyName(name)}) {
      final there = await o.find(rel('$folder/$n'));
      if (there == null) continue;
      final a = await o.hash(src), b = await o.hash(there);
      if (a != null && a == b) return {...await o.adopt(there), 'deleted': false, 'canDelete': here == null && docIdOf(src) != null && docIdOf(src)!.toLowerCase() != docIdOf(there)?.toLowerCase(), 'how': 'already'};
    }
    return {...await o.copy(src, rel(folder), name, delete), 'how': 'copied'};
  }

  /// v2.30.4: "Game (1).iso" next to an identical "Game.iso" in Games (left by the old copy-then-delete bug).
  Future<List<({Map copy, String keep})>> dupCopies() async {
    final o = _ops, out = <({Map copy, String keep})>[];
    Future<void> walk(String doc) async {
      final ks = await o.kids(doc);
      final byName = {for (final k in ks) if (k['dir'] != true) '${k['name']}'.toLowerCase(): k};
      for (final k in ks) {
        if (k['dir'] == true) { await walk('${k['doc']}'); continue; }
        final n = '${k['name']}', b = baseCopyName(n);
        if (b == n) continue;
        final orig = byName[b.toLowerCase()]; if (orig == null) continue;
        final h1 = await o.hash('${k['uri']}'), h2 = await o.hash('${orig['uri']}');
        if (h1 != null && h1 == h2) out.add((copy: k, keep: '${orig['uri']}'));
      }
    }
    try { await walk('$rootDocId/$kGamesDir'); } catch (_) {}
    return out;
  }

  /// Remove those copies; games that pointed at a copy now point at the original.
  Future<int> cleanDupCopies(List<({Map copy, String keep})> list) async {
    var n = 0;
    for (final d in list) { _swapUri('${d.copy['uri']}', d.keep); if (await _ops.del('${d.copy['uri']}')) n++; }
    await EmuStore.i.save(); await ExtStore.i.save();
    return n;
  }

  /// Put a copy of a file (BIOS, received file) in a BlackBook subfolder.
  Future<String?> copyIn(String src, String folder, String name) async {
    if (!ready) return null;
    return ExtHost.ch.invokeMethod<String>('place', {'tree': tree, 'path': rel(folder), 'name': name, 'src': src});
  }

  Future<List<Map>> scanRaw() async => [for (final m in await ExtHost.ch.invokeMethod<List>('scan', {'tree': tree, 'path': rel(kGamesDir)}) ?? const []) m as Map];
}

/// v2.30.4: never show a raw PlatformException. Plain words for what went wrong with a file or folder.
String friendlyError(Object e) {
  final m = e is PlatformException ? '${e.message}' : '$e';
  if (RegExp(r'Missing file|FileNotFound|No such file|not found|ENOENT', caseSensitive: false).hasMatch(m)) return 'The folder or file isn\'t where Black Book expected. If you moved your BlackBook folder, open Arcade › Folders and choose it again.';
  if (RegExp(r'Permission|SecurityException|EACCES', caseSensitive: false).hasMatch(m)) return 'Black Book isn\'t allowed to use that folder any more. Open Arcade › Folders and choose it again.';
  if (RegExp(r'ENOSPC|No space', caseSensitive: false).hasMatch(m)) return 'Your phone is out of space. Free some up and try again.';
  if (m.contains("didn't match")) return 'The copy didn\'t match the original, so Black Book kept the original and removed the copy. Try again.';
  return 'Something went wrong with that file, so nothing was changed. Try again.';
}

/// v2.30.4: the folder was moved, renamed or deleted (or access went after a reinstall).
Future<bool> folderGonePanel(BuildContext c, {bool demo = false}) async {
  final g = GameFolders.i;
  final go = await showPanel<bool>(context: c, title: g.state == 'nogrant' ? 'Choose your BlackBook folder again' : 'Your BlackBook folder has moved or gone', builder: (d) => ListView(key: const Key('folder_gone'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        Text(g.state == 'nogrant' ? 'Black Book lost access to it (this happens after a reinstall).' : 'Black Book can\'t find ${g.root} any more. If you moved or renamed it, choose it in its new place.', style: Theme.of(d).textTheme.bodySmall),
        const SizedBox(height: Space.s),
        Text('Your games are matched up again by where they sit inside it (Games/<console>/…), so nothing needs adding again.', style: Theme.of(d).textTheme.bodySmall),
        const SizedBox(height: Space.m),
        Row(children: [
          TextButton(key: const Key('folder_gone_later'), onPressed: () => Navigator.pop(d, false), child: const Text('Not now')),
          const Spacer(),
          FilledButton.icon(key: const Key('folder_gone_choose'), onPressed: () => Navigator.pop(d, true), icon: const Icon(Icons.folder_open, size: 18), label: const Text('Choose it again')),
        ]),
      ]));
  if (demo || go != true) return false;
  final ok = await g.setUp().catchError((_) => false);
  if (c.mounted) snack(c, ok ? 'BlackBook folder ready at ${g.root}${g.relinked > 0 ? '. ${g.relinked} game${g.relinked == 1 ? '' : 's'} matched up again' : ''}${g.lost > 0 ? '. ${g.lost} weren\'t there: tap Scan in Arcade › Folders' : ''}' : 'No folder chosen.');
  return ok;
}

/// A real Android phone (not the test runner, which reports Android as its target platform).
bool get realAndroid => !kIsWeb && Platform.isAndroid;

/// First launch (and first open after the update): one slide-up panel that explains the folder and opens the picker.
Future<void> maybeFolderPrompt(BuildContext c) async {
  final g = GameFolders.i;
  await g.load();
  if (realAndroid && g.ready) unawaited(g.repairOnce());
  if (g.asked || g.ready || !c.mounted) return;
  await folderPromptPanel(c);
}

Future<void> folderPromptPanel(BuildContext c, {bool demo = false}) async {
  final g = GameFolders.i;
  final go = await showPanel<bool>(context: c, title: 'Your BlackBook folder', builder: (d) => ListView(key: const Key('folder_prompt'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        Text('Black Book keeps your games in one folder you can see: Internal storage › BlackBook. Other emulators like NetherSX2 and Dolphin can use it too.', style: Theme.of(d).textTheme.bodyMedium),
        const SizedBox(height: Space.s),
        for (final (i, t) in const [(Icons.create_new_folder_outlined, 'Next, your phone\'s folder picker opens. Tap the menu or "+" to make a folder called BlackBook (or pick it if it\'s already there), then tap Use this folder and Allow.'), (Icons.folder_copy_outlined, 'Black Book makes Games (one folder per console), BIOS and Received inside it.'), (Icons.lock_outline, 'Only that folder. Black Book can\'t see anything else on your phone.')])
          Padding(padding: const EdgeInsets.only(bottom: Space.s), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(i, size: 20), const SizedBox(width: Space.s), Expanded(child: Text(t, style: Theme.of(d).textTheme.bodySmall))])),
        const SizedBox(height: Space.s),
        Row(children: [
          TextButton(key: const Key('folder_later'), onPressed: () => Navigator.pop(d, false), child: const Text('Not now')),
          const Spacer(),
          FilledButton.icon(key: const Key('folder_choose'), onPressed: () => Navigator.pop(d, true), icon: const Icon(Icons.folder_open, size: 18), label: const Text('Choose folder')),
        ]),
      ]));
  if (demo) return;
  if (go != true) { g.asked = true; await g.save(); if (c.mounted) snack(c, 'No problem. You can set it up any time in Arcade › Folders.'); return; }
  final ok = await g.setUp();
  if (c.mounted) snack(c, ok ? 'BlackBook folder ready at ${g.root}' : 'No folder chosen. You can set it up any time in Arcade › Folders.');
}

/// Arcade › Folders.
Future<void> gameFoldersPanel(BuildContext c, {required Future<int> Function(BuildContext, List<Map>) importScanned, Future<int> Function(BuildContext)? moveExisting, int toMove = 0, bool demo = false}) async {
  final g = GameFolders.i;
  if (!demo) await g.load();
  if (!c.mounted) return;
  await showPanel(context: c, title: 'Folders', size: PanelSize.half, builder: (d) => ListenableBuilder(listenable: g, builder: (d, _) => ListView(key: const Key('folders_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        if (!g.ready)
          Material(key: const Key('folders_reminder'), color: AppColors.accent.withValues(alpha: .12), borderRadius: BorderRadius.circular(Radii.m), child: Padding(padding: const EdgeInsets.all(Space.m), child: Text(
              g.tree.isNotEmpty && g.state == 'missing' ? 'Your BlackBook folder has moved or gone (${g.root}). Choose it again in its new place: your games are matched up again.' : g.tree.isNotEmpty ? 'Black Book lost access to your BlackBook folder (this happens after a reinstall). Choose it again: your games there are kept, then tap Scan.' : 'Not set up yet. Choose a BlackBook folder so your games live where you can see them and other emulators can use them.',
              style: Theme.of(d).textTheme.bodySmall)))
        else
          Text('Your BlackBook folder: ${g.root}', style: Theme.of(d).textTheme.bodySmall),
        const SizedBox(height: Space.s),
        if (g.ready) FutureBuilder<Map?>(future: demo ? null : g.nested(), builder: (d, n) => n.data == null ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(top: Space.s), child: Material(key: const Key('folders_nested'), color: AppColors.accent.withValues(alpha: .12), borderRadius: BorderRadius.circular(Radii.m), child: Padding(padding: const EdgeInsets.all(Space.m), child: Row(children: [
              Expanded(child: Text('There\'s a second BlackBook folder inside this one. Tidy up moves its games and BIOS out here (checked copies, duplicates skipped, nothing overwritten) and removes it.', style: Theme.of(d).textTheme.bodySmall)),
              TextButton(key: const Key('folders_tidy'), onPressed: () async {
                final r = await g.tidy(n.data!).catchError((Object e) { if (d.mounted) snack(d, friendlyError(e)); return TidyResult(); });
                if (d.mounted) snack(d, 'Tidied: ${r.moved} moved, ${r.dupes} duplicate${r.dupes == 1 ? '' : 's'} removed${r.kept > 0 ? ', ${r.kept} left inside (same name, different file)' : ''}.');
                g.changed();
              }, child: const Text('Tidy up')),
            ]))))),
        if (g.ready) FutureBuilder<List<({Map copy, String keep})>>(future: demo ? null : g.dupCopies(), builder: (d, n) => (n.data ?? const []).isEmpty ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(top: Space.s), child: Material(key: const Key('folders_dups'), color: AppColors.accent.withValues(alpha: .12), borderRadius: BorderRadius.circular(Radii.m), child: Padding(padding: const EdgeInsets.all(Space.m), child: Row(children: [
              Expanded(child: Text('${n.data!.length} game file${n.data!.length == 1 ? ' is' : 's are'} an exact second copy, like "${n.data!.first.copy['name']}". Clean up removes the copies and keeps the originals.', style: Theme.of(d).textTheme.bodySmall)),
              TextButton(key: const Key('folders_dups_clean'), onPressed: () async {
                final k = await g.cleanDupCopies(n.data!).catchError((Object e) { if (d.mounted) snack(d, friendlyError(e)); return 0; });
                if (d.mounted) snack(d, 'Removed $k copie${k == 1 ? '' : 's'}.');
                g.changed();
              }, child: const Text('Clean up')),
            ]))))),
        const SizedBox(height: Space.s),
        Wrap(spacing: Space.s, runSpacing: Space.s, children: [
          OutlinedButton.icon(key: const Key('folders_setup'), onPressed: () async { if (await g.setUp() && d.mounted) snack(d, 'BlackBook folder ready'); }, icon: const Icon(Icons.create_new_folder_outlined, size: 18), label: Text(g.ready ? 'Choose again' : 'Choose folder')),
          if (g.ready) OutlinedButton.icon(key: const Key('folders_scan'), onPressed: () async { if (!await g.usable(d) || !d.mounted) return; final raw = await g.scanRaw().catchError((Object e) { if (d.mounted) snack(d, friendlyError(e)); return <Map>[]; }); if (!d.mounted) return; final n = await importScanned(d, raw); if (d.mounted) snack(d, n == 0 ? 'No new games found' : 'Added $n game${n == 1 ? '' : 's'}'); }, icon: const Icon(Icons.manage_search, size: 18), label: const Text('Scan')),
          if (g.ready && toMove > 0 && moveExisting != null) OutlinedButton.icon(key: const Key('folders_move'), onPressed: () async { final n = await moveExisting(d); if (d.mounted) snack(d, 'Moved $n game${n == 1 ? '' : 's'} to the BlackBook folder'); }, icon: const Icon(Icons.drive_file_move_outline, size: 18), label: Text('Move $toMove existing game${toMove == 1 ? '' : 's'} here')),
          OutlinedButton.icon(key: const Key('folders_find'), onPressed: () => findGamesPanel(d), icon: const Icon(Icons.travel_explore, size: 18), label: const Text('Find games on my phone')),
        ]),
        if (g.ready) ...[
          const Divider(),
          Text('Point your other emulators here', style: Theme.of(d).textTheme.titleSmall),
          for (final (n, p) in [('NetherSX2: Settings › Game list › add', '$kGamesDir/PS2'), ('Dolphin: Settings › Paths › add', '$kGamesDir/GameCube'), ('Dolphin (Wii)', '$kGamesDir/Wii'), ('NetherSX2 BIOS folder', '$kBiosDir/PS2')])
            ListTile(key: Key('folder_hint_${p.split('/').last}'), dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.folder_outlined, size: 20), title: SelectableText(g.path(p)), subtitle: Text(n)),
          ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.memory, size: 20), title: SelectableText(g.path(kBiosDir)), subtitle: const Text('BIOS files you dumped from your own console (PS1, PS2, GC). Imported BIOS files are copied here.')),
        ],
      ])));
}


// ───── v2.31.4: SAF collision suffixes ─────
final _suffixAfterExt = RegExp(r'^(.*\.[A-Za-z0-9]{1,5}) \((\d+)\)$');
/// "Game.nkit.iso (1)" → "Game.nkit.iso"; null when there is no suffix after the extension.
String? unsuffixedName(String n) => _suffixAfterExt.firstMatch(n)?.group(1);
/// The name to show and store: without a suffix after the extension.
String cleanGameName(String n) => unsuffixedName(n) ?? n;
/// "Game.nkit.iso", 1 → "Game (1).nkit.iso": a clash suffix goes before the whole extension (incl. .nkit).
String suffixedName(String n, int k) {
  final lo = n.toLowerCase();
  var i = lo.indexOf('.nkit.');
  if (i <= 0) i = n.lastIndexOf('.');
  if (i <= 0) i = n.length;
  return '${n.substring(0, i)} ($k)${n.substring(i)}';
}
/// A file name from a SAF document link (…%2FGame.iso → Game.iso).
String? nameOfDoc(String uri) {
  return docIdOf(uri)?.split('/').last;
}
