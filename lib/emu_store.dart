// v2.19 – Arcade library: ROMs the user imported (copied into app-private storage), battery saves, save states,
// per-core options. Never downloads, bundles or links games.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_log.dart';
import 'emu_cores.dart';
import 'ext_emu.dart' show ExtStore;

class Rom {
  final String id;   // first 16 hex of SHA-1: re-importing the same game re-links its saves
  String name;
  final String core, system, ext;
  int bytes;
  final DateTime added;
  DateTime? played;
  bool present;      // false after a restore on a new phone until the user imports the game again
  /// v2.29.3 multi-disc: a disc points at its game ([partOf]); the game (an .m3u) lists its discs in order.
  String? partOf;
  List<String> discs;
  /// v2.29.4: the game lives in the BlackBook folder (a document URI), not in app storage.
  String? uri;
  /// v2.30.3 multi-track PS1 (a .cue naming several .bin files): the cue sheet and each FILE name → its document URI.
  /// The game starts through the cue, rewritten to point at the track links.
  String? cue;
  Map<String, String> tracks;
  Rom({required this.id, required this.name, required this.core, required this.system, required this.ext, required this.bytes, required this.added, this.played, this.present = true, this.partOf, List<String>? discs, this.uri, this.cue, Map<String, String>? tracks}) : discs = discs ?? [], tracks = tracks ?? {};
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'core': core, 'system': system, 'ext': ext, 'bytes': bytes, 'added': added.toIso8601String(), 'played': played?.toIso8601String(), 'present': present, if (partOf != null) 'of': partOf, if (discs.isNotEmpty) 'discs': discs, if (uri != null) 'uri': uri, if (cue != null) 'cue': cue, if (tracks.isNotEmpty) 'tracks': tracks};
  factory Rom.fromJson(Map j) => Rom(id: j['id'], name: j['name'] ?? 'Game', core: j['core'] ?? mgbaCore.id, system: j['system'] ?? 'gba', ext: j['ext'] ?? 'gba',
      bytes: j['bytes'] ?? 0, added: DateTime.tryParse(j['added'] ?? '') ?? DateTime.now(), played: DateTime.tryParse(j['played'] ?? ''), present: j['present'] ?? true, partOf: j['of'], discs: [for (final d in (j['discs'] as List? ?? const [])) '$d'], uri: j['uri'], cue: j['cue'], tracks: {for (final e in ((j['tracks'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'});
}

/// v2.29.3: a cue sheet for a single-track PS1 .bin / .img picked without its .cue.
String cueFor(String binName) => 'FILE "$binName" BINARY\r\n  TRACK 01 MODE2/2352\r\n    INDEX 01 00:00:00\r\n';
/// Disc number from "(Disc 2)", "[CD 1]", "(Disk 2 of 2)"; null if none.
int? discNo(String name) => int.tryParse(RegExp(r'[\(\[]\s*(?:disc|disk|cd)\s*(\d+)', caseSensitive: false).firstMatch(name)?.group(1) ?? '');

/// Nice title from a file name: "Pokemon - FireRed (USA).gba" → "Pokemon - FireRed".
String titleOf(String file) {
  var n = file.replaceAll(RegExp(r'\.[A-Za-z0-9]+$'), '');
  n = n.replaceAll(RegExp(r'\.nkit$', caseSensitive: false), ''); // v2.30.2: "Game.nkit.iso" → "Game"
  n = n.replaceAll(RegExp(r'\s*[\(\[][^\)\]]*[\)\]]'), '').replaceAll('_', ' ').trim();
  return n.isEmpty ? 'Game' : n;
}

class EmuStore extends ChangeNotifier {
  static final i = EmuStore();
  static const _k = 'bb_emu_v219';
  final roms = <Rom>[];
  final options = <String, Map<String, String>>{}; // core id → key → value
  bool haptics = true, showControls = true;
  double controlsOpacity = 0.55;
  /// Test hook: storage root (defaults to the app support dir).
  static Future<Directory> Function() root = () async => Directory('${(await getApplicationSupportDirectory()).path}/emu');

  Future<Directory> dir(String sub) async { final d = Directory('${(await root()).path}/$sub'); await d.create(recursive: true); return d; }
  Future<String> romPath(Rom r) async => '${(await dir('roms')).path}/${r.id}.${r.ext}';
  Future<String> sramPath(Rom r) async => '${(await dir('saves')).path}/${r.id}.sav';
  Future<String> statePath(Rom r, int slot) async => '${(await dir('states')).path}/${r.id}.st$slot';
  Future<String> sysDir() async => (await dir('system')).path;

  /// v2.23 BIOS slot: user-owned BIOS files in the system folder (never bundled, downloaded or backed up to anyone).
  Future<List<String>> biosFiles(BiosSpec b) async {
    final d = Directory(await sysDir());
    if (!await d.exists()) return [];
    return [for (final f in d.listSync().whereType<File>()) if (f.path.toLowerCase().endsWith('.bin') && f.lengthSync() == b.size) f.uri.pathSegments.last];
  }

  Future<String> importBios(BiosSpec b, String name, Uint8List bytes) async {
    if (bytes.length != b.size) throw 'That isn\'t a PlayStation BIOS (expected ${b.size ~/ 1024} KB, got ${(bytes.length / 1024).ceil()} KB)';
    var n = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9._-]'), '_');
    if (!n.endsWith('.bin')) n = '$n.bin';
    await File('${await sysDir()}/$n').writeAsBytes(bytes, flush: true);
    return n;
  }

  Future<void> removeBios(String name) async { final f = File('${await sysDir()}/$name'); if (await f.exists()) await f.delete(); }

  Future<void> load() async {
    try {
      final s = (await SharedPreferences.getInstance()).getString(_k);
      if (s != null) fromJson(jsonDecode(s));
    } catch (_) {}
    notifyListeners();
  }

  Future<void> save({bool strict = false}) async {
    try {
      if (!await (await SharedPreferences.getInstance()).setString(_k, jsonEncode(toJson())) && strict) throw StateError('Could not save arcade settings');
    } catch (_) { if (strict) rethrow; }
    notifyListeners();
  }

  Map<String, dynamic> toJson() => {'roms': [for (final r in roms) r.toJson()], 'options': options, 'haptics': haptics, 'controls': showControls, 'opacity': controlsOpacity};
  void fromJson(Map j) {
    roms..clear()..addAll([for (final r in (j['roms'] as List? ?? [])) Rom.fromJson(r)]);
    options..clear()..addAll({for (final e in (j['options'] as Map? ?? {}).entries) e.key as String: Map<String, String>.from(e.value)});
    haptics = j['haptics'] ?? true; showControls = j['controls'] ?? true; controlsOpacity = (j['opacity'] as num?)?.toDouble() ?? 0.55;
  }

  /// Library grouped by system, in registry order; most recently played first.
  List<(EmuSystem, List<Rom>)> get grouped {
    final out = <(EmuSystem, List<Rom>)>[];
    for (final c in kCores) {
      for (final s in c.systems) {
        final l = roms.where((r) => r.system == s.id && r.partOf == null).toList()
          ..sort((a, b) => (b.played ?? b.added).compareTo(a.played ?? a.added));
        if (l.isNotEmpty) out.add((s, l));
      }
    }
    return out;
  }

  /// Copy a picked file into app storage. Returns the rom, or throws a plain-language message.
  Future<Rom> importBytes(String fileName, Uint8List bytes, {(EmuCore, EmuSystem)? as}) async {
    final tmp = File('${(await dir('tmp')).path}/in${DateTime.now().microsecondsSinceEpoch}');
    await tmp.writeAsBytes(bytes, flush: true);
    return importFile(fileName, tmp, as: as);
  }

  /// v2.29.3: move a copied-in file into the library, hashing it as a stream (PS1 discs are 700 MB).
  /// [as] forces the console when the user tapped that console's Add. A PS1 .bin/.img gets its own cue;
  /// "(Disc N)" files of the same title are grouped as one game through an .m3u.
  Future<Rom> importFile(String fileName, File src, {(EmuCore, EmuSystem)? as}) async {
    final d = as ?? detect(fileName);
    if (d == null) throw 'Not a supported game file. Use ${allExtensions.map((e) => '.$e').join(', ')}';
    final size = await src.length();
    if (size < 256) throw 'That file is too small to be a game';
    final id = (await sha1.bind(src.openRead()).first).toString().substring(0, 16);
    var ext = extOf(fileName);
    if (ext.isEmpty) ext = d.$2.extensions.first;
    final psxBin = d.$2.id == 'psx' && (ext == 'bin' || ext == 'img');
    final existing = roms.where((r) => r.id == id).firstOrNull;
    final r = existing ?? Rom(id: id, name: discNo(fileName) != null ? fileName.replaceAll(RegExp(r'\.[A-Za-z0-9]+$'), '') : titleOf(fileName), core: d.$1.id, system: d.$2.id, ext: psxBin ? 'cue' : ext, bytes: size, added: DateTime.now());
    final roms0 = (await dir('roms')).path;
    final data = psxBin ? '$roms0/$id.$ext' : await romPath(r);
    try { await src.rename(data); } catch (_) { await src.copy(data); await src.delete(); }
    if (psxBin) await File('$roms0/$id.cue').writeAsString(cueFor('$id.$ext'), flush: true);
    r.present = true;
    if (existing == null) roms.add(r);
    if (d.$2.id == 'psx' && discNo(fileName) != null) await _group(r, titleOf(fileName));
    await save();
    return r;
  }

  /// v2.29.4: a game moved into the BlackBook folder (already copied and checked natively; [sha] is its SHA-1).
  Future<Rom> addLinked(String fileName, String uri, int size, String sha, (EmuCore, EmuSystem) as) async {
    final id = sha.substring(0, 16);
    var ext = extOf(fileName);
    if (ext.isEmpty) ext = as.$2.extensions.first;
    final existing = roms.where((r) => r.id == id).firstOrNull;
    final r = existing ?? Rom(id: id, name: discNo(fileName) != null ? fileName.replaceAll(RegExp(r'\.[A-Za-z0-9]+$'), '') : titleOf(fileName), core: as.$1.id, system: as.$2.id, ext: ext, bytes: size, added: DateTime.now());
    r..uri = uri..present = true;
    if (existing == null) roms.add(r);
    if (as.$2.id == 'psx' && discNo(fileName) != null) await _group(r, titleOf(fileName));
    await save();
    return r;
  }

  /// v2.30.3: a multi-track PS1 game in the BlackBook folder: its cue sheet and every track, started through the cue.
  Future<Rom> addLinkedCue(String cueName, String cueText, Map<String, String> tracks, int size, String sha, (EmuCore, EmuSystem) as, {String? cueUri}) async {
    final id = sha.substring(0, 16);
    roms.removeWhere((r) => r.id == id);
    final r = Rom(id: id, name: titleOf(cueName), core: as.$1.id, system: as.$2.id, ext: 'cue', bytes: size, added: DateTime.now(), uri: cueUri ?? tracks.values.first, cue: cueText, tracks: tracks);
    roms.add(r);
    await save();
    return r;
  }

  /// What the core is handed. Games in app storage: their file. Games in the BlackBook folder: a link named
  /// `id.ext` in the cache pointing at an open file descriptor ([fd] opens the URI), so the core still sees
  /// the right extension. A PS1 .bin gets a cue next to it; a multi-disc game gets an .m3u of its discs.
  Future<String> playPath(Rom r, Future<String> Function(String uri) fd) async {
    if (r.ext == 'm3u') {
      final parts = [for (final id in r.discs) roms.where((x) => x.id == id).firstOrNull].whereType<Rom>().toList();
      if (!parts.any((p) => p.uri != null)) return romPath(r);
      final lines = [for (final p in parts) await _one(p, fd)];
      final f = File('${(await dir('play')).path}/${r.id}.m3u');
      await f.writeAsString(lines.join('\n'), flush: true);
      return f.path;
    }
    return _one(r, fd);
  }

  Future<String> _one(Rom r, Future<String> Function(String uri) fd) async {
    if (r.uri == null) return romPath(r);
    final d = await dir('play');
    if (r.cue != null && r.tracks.isNotEmpty) {
      // each track gets a link "id_tN.ext"; the cue's FILE lines are pointed at them
      var text = r.cue!;
      var i = 0;
      for (final MapEntry(key: name, value: uri) in r.tracks.entries) {
        final l = Link('${d.path}/${r.id}_t${i++}.${extOf(name).isEmpty ? 'bin' : extOf(name)}');
        if (await l.exists()) await l.delete();
        await l.create(await fd(uri));
        text = text.replaceAllMapped(RegExp('(FILE\\s+)"?${RegExp.escape(name)}"?', caseSensitive: false), (m) => '${m.group(1)}"${l.path.split('/').last}"');
      }
      final cue = File('${d.path}/${r.id}.cue');
      await cue.writeAsString(text, flush: true);
      return cue.path;
    }
    final link = Link('${d.path}/${r.id}.${r.ext}');
    if (await link.exists()) await link.delete();
    await link.create(await fd(r.uri!));
    if (r.system == 'psx' && (r.ext == 'bin' || r.ext == 'img')) {
      final cue = File('${d.path}/${r.id}.cue');
      await cue.writeAsString(cueFor(link.path), flush: true);
      return cue.path;
    }
    return link.path;
  }

  /// File in app storage holding a game's data (for moving it out): a PS1 .bin's data file, not its cue.
  Future<(File, String)?> dataFile(Rom r) async {
    if (r.uri != null || r.ext == 'm3u' || !r.present) return null;
    final d = (await dir('roms')).path;
    if (r.ext == 'cue') { for (final e in ['bin', 'img']) { final f = File('$d/${r.id}.$e'); if (await f.exists()) return (f, e); } }
    final f = File(await romPath(r));
    return await f.exists() ? (f, r.ext) : null;
  }

  /// After a game was moved out to the BlackBook folder: point at it and drop the private copy (and its cue).
  Future<void> movedOut(Rom r, String uri, String ext) async {
    final d = (await dir('roms')).path;
    for (final e in {r.ext, ext, 'cue'}) { final f = File('$d/${r.id}.$e'); if (await f.exists()) await f.delete(); }
    r..uri = uri..present = true;
    final x = roms.indexOf(r);
    roms[x] = Rom(id: r.id, name: r.name, core: r.core, system: r.system, ext: ext, bytes: r.bytes, added: r.added, played: r.played, partOf: r.partOf, discs: r.discs, uri: uri);
    await save();
  }

  Future<void> _group(Rom disc, String title) async {
    final gid = 'M${sha1.convert(utf8.encode(title.toLowerCase())).toString().substring(0, 15)}';
    var g = roms.where((x) => x.id == gid).firstOrNull;
    if (g == null) { g = Rom(id: gid, name: title, core: disc.core, system: disc.system, ext: 'm3u', bytes: 0, added: DateTime.now()); roms.add(g); }
    disc.partOf = gid;
    if (!g.discs.contains(disc.id)) g.discs.add(disc.id);
    final parts = [for (final id in g.discs) roms.where((x) => x.id == id).firstOrNull].whereType<Rom>().toList()
      ..sort((a, b) => (discNo(a.name) ?? 0).compareTo(discNo(b.name) ?? 0));
    g.discs = [for (final p in parts) p.id];
    g.bytes = parts.fold<int>(0, (a, p) => a + p.bytes);
    g.present = parts.every((p) => p.present);
    if (parts.any((p) => p.uri != null)) return; // the .m3u is written when the game starts (playPath)
    await File(await romPath(g)).writeAsString(parts.map((p) => '${p.id}.${p.ext}').join('\n'), flush: true);
  }

  Future<void> remove(Rom r, {bool keepSaves = true}) async {
    try { await File(await romPath(r)).delete(); } catch (_) {}
    if (!keepSaves) {
      try { await File(await sramPath(r)).delete(); } catch (_) {}
      for (var s = 1; s <= 3; s++) { try { await File(await statePath(r, s)).delete(); } catch (_) {} }
    }
    roms.remove(r);
    await save();
  }

  Future<DateTime?> slotTime(Rom r, int slot) async {
    final f = File(await statePath(r, slot));
    return await f.exists() ? f.lastModified() : null;
  }

  /// Full backup: library list, options and battery saves (+ states). ROMs are NOT included: the user re-imports
  /// their own game and its saves re-link by checksum.
  Future<Map<String, dynamic>> backup(FutureOr<String> Function(Uint8List bytes, String ext) add) async {
    final saves = <Map<String, dynamic>>[];
    for (final r in roms) {
      for (final (kind, path) in [('sav', await sramPath(r)), for (var s = 1; s <= 3; s++) ('st$s', await statePath(r, s))]) {
        final f = File(path);
        if (await f.exists()) {
          final n = await add(await f.readAsBytes(), kind);
          if (n.isNotEmpty) saves.add({'rom': r.id, 'kind': kind, 'file': n}); // v2.38.6: an empty save file has nothing to pack (it used to leave a dangling entry that failed the whole restore)
        }
      }
    }
    return {...toJson(), 'saves': saves};
  }

  Future<int> restore(Map j, Uint8List? Function(String name) media, {bool writeFiles = true, bool persist = true}) async {
    final known = {for (final r in roms) r.id};
    for (final r in (j['roms'] as List? ?? [])) {
      final rom = Rom.fromJson(r);
      if (known.contains(rom.id)) continue;
      // v2.39.1: a link in a backup or transfer points into the other phone's folder; it is only kept if this phone can open it
      if (rom.uri != null && !await ArcadeTransfer.linkReadable(rom.uri!)) { rom..uri = null..cue = null..tracks = {}; }
      rom.present = rom.uri != null || await File(await romPath(rom)).exists();
      roms.add(rom);
    }
    for (final e in (j['options'] as Map? ?? {}).entries) { options[e.key] = Map<String, String>.from(e.value); }
    var n = 0;
    for (final s in (j['saves'] as List? ?? [])) {
      final r = roms.where((x) => x.id == s['rom']).firstOrNull;
      final b = media(s['file'] ?? '');
      if (r == null || b == null) continue;
      final k = s['kind'] as String;
      if (writeFiles) await File(k == 'sav' ? await sramPath(r) : await statePath(r, int.parse(k.substring(2)))).writeAsBytes(b, flush: true);
      n++;
    }
    if (persist) await save();
    return n;
  }
}

/// v2.39: one file Arcade holds that can move to another phone of the user's (a game they imported, a save, a save state,
/// or any other file the app keeps for a game). [rel] is the path under the Arcade folder, e.g. `roms/ab12.gba`.
/// BIOS files (the `system` folder) are never listed.
class ArcadeItem {
  final String role, rel; // role: rom | save | state | extra
  final String? rom, path, uri;
  final int size;
  const ArcadeItem(this.role, this.rel, this.size, {this.rom, this.path, this.uri});
}

class ArcadeInventory {
  final List<ArcadeItem> items;
  /// The Arcade record in a form that works on another phone (games point at local files, `files` lists what goes along).
  final Map<String, dynamic> json;
  /// Cue sheets written on the receiving phone (game id → text) for PlayStation games that came from the BlackBook folder.
  final Map<String, String> cues;
  /// Console games (PlayStation 2, GameCube, Wii) and anything else that could not be read, named, so the panel can say so.
  final List<String> skipped;
  const ArcadeInventory(this.items, this.json, this.cues, [this.skipped = const []]);
  int get bytes => items.fold(0, (a, i) => a + i.size);
  /// v2.39.2: only the items whose [ArcadeItem.rel] is in [rels]. The Arcade record keeps just the games that have a chosen file
  /// (a game with only its save chosen is listed as "needs its file"), so the other phone never gets a record for something left out.
  ArcadeInventory subset(Set<String> rels) {
    final keep = [for (final i in items) if (rels.contains(i.rel)) i];
    final romsKept = {for (final i in keep) if (i.role == 'rom' && i.rom != null) i.rom!};
    final ref = {for (final i in keep) if (i.rom != null) i.rom!};
    final out = <Map<String, dynamic>>[];
    for (final r in (json['roms'] as List? ?? const [])) {
      final m = Map<String, dynamic>.from(r as Map);
      final id = '${m['id']}', discs = [for (final d in (m['discs'] as List? ?? const [])) '$d'];
      if (!(ref.contains(id) || discs.any(ref.contains))) continue;
      m['present'] = discs.isNotEmpty ? discs.every(romsKept.contains) : romsKept.contains(id);
      out.add(m);
    }
    final rels2 = {for (final i in keep) i.rel};
    final ext = [for (final e in (json['ext'] as List? ?? const [])) if (rels2.contains((e as Map)['rel'])) e];
    final cues2 = {for (final e in cues.entries) if (romsKept.contains(e.key)) e.key: e.value};
    final j = {...json, 'roms': out, 'cues': cues2, 'files': [for (final i in keep) {'rel': i.rel, 'role': i.role, if (i.rom != null) 'rom': i.rom, 'size': i.size}]};
    if (ext.isEmpty) { j.remove('ext'); } else { j['ext'] = ext; }
    return ArcadeInventory(keep, j, cues2, skipped);
  }
  int count(String role) => items.where((i) => i.role == role).length;
  int get games {
    final have = {for (final i in items) if (i.role == 'rom' && i.rom != null) i.rom!};
    final roms = [for (final r in (json['roms'] as List? ?? const [])) r as Map];
    return roms.where((r) => r['of'] == null && (have.contains(r['id']) || ((r['discs'] as List?) ?? const []).any(have.contains))).length;
  }
  Map<String, dynamic> get summary => {'games': games, 'consoles': count('ext'), 'saves': count('save'), 'states': count('state'), 'other': count('extra'), 'bytes': bytes};
}

/// Top-level Arcade folders that are never sent: BIOS (`system`) and the app's scratch folders.
const kArcadeSkip = {'system', 'tmp', 'play'};
/// A relative path in an incoming Arcade file list is only used if it stays inside the Arcade folder and outside [kArcadeSkip].
bool safeArcadeRel(Object? rel) {
  if (rel is! String || rel.isEmpty || rel.startsWith('/') || rel.contains('\\') || rel.contains('\u0000')) return false;
  final parts = rel.split('/');
  if (parts.length < 2 || parts.any((p) => p.isEmpty || p == '.' || p == '..')) return false;
  return !kArcadeSkip.contains(parts.first) && RegExp(r'^[A-Za-z0-9._() \-]+(/[A-Za-z0-9._() \-]+)*$').hasMatch(rel);
}

extension ArcadeTransfer on EmuStore {
  /// Test hook: how a game in the BlackBook folder is opened for reading (a file path), and its size.
  static Future<String?> Function(String uri) openLinked = (u) async { try { return await const MethodChannel('bb/extemu').invokeMethod<String>('fdPath', {'uri': u}); } catch (_) { return null; } };

  /// v2.39.1: can this phone open a document link right now (does it hold the grant, and is the file there)? Where the platform
  /// can't say (tests, desktop) the link is trusted.
  static Future<bool> Function(String uri) linkReadable = (u) async {
    try { return await const MethodChannel('bb/extemu').invokeMethod<bool>('docExists', {'uri': u}) ?? false; } on MissingPluginException { return true; } catch (_) { return false; }
  };
  /// Closes the file handles opened by [openLinked] (they stay open until told).
  static Future<void> Function() closeLinked = () async { try { await const MethodChannel('bb/extemu').invokeMethod('closeFds'); } catch (_) {} };

  /// A game's link points at a document in a folder this phone may not be allowed into (it came from another phone, or the grant
  /// is gone). Where the link doesn't open: if the game's file is in this app's own storage, the record is pointed at that copy
  /// (the other phone's link is dropped); if not, it is marked as needing its file. A link that opens is left alone.
  Future<({int fixed, int missing})> repairLinks({Rom? only}) async {
    final dir = (await this.dir('roms')).path;
    var fixed = 0, missing = 0;
    for (final r in roms.where((x) => x.ext != 'm3u' && x.uri != null && (only == null || identical(x, only))).toList()) {
      var ok = true;
      for (final u in {r.uri!, ...r.tracks.values}) { if (!await ArcadeTransfer.linkReadable(u)) { ok = false; break; } }
      if (ok) continue;
      if (File('$dir/${r.id}.${r.ext}').existsSync()) {
        r..uri = null..cue = null..tracks = {}..present = true;
        fixed++;
      } else { r.present = false; missing++; }
    }
    if (fixed > 0 || missing > 0) AppLog.add('arcade', 'links: $fixed games now use the copy on this phone, $missing need their file');
    return (fixed: fixed, missing: missing);
  }

  /// Every Arcade file the app can read, except BIOS: games imported into the app, games in the BlackBook folder (as far as
  /// they can be read), save files, save states, and anything else kept per game. [games] false leaves the game files out.
  Future<ArcadeInventory> arcadeInventory({bool games = true, bool consoles = false}) async {
    final root = await EmuStore.root();
    final items = <ArcadeItem>[];
    final seen = <String>{};
    void add(ArcadeItem i) { if (seen.add(i.rel)) items.add(i); }
    final ids = {for (final r in roms) r.id};
    final cues = <String, String>{};
    final outRoms = <Map<String, dynamic>>[];
    final romsDir = Directory('${root.path}/roms');
    final local = romsDir.existsSync() ? [for (final f in romsDir.listSync().whereType<File>()) f] : <File>[];
    final have = <String>{};
    var opened = false;
    for (final r in roms) {
      final j = Map<String, dynamic>.from(r.toJson())..remove('uri')..remove('cue')..remove('tracks');
      var ext = r.ext, ok = r.ext == 'm3u';
      if (games && r.ext != 'm3u') {
        if (r.uri == null) {
          for (final f in local) {
            final n = f.uri.pathSegments.last;
            if (n.startsWith('${r.id}.') && f.lengthSync() > 0) { add(ArcadeItem('rom', 'roms/$n', f.lengthSync(), rom: r.id, path: f.path)); ok = true; }
          }
          if (!ok) ok = false;
        } else if (r.cue != null && r.tracks.isNotEmpty) {
          var text = r.cue!, i = 0, all = true;
          for (final MapEntry(key: name, value: uri) in r.tracks.entries) {
            final te = extOf(name).isEmpty ? 'bin' : extOf(name), rel = 'roms/${r.id}_t$i.$te';
            opened = true;
            final p = await ArcadeTransfer.openLinked(uri);
            final sz = p == null ? -1 : (() { try { return File(p).statSync().size; } catch (_) { return -1; } })();
            if (p == null || sz <= 0) { all = false; i++; continue; }
            add(ArcadeItem('rom', rel, sz, rom: r.id, path: p, uri: uri));
            text = text.replaceAllMapped(RegExp('(FILE\\s+)"?${RegExp.escape(name)}"?', caseSensitive: false), (m) => '${m.group(1)}"${rel.split('/').last}"');
            i++;
          }
          if (all) { cues[r.id] = text; ext = 'cue'; ok = true; }
        } else {
          opened = true;
          final p = await ArcadeTransfer.openLinked(r.uri!);
          final sz = p == null ? -1 : (() { try { return File(p).statSync().size; } catch (_) { return -1; } })();
          if (p != null && sz > 0) {
            add(ArcadeItem('rom', 'roms/${r.id}.${r.ext}', sz, rom: r.id, path: p, uri: r.uri));
            if (r.system == 'psx' && (r.ext == 'bin' || r.ext == 'img')) { cues[r.id] = cueFor('${r.id}.${r.ext}'); ext = 'cue'; }
            ok = true;
          }
        }
      }
      j['ext'] = ext;
      j['present'] = ok;
      if (ok) have.add(r.id);
      outRoms.add(j);
    }
    if (opened) await ArcadeTransfer.closeLinked();
    // v2.39.1: games for the other emulator apps (PlayStation 2 in NetherSX2, GameCube and Wii in Dolphin). Black Book only holds a link
    // to these; the game file itself is read through the link and sent, so the other phone can link its own copy.
    final extOut = <Map<String, dynamic>>[];
    final skipped = <String>[];
    if (games && consoles) {
      for (final g in ExtStore.i.games) {
        if (g.uri.isEmpty || g.size <= 0 || !await ArcadeTransfer.linkReadable(g.uri)) { skipped.add(g.name); continue; }
        final safe = g.name.split(RegExp(r'[\\/]')).last.replaceAll(RegExp(r'[^A-Za-z0-9._ ()\[\]-]'), '_'), rel = 'ext/${g.id}/${safe.isEmpty ? 'game' : safe}';
        if (!safeArcadeRel(rel)) { skipped.add(g.name); continue; }
        add(ArcadeItem('ext', rel, g.size, uri: g.uri));
        extOut.add({'id': g.id, 'app': g.app, 'name': g.name, 'size': g.size, 'rel': rel, if (g.sha != null) 'sha': g.sha});
      }
    }
    // saves, states and any other per-game file (never BIOS, scratch or play links)
    if (root.existsSync()) {
      for (final top in root.listSync().whereType<Directory>()) {
        final name = top.uri.pathSegments.where((x) => x.isNotEmpty).last;
        if (kArcadeSkip.contains(name) || name == 'roms') continue;
        for (final f in top.listSync(recursive: true).whereType<File>()) {
          final sz = f.lengthSync();
          if (sz <= 0) continue;
          final rel = f.path.substring(root.path.length + 1).replaceAll('\\', '/');
          if (!safeArcadeRel(rel) || rel.contains('.import-') || rel.contains('.before-')) continue;
          final base = rel.split('/').last, id = base.split('.').first;
          final role = RegExp(r'\.sav$').hasMatch(base) && ids.contains(id) ? 'save' : RegExp(r'\.st[1-3]$').hasMatch(base) && ids.contains(id) ? 'state' : 'extra';
          add(ArcadeItem(role, rel, sz, rom: ids.contains(id) ? id : null, path: f.path));
        }
      }
    }
    return ArcadeInventory(items, {
      'roms': outRoms, 'options': options, 'haptics': haptics, 'controls': showControls, 'opacity': controlsOpacity,
      'cues': cues,
      if (extOut.isNotEmpty) 'ext': extOut,
      'files': [for (final i in items) {'rel': i.rel, 'role': i.role, if (i.rom != null) 'rom': i.rom, 'size': i.size}],
    }, cues, skipped);
  }

  /// After games, saves or states were put in place: mark each game present when its file is here, write each PlayStation cue
  /// sheet that came with a game from the BlackBook folder, and rebuild a multi-disc game's .m3u. Existing games keep their records.
  Future<void> refreshPresent({Map? cues}) async {
    final dir = (await this.dir('roms')).path;
    await repairLinks();
    for (final e in (cues ?? const {}).entries) {
      final r = roms.where((x) => x.id == e.key).firstOrNull, f = File('$dir/${e.key}.cue');
      if (r != null && !f.existsSync()) await f.writeAsString('${e.value}', flush: true);
    }
    for (final r in roms.where((x) => x.ext != 'm3u')) {
      r.present = r.uri != null || File('$dir/${r.id}.${r.ext}').existsSync();
    }
    for (final g in roms.where((x) => x.ext == 'm3u')) {
      final parts = [for (final id in g.discs) roms.where((x) => x.id == id).firstOrNull].whereType<Rom>().toList();
      g.present = parts.isNotEmpty && parts.every((p) => p.present);
      if (g.present && parts.every((p) => p.uri == null)) await File('$dir/${g.id}.m3u').writeAsString(parts.map((p) => '${p.id}.${p.ext}').join('\n'), flush: true);
    }
  }
}

/// v2.39.1: what to tell the person when a game will not start, in plain words (never a raw platform error).
String playErrorText(Object e) {
  final t = '$e';
  if (e is String && !t.contains('PlatformException')) return t;
  if (t.contains('Permission Denial') || t.contains('ACTION_OPEN_DOCUMENT') || t.contains('extemu') || t.contains('PlatformException')) {
    return 'This game\'s file is not on this phone. It was linked to a folder on another phone. Ask for it to be sent again with Arcade transfer, or add the game from your own files.';
  }
  return 'Could not start this game: $t';
}

/// The game's file must be reachable before the core is started. Throws a plain message when it is not.
Future<void> ensureGameFile(EmuStore s, Rom r) async {
  if (r.ext == 'm3u') return;
  await s.repairLinks(only: r);
  if (r.uri != null ? !r.present : !File(await s.romPath(r)).existsSync()) {
    r.present = false;
    throw 'This game needs its file. Ask for it to be sent again with Arcade transfer, or add the game from your own files.';
  }
}

/// New save files are written before restore mutates records. Originals are
/// renamed aside only at commit, so a caught failure can restore them without
/// needing enough free space to write a second copy.
class EmuRestoreStage {
  final _files = <({File target, File staged, File previous, bool existed})>[];
  final _installed = <String>{};
  /// Saves listed in the file but not in it (skipped).
  int skipped = 0;
  /// v2.39: game and other files staged from a full transfer.
  int files = 0;

  static Future<EmuRestoreStage> prepare(Map j, Uint8List? Function(String) media, {bool Function(String)? has, Future<void> Function(String name, String dest)? extract}) async {
    final out = EmuRestoreStage();
    final store = EmuStore.i;
    final roms = {for (final r in store.roms) r.id: r, for (final r in (j['roms'] as List? ?? [])) '${r['id']}': Rom.fromJson(r)};
    final nonce = DateTime.now().microsecondsSinceEpoch;
    try {
      for (final s in (j['saves'] as List? ?? [])) {
        final id = s['rom'], kind = s['kind'];
        if (id is! String || !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id) || !['sav', 'st1', 'st2', 'st3'].contains(kind)) throw const FormatException('Invalid arcade save');
        final name = '${s['file'] ?? ''}';
        final rom = roms[id], bytes = extract == null ? media(name) : null;
        // v2.38.6: a save the file doesn't hold (empty file when it was made, or the game isn't listed) is skipped, not a failed restore
        if (rom == null || name.isEmpty || (extract == null ? bytes == null : !(has?.call(name) ?? true))) { out.skipped++; continue; }
        final path = kind == 'sav' ? await store.sramPath(rom) : await store.statePath(rom, int.parse((kind as String).substring(2)));
        if (out._files.any((f) => f.target.path == path)) throw const FormatException('Duplicate arcade save');
        final target = File(path), staged = File('$path.import-$nonce'), previous = File('$path.before-$nonce');
        out._files.add((target: target, staged: staged, previous: previous, existed: await target.exists()));
        if (extract != null) { await extract(name, staged.path); } else { await staged.writeAsBytes(bytes!, flush: true); }
      }
      // v2.39: game files, saves and other per-game files that came along in a full transfer (`files`). A game already on this phone
      // (same checksum, same size) is left alone.
      final root = (await EmuStore.root()).path;
      for (final f in (j['files'] as List? ?? const [])) {
        final rel = f is Map ? f['rel'] : null, name = f is Map ? '${f['file'] ?? ''}' : '';
        if (!safeArcadeRel(rel)) throw const FormatException('Invalid arcade file');
        if (name.isEmpty || (extract == null ? media(name) == null : !(has?.call(name) ?? true))) { out.skipped++; continue; }
        final path = '$root/$rel', target = File(path);
        if (f['role'] == 'rom' && await target.exists() && await target.length() == ((f['size'] as num?)?.toInt() ?? -1)) continue;
        if (out._files.any((x) => x.target.path == path)) throw const FormatException('Duplicate arcade file');
        await target.parent.create(recursive: true);
        final staged = File('$path.import-$nonce'), previous = File('$path.before-$nonce');
        out._files.add((target: target, staged: staged, previous: previous, existed: await target.exists()));
        if (extract != null) { await extract(name, staged.path); } else { await staged.writeAsBytes(media(name)!, flush: true); }
        out.files++;
      }
      return out;
    } catch (_) { await out.rollback(); rethrow; }
  }

  Future<void> commit() async {
    for (final f in _files) {
      if (f.existed) await f.target.rename(f.previous.path);
      await f.staged.rename(f.target.path);
      _installed.add(f.target.path);
    }
  }

  Future<void> rollback() async {
    for (final f in _files.reversed) {
      if (await f.previous.exists()) {
        if (await f.target.exists()) await f.target.delete();
        await f.previous.rename(f.target.path);
      } else if (_installed.contains(f.target.path) && await f.target.exists()) {
        await f.target.delete();
      }
      if (await f.staged.exists()) await f.staged.delete();
    }
  }

  Future<void> finish() async {
    for (final f in _files) {
      try { if (await f.previous.exists()) await f.previous.delete(); } catch (_) {}
    }
  }
}

/// Thin Dart wrapper over the native host (MethodChannel 'blackbook/emu'). Tests swap [channel] for a mock.
class EmuHost {
  static MethodChannel channel = const MethodChannel('blackbook/emu');
  static void Function(Uint8List b)? _link;
  /// v2.21: outgoing link-cable records from the core ('linkTx' calls from the native side).
  static set linkHandler(void Function(Uint8List b)? f) { _link = f; _listen(); }
  /// v2.28 controller test: (pad id, libretro button or -1, down) while [padTest] is on.
  static void Function(String id, int key, bool down)? _pad;
  static set padHandler(void Function(String id, int key, bool down)? f) { _pad = f; _listen(); }
  static void _listen() => channel.setMethodCallHandler((call) async {
        if (call.method == 'linkTx' && call.arguments is Uint8List) _link?.call(call.arguments as Uint8List);
        if (call.method == 'padKey' && call.arguments is Map) { final a = call.arguments as Map; _pad?.call('${a['id']}', (a['k'] as int?) ?? -1, a['down'] == true); }
        // v2.31: padsChanged, padJoin, padMenu, padRawKey, padRawAxes
        if (const {'padsChanged', 'padJoin', 'padMenu', 'padRawKey', 'padRawAxes'}.contains(call.method)) padEvents.add((call.method, call.arguments is Map ? call.arguments as Map : const {}));
        return null;
      });
  /// v2.28 connected game controllers: {id (stable descriptor), name, external}.
  static Future<List<Map>> pads() async { try { return [for (final p in await channel.invokeMethod<List>('pads') ?? const []) p as Map]; } catch (_) { return const []; } }
  /// Pad id → port 0..3. Port 0 stays with the app (player 1); 1-3 go straight to the core.
  static Future<void> padPorts(Map<String, int> ports) async { try { await channel.invokeMethod('padPorts', {'ports': ports}); } catch (_) {} }
  /// v2.31 controller events from the native side.
  static final padEvents = StreamController<(String, Map)>.broadcast();
  static void listenPads() => _listen();
  static Future<void> padProfiles(Map<String, Map<String, Object>> p, {int kbPort = -1, Map<String, int> kb = const {}, bool join = false}) async { try { await channel.invokeMethod('padProfiles', {'p': p, 'kbPort': kbPort, 'kb': kb, 'join': join}); } catch (_) {} }
  static Future<void> padRaw(bool on) async { try { await channel.invokeMethod('padRaw', {'on': on}); } catch (_) {} }
  static Future<List<Map>> padBattery() async { try { return [for (final p in await channel.invokeMethod<List>('padBattery') ?? const []) p as Map]; } catch (_) { return const []; } }
  static Future<void> btSettings() async { try { await channel.invokeMethod('btSettings'); } catch (_) {} }
  static Future<void> padTest(bool on) async { try { await channel.invokeMethod('padTest', {'on': on}); } catch (_) {} }
  static Future<List<String>> available() async => [for (final s in (await channel.invokeMethod<List>('available')) ?? []) (s as String).replaceAll(RegExp(r'^lib|\.so$'), '')];
  static Future<Map?> loadCore(String id) async { final s = await channel.invokeMethod<String>('loadCore', {'core': id}); return s == null ? null : jsonDecode(s); }
  static Future<List<Map>> options() async => [for (final o in jsonDecode(await channel.invokeMethod<String>('options') ?? '[]')) o as Map];
  static Future<void> setOption(String k, String v) => channel.invokeMethod('setOption', {'key': k, 'value': v});
  static Future<Map?> start({required String rom, required String sys, required String saveDir, required String sram, int w = 240, int h = 160}) async {
    final r = await channel.invokeMethod<Map>('start', {'rom': rom, 'sys': sys, 'saveDir': saveDir, 'sram': sram, 'w': w, 'h': h});
    return r == null ? null : {'texture': r['texture'], ...jsonDecode(r['av'] as String) as Map};
  }
  static Future<void> stop() => channel.invokeMethod('stop');
  static Future<void> pause(bool on) => channel.invokeMethod('pause', {'on': on});
  static Future<void> speed(int x) => channel.invokeMethod('speed', {'x': x});
  static Future<void> input(int mask, {int port = 0}) => channel.invokeMethod('input', {'port': port, 'mask': mask});
  /// v2.22: a second gamepad plays as player 2 on this phone.
  static Future<void> twoPlayers(bool on) => channel.invokeMethod('twoPlayers', {'on': on});
  /// v2.23: analogue sticks, packed lx | ly << 8 | rx << 16 | ry << 24 (0..255, 128 centre).
  static Future<void> analog(int packed, {int port = 0}) => channel.invokeMethod('analog', {'port': port, 'v': packed.toSigned(32)});
  static Future<void> portDevice(int port, int dev) => channel.invokeMethod('portDevice', {'port': port, 'dev': dev});
  static Future<void> reset() => channel.invokeMethod('reset');
  static Future<int?> saveSram() => channel.invokeMethod<int>('saveSram');
  static Future<int?> saveState(String p) => channel.invokeMethod<int>('saveState', {'path': p});
  static Future<int?> loadState(String p) => channel.invokeMethod<int>('loadState', {'path': p});
}

/// Gamepad / keyboard → libretro id. Bluetooth & USB pads arrive as these logical keys on Android.
final Map<LogicalKeyboardKey, int> padKeys = {
  LogicalKeyboardKey.arrowUp: Pad.up, LogicalKeyboardKey.arrowDown: Pad.down, LogicalKeyboardKey.arrowLeft: Pad.left, LogicalKeyboardKey.arrowRight: Pad.right,
  LogicalKeyboardKey.gameButtonA: Pad.b, LogicalKeyboardKey.gameButtonB: Pad.a, // Xbox-style A (bottom) = Nintendo B, matching position
  LogicalKeyboardKey.gameButtonX: Pad.y, LogicalKeyboardKey.gameButtonY: Pad.x,
  LogicalKeyboardKey.gameButtonLeft1: Pad.l, LogicalKeyboardKey.gameButtonRight1: Pad.r,
  LogicalKeyboardKey.gameButtonLeft2: Pad.l2, LogicalKeyboardKey.gameButtonRight2: Pad.r2,
  LogicalKeyboardKey.gameButtonStart: Pad.start, LogicalKeyboardKey.gameButtonSelect: Pad.select,
  LogicalKeyboardKey.keyZ: Pad.b, LogicalKeyboardKey.keyX: Pad.a, LogicalKeyboardKey.keyA: Pad.l, LogicalKeyboardKey.keyS: Pad.r,
  LogicalKeyboardKey.enter: Pad.start, LogicalKeyboardKey.backspace: Pad.select,
};
