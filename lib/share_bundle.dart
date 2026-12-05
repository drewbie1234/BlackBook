// v2.0 – Sharing core: build a .blackbook bundle (zip of bundle.json + media), encrypt it (PIN or session key),
// open it, preview it, detect duplicates and apply it (Keep both / Replace / Merge).
// UI-free, so it is unit-tested end to end.
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'dart:convert';
import 'package:cryptography/cryptography.dart' show Argon2id;
import 'dart:typed_data';
import 'package:archive/archive.dart' show ZipDecoder;
import 'zip_strict.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';
import 'add_content.dart';
import 'data.dart';
import 'sop_migrate.dart' show sopToJob, sopFingerprint;
import 'safety.dart';
import 'crew.dart' show CrewStore;
import 'emu_store.dart' show EmuStore, EmuRestoreStage, ArcadeTransfer;
import 'emu_cores.dart' show extOf;
import 'team.dart' show TeamStore;
import 'docs.dart';
import 'parts.dart';
import 'projects.dart';
import 'shift.dart';
import 'store.dart';
import 'tree.dart';
import 'vault.dart';
import 'vault_crypto.dart' as vc;
import 'video_io.dart' if (dart.library.js_interop) 'video_io_web.dart' as media_io;

const bundleMagic = 'FIXIT1';

/// Me profile (name etc.), wired by me.dart so the bundle stays UI-free.
Map<String, dynamic> Function() profileRef = () => {};
Future<void> Function(Map) restoreProfile = (_) async {};

class ShareOpts {
  bool photos, videos, voice, docs;
  /// v2.33.2: items the user crossed out (by identity: Job, JobStep, Asset, PartRec, Sop, DocRec, Photo, VideoClip, VoiceNote).
  final Set<Object> skip = Set.identity();
  ShareOpts({this.photos = true, this.videos = true, this.voice = true, this.docs = true});
}

/// v2.33.2: one item the share sheet can cross out. [parent] is what it belongs to (a step's job, a photo's step…).
class ShareEntry {
  final String kind; // machines, jobs, steps, photos, videos, voice notes, parts, SOPs, documents
  final Object obj;
  final String label;
  final int bytes;
  final Object? parent;
  ShareEntry(this.kind, this.obj, this.label, {this.bytes = 0, this.parent});
}

/// Hooks so tests run without files or a vault.
class MediaRef {
  final String name, kind, ext;
  final int size;
  final Uint8List? bytes;
  final String? path, asset;
  final bool enc;
  const MediaRef({required this.name, required this.kind, required this.ext, required this.size, this.bytes, this.path, this.asset, this.enc = false});
}

class ShareIO {
  /// Read a stored media file (plain bytes). Vault-encrypted files are decrypted by [openVault].
  static Future<Uint8List?> Function(String path) read = (_) async => null;
  /// Size of a stored media file, without reading it. Tests and the app wire this.
  static Future<int> Function(String path) sizeOf = (_) async => 0;
  /// Write received media; return its new path, or null to keep it inline.
  static Future<String?> Function(Uint8List bytes, String ext) write = (_, _) async => null;
  /// Copy a packed file into app media storage without loading it all.
  static Future<String?> Function(String src, String ext) writeFile = (_, _) async => null;
  static Future<void> Function(String path) remove = media_io.remove;
  /// Read a file bundled with the app (demo photos, clips, voice, PDFs).
  static Future<Uint8List?> Function(String asset) readAsset = (a) async {
    try { return (await rootBundle.load(a)).buffer.asUint8List(); } catch (_) { return null; }
  };
  static Future<Uint8List> Function(Uint8List) openVault = (b) async => VaultStore.i.openBlob(b);
  static Future<Uint8List> Function(Uint8List) sealVault = (b) async => VaultStore.i.sealBlob(b);
}

class Bundle {
  final Map<String, dynamic> json;
  final Map<String, Uint8List> media;
  /// Per attachment type: count and bytes packed (set when built on this phone).
  final Map<String, (int, int)> stats;
  /// v2.33.2: the items packed, per kind (built on this phone only).
  final Map<String, List<ShareEntry>> items;
  /// Sources for a streamed pack (paths, not always loaded).
  final List<MediaRef> refs;
  bool Function(String name)? hasMediaFn;
  Future<Uint8List?> Function(String name)? readMediaFn;
  Future<void> Function(String name, String dest)? extractMediaFn;
  Future<String?> Function(String name, String ext, {bool vault, bool document})? stageMediaFn;
  Future<void> Function()? closeFn;
  /// v2.39: the vault's data key once the person typed the sending phone's vault passcode (a Full restore then brings the vault).
  Uint8List? vaultKey;
  int? packedMediaBytes;
  int? packedMediaCount;
  /// v2.39.3: the restore categories ticked on the Import screen (see restore_pick.dart). null = everything, as before. A Full restore
  /// then replaces only these on the phone and leaves the rest as it is.
  Set<String>? only;
  bool inc(String cat) => only == null || only!.contains(cat);
  Bundle(this.json, this.media, [this.stats = const {}, this.items = const {}, this.refs = const []]);
  int get mediaBytes => packedMediaBytes ?? (refs.isNotEmpty && media.isEmpty ? refs.fold(0, (a, r) => a + r.size) : media.values.fold(0, (a, b) => a + b.length));
  int get mediaCount => packedMediaCount ?? (refs.isNotEmpty && media.isEmpty ? refs.length : media.length);
  bool hasMedia(String name) => media.containsKey(name) || refs.any((r) => r.name == name) || (hasMediaFn?.call(name) ?? false);
  Future<Uint8List?> readMedia(String? name) async {
    if (name == null) return null;
    if (media.containsKey(name)) return media[name];
    return readMediaFn?.call(name);
  }
  Future<void> close() async { await closeFn?.call(); }
  String get kind => json['kind'];
  String get title => json['title'] ?? '';
  List get jobs => json['jobs'] ?? const [];
  List get parts => json['parts'] ?? const [];
  Map get sops => json['sops'] ?? const {};
  List get assetsJ => json['assets'] ?? const [];
  List get groups => json['groups'] ?? const [];
  List get vault => json['vault'] ?? const [];
  List get docs => json['docs'] ?? const [];
  Map get refAssets => json['refAssets'] ?? const {};
  bool get full => kind == 'full';
  /// Older v2.x bundles have no manifest: a full transfer is 'app', anything else is read from its kind.
  Map get manifest => json['manifest'] as Map? ?? const {};
  String get scope => manifest['scope'] ?? scopeOfKind(kind);
  String get section => manifest['section'] ?? sectionOfKind(kind);
  bool get legacy => json['manifest'] == null;
  Map<String, int> get counts => manifest['counts'] is Map ? Map<String, int>.from(manifest['counts']) : countsOfJson(json);
  List get projectsJ => json['projects'] ?? const [];
  /// e.g. 'SECTION · Parts · 32 items' or 'ITEM · SOP'.
  String get badge => scopeBadge(scope, section, counts);
}

const appVersion = '2.39.4';

/// v2.39: what Arcade holds in a file: games, saves, states, other files, and the size. Older files only have saves.
({int games, int saves, int states, int other, int bytes, bool gameFiles})? arcadeSummary(Map j) {
  final a = j['arcade'];
  if (a is! Map) return null;
  final files = [for (final f in (a['files'] as List? ?? const [])) if (f is Map) f];
  if (files.isEmpty) {
    final n = (a['saves'] as List? ?? const []).length;
    return n == 0 && (a['roms'] as List? ?? const []).isEmpty ? null : (games: 0, saves: n, states: 0, other: 0, bytes: 0, gameFiles: false);
  }
  int c(String r) => files.where((f) => f['role'] == r).length;
  final have = {for (final f in files) if (f['role'] == 'rom') '${f['rom']}'};
  final roms = [for (final r in (a['roms'] as List? ?? const [])) if (r is Map) r];
  final games = roms.where((r) => r['of'] == null && (have.contains('${r['id']}') || ((r['discs'] as List?) ?? const []).any((d) => have.contains('$d')))).length;
  return (games: games, saves: c('save'), states: c('state'), other: c('extra'), bytes: files.fold<int>(0, (x, f) => x + ((f['size'] as num?)?.toInt() ?? 0)), gameFiles: have.isNotEmpty);
}
/// Shown in the manifest; editable later. The device model isn't read (no extra permission).
final deviceName = ValueNotifier<String>('Black Book phone');
const sectionLabel = {'assets': 'Assets', 'jobs': 'Jobs', 'sops': 'Procedures (become jobs)', 'parts': 'Parts', 'docs': 'Docs & manuals', 'projects': 'Projects', 'vault': 'Vault', 'shift': 'Shift', 'all': 'Everything'};
const _singular = {'assets': 'Asset', 'jobs': 'Job', 'sops': 'SOP', 'parts': 'Part', 'docs': 'Document', 'projects': 'Project', 'vault': 'Login', 'shift': 'Shift'};

String scopeOfKind(String k) => switch (k) { 'full' => 'app', 'group' || 'category' => 'group', 'section' => 'section', _ => 'item' };
String sectionOfKind(String k) => switch (k) {
  'full' => 'all', 'job' => 'jobs', 'part' || 'category' => 'parts', 'sop' => 'sops', 'asset' || 'group' => 'assets', 'vault' => 'vault', 'doc' => 'docs', 'project' => 'projects', _ => k };

/// Items per section carried by a bundle json.
Map<String, int> countsOfJson(Map json) => {
  'assets': (json['assets'] as List?)?.length ?? 0, 'groups': (json['groups'] as List?)?.length ?? 0, 'jobs': (json['jobs'] as List?)?.length ?? 0,
  'sops': (json['sops'] as Map?)?.length ?? 0, 'parts': (json['parts'] as List?)?.length ?? 0, 'docs': (json['docs'] as List?)?.length ?? 0,
  'projects': (json['projects'] as List?)?.length ?? 0, 'vault': (json['vault'] as List?)?.length ?? 0, 'shift': json['shift'] is Map ? 1 : 0,
}..removeWhere((_, v) => v == 0);

String scopeBadge(String scope, String section, Map<String, int> counts) {
  final n = section == 'all' ? counts.entries.where((e) => e.key != 'groups').fold<int>(0, (a, e) => a + e.value) : (counts[section] ?? 0);
  return switch (scope) {
    'app' => 'APP · Everything · $n items',
    'section' => 'SECTION · ${sectionLabel[section] ?? section}${section == 'shift' ? '' : ' · $n item${n == 1 ? '' : 's'}'}',
    'group' => 'GROUP · ${sectionLabel[section] ?? section} · $n item${n == 1 ? '' : 's'}',
    _ => 'ITEM · ${_singular[section] ?? section}',
  };
}

/// Does a bundle fit the section the user is importing into? null = fits.
String? sectionMismatch(Bundle b, String here) {
  if (b.scope == 'app' || b.section == here) return null;
  return 'This is a ${sectionLabel[b.section] ?? b.section} ${b.scope == 'item' ? 'item' : b.scope}, not ${sectionLabel[here] ?? here}.';
}

/// Replace is offered for app and section scopes (replace all of that section) and for groups/categories (replace what's inside).
bool canReplace(Bundle b) => b.scope != 'item';


// ───────────────────────── building ─────────────────────────
class _Builder {
  final ShareOpts o;
  final media = <String, Uint8List>{};
  final refs = <String>{};
  final stats = <String, (int, int)>{};
  /// Every item packed, per kind (for the share sheet's lists).
  final items = <String, List<ShareEntry>>{};
  Object? _parent;
  String _where = '';
  bool _skip(Object x) => o.skip.contains(x);
  void _rec(String kind, Object obj, String label, {int bytes = 0}) => (items[kind] ??= []).add(ShareEntry(kind, obj, label, bytes: bytes, parent: _parent));
  String _lab(String l, String fallback) => [if (l.trim().isNotEmpty) l.trim() else fallback, if (_where.isNotEmpty) _where].join(' · ');

  final mediaRefs = <MediaRef>[];
  final bool loadBytes;
  _Builder(this.o, {this.loadBytes = true});

  Future<String?> _add({Uint8List? inline, String? path, String? asset, bool enc = false, required String ext, required String kind, int? knownSize}) async {
    Uint8List? bytes = (inline != null && inline.isNotEmpty) ? inline : null;
    var size = bytes?.length ?? knownSize ?? 0;
    if (size == 0 && path != null) size = await ShareIO.sizeOf(path);
    if (loadBytes || (bytes == null && path == null)) {
      bytes = await _bytes(inline: inline, path: path, enc: enc, asset: asset);
      if (bytes == null || bytes.isEmpty) return null;
      size = bytes.length;
    } else if (bytes == null && path == null && asset == null) {
      return null;
    }
    final n = 'media/${mediaRefs.length + 1}.$ext';
    mediaRefs.add(MediaRef(name: n, kind: kind, ext: ext, size: size, bytes: loadBytes ? bytes : (path == null ? bytes : null), path: path, asset: asset, enc: enc));
    if (bytes != null && loadBytes) media[n] = bytes;
    final s = stats[kind] ?? (0, 0);
    stats[kind] = (s.$1 + 1, s.$2 + size);
    return n;
  }

  /// Every attachment is packed: app files, decrypted vault files and app-bundled demo assets.
  Future<Uint8List?> _bytes({Uint8List? inline, String? path, bool enc = false, String? asset}) async {
    if (inline != null && inline.isNotEmpty) return inline;
    if (path != null) {
      final b = await ShareIO.read(path);
      if (b != null && b.isNotEmpty) return enc ? ShareIO.openVault(b) : b;
    }
    if (asset != null) {
      final b = await ShareIO.readAsset(asset);
      if (b != null && b.isNotEmpty) return b;
    }
    return null;
  }

  Future<Map<String, dynamic>?> photo(Photo p) async {
    if (!o.photos || _skip(p)) return null;
    final n = await _add(inline: p.bytes, path: p.path, asset: p.asset, ext: 'jpg', kind: 'Photos');
    _rec('photos', p, _lab(p.label, 'Photo'), bytes: n == null ? 0 : mediaRefs.last.size);
    if (n == null) return p.asset == null ? null : {'a': p.asset, 'l': p.label};
    return {'m': n, if (p.asset != null) 'a': p.asset, 'l': p.label};
  }

  Future<List> photos(List<Photo> ps) async => [for (final p in ps) await photo(p)].whereType<Map>().toList();

  Future<Map<String, dynamic>?> clip(VideoClip k) async {
    if (!o.videos || _skip(k)) return null;
    final j = k.toJson()..remove('p')..remove('u')..['e'] = false;
    final n = await _add(path: k.path, enc: k.enc, asset: k.asset, ext: 'mp4', kind: 'Videos', knownSize: k.size > 0 ? k.size : null);
    _rec('videos', k, _lab(k.label, 'Video'), bytes: n == null ? 0 : mediaRefs.last.size);
    if (n == null) return k.asset != null ? j : null;
    return j..['m'] = n;
  }

  Future<Map<String, dynamic>?> voice(VoiceNote v) async {
    if (_skip(v)) return null;
    final j = v.toJson()..remove('p')..remove('u')..['e'] = false;
    if (!o.voice) return j..['textOnly'] = true;
    final n = await _add(path: v.path, enc: v.enc, asset: v.asset, ext: 'm4a', kind: 'Voice notes', knownSize: v.size > 0 ? v.size : null);
    _rec('voice notes', v, _lab(v.transcript.length > 30 ? '${v.transcript.substring(0, 30)}…' : v.transcript, 'Voice note'), bytes: n == null ? 0 : mediaRefs.last.size);
    if (n == null) return v.asset != null ? j : (j..['textOnly'] = true);
    return j..['m'] = n;
  }

  Future<Map<String, dynamic>> job(Job j) async {
    refs.addAll(j.machines);
    _parent = null; _where = '';
    _rec('jobs', j, '${j.id} ${j.title}'.trim());
    _parent = j; _where = j.id;
    final info = await content(j.info);
    final steps = <Map<String, dynamic>>[];
    var n = 0;
    for (final s in j.steps) {
      n++;
      if (_skip(s)) continue;
      _parent = j; _where = j.id;
      _rec('steps', s, 'Step $n · ${s.text.length > 40 ? '${s.text.substring(0, 40)}…' : s.text} · ${j.id}');
      _parent = s; _where = 'Step $n · ${j.id}';
      steps.add(
          {
            'text': s.text, 'voice': s.voice, 'docs': o.docs ? s.docs : <String>[], 'parts': s.parts,
            'photos': await photos(s.photos),
            'clips': [for (final k in s.clips) await clip(k)].whereType<Map>().toList(),
            'audio': [for (final v in s.audio) await voice(v)].whereType<Map>().toList(),
            if (s.info.isNotEmpty) 'info': await content(s.info),
            if (!s.safety.isEmpty) 'safety': s.safety.toJson(), if (s.done) 'done': true,
          });
    }
    _parent = null; _where = '';
    return {'id': j.id, 'assetId': j.assetId, 'assetIds': j.machines, 'title': j.title, 'alarm': j.alarm, 'date': j.date, 'notes': j.notes, 'projectId': j.projectId, if (j.fromSop != null) 'fromSop': j.fromSop, if (j.fromSopFingerprint != null) 'fromSopFingerprint': j.fromSopFingerprint, 'info': info, 'steps': steps, 'status': j.status, if (j.doneAt != null) 'doneAt': j.doneAt!.toIso8601String()};
  }

  Future<Map<String, dynamic>> part(PartRec p) async {
    refs.addAll(p.assetIds);
    _parent = null; _where = '';
    _rec('parts', p, [p.partNo, p.desc].where((x) => x.isNotEmpty).join(' · '));
    _parent = p; _where = p.partNo;
    return {'id': p.id, 'partNo': p.partNo, 'desc': p.desc, 'maker': p.maker, 'rs': p.rs, 'location': p.location, 'category': p.category, 'source': p.source, 'assets': p.assetIds.toList(), 'notes': p.notes, 'photos': await photos(p.photos), 'info': await content(p.info), if (p.stock != null) 'stock': p.stock, if (p.minStock != null) 'min': p.minStock};
  }

  Future<Map<String, dynamic>> asset(Asset a) async {
    final h = hubFor(a.id);
    _parent = null; _where = '';
    _rec('machines', a, machineName(a.id));
    _parent = a; _where = a.name;
    return {
      ...a.toJson(),
      'photo': a.photo == null ? null : await photo(a.photo!),
      'group': TreeStore.i.assetGroup[a.id],
      'hub': {'sops': h.sops, 'manuals': h.manuals, 'notes': h.notes, 'links': h.links, 'parts': [for (final p in h.parts) {'name': p.name, 'source': p.source, 'qty': p.qty}], 'photos': await photos(h.photos), 'info': await content(h.info)},
    };
  }

  /// The standard content list (vault Information, v2.8 item Information): media packed into the bundle.
  Future<List> content(List<ContentItem> l) async => [
        for (final c in l)
          if (c.photo != null)
            if (await photo(c.photo!) case final ph?) {'k': 'photo', 'ph': ph}
            else null
          else if (c.clip != null)
            if (await clip(c.clip!) case final v?) {'k': 'video', 't': c.text, 'v': v} else null
          else if (c.audio != null)
            if (await voice(c.audio!) case final au?) {'k': 'voice', 't': c.text, 'au': au} else null
          else if (c.kind == ContentKind.group)
            {'k': 'group', 't': c.text, 'pn': c.notes, 'at': c.at.toIso8601String(), 'ps': [for (final p in c.photos) await photo(p)].whereType<Map>().toList()}
          else if (c.kind != ContentKind.doc || o.docs)
            c.toJson()
      ].whereType<Map>().toList();

  Future<Map<String, dynamic>> vaultEntry(VaultEntry e) async {
    refs.addAll(e.assets);
    return {
      'id': e.id, 'title': e.title, 'user': e.user, 'pass': e.pass, 'host': e.host, 'assets': e.assets.toList(), 'fields': e.fields,
      'content': await content(e.content),
    };
  }

  Future<Map<String, dynamic>?> doc(DocRec d) async {
    if (!o.docs || _skip(d)) return null;
    final j = d.toJson();
    _parent = null; _where = '';
    String? n;
    if (d.path.startsWith('asset:')) {
      n = await _add(asset: d.path.substring(6), ext: d.type, kind: 'Documents');
    } else {
      n = await _add(path: d.path, ext: d.type, kind: 'Documents', knownSize: d.size > 0 ? d.size : null);
    }
    _rec('documents', d, d.title, bytes: n == null ? 0 : mediaRefs.last.size);
    if (n == null) return d.path.startsWith('asset:') ? j : null;
    j['m'] = n;
    if (!d.path.startsWith('asset:')) j.remove('path');
    return j;
  }
}

List<Job> get _allJobs => jobs;

/// 'Wash station #1 · Cell 2': the name plus its group, so same-named machines in different cells are clear.
String machineName(String id) {
  final a = assets.where((a) => a.id == id).firstOrNull;
  if (a == null) return id;
  final g = TreeStore.i.assetGroup[a.id];
  final gn = g == null ? null : TreeStore.i.groups.where((x) => x.id == g).map((x) => x.name).firstOrNull;
  return gn == null ? a.name : '${a.name} · $gn';
}
List<Asset> get _allAssets => assets;

/// What to share.
class ShareTarget {
  final String kind; // job, part, sop, asset, group, vault, full
  final String title;
  final List<Job> jobs;
  final List<PartRec> parts;
  final List<Sop> sops;
  final List<Asset> assets;
  final List<Group> groups;
  final List<VaultEntry> vault;
  final List<DocRec> docs;
  final List<Project> projects;
  final bool shift;
  /// v2.39 Full transfer: put the vault in as its sealed, passcode-protected form (never as plain logins), and every Arcade file
  /// (the games the person imported, saves, states, other per-game files; never BIOS).
  final bool sealVault, gameFiles;
  /// app | section | group | item. Derived from [kind] when not given.
  final String scope;
  /// assets | jobs | sops | parts | docs | projects | vault | shift (the main type carried).
  final String section;
  ShareTarget(this.kind, this.title, {this.jobs = const [], this.parts = const [], this.sops = const [], this.assets = const [], this.groups = const [], this.vault = const [], this.docs = const [], this.projects = const [], this.shift = false, this.sealVault = false, this.gameFiles = false, String? scope, String? section})
      : scope = scope ?? scopeOfKind(kind), section = section ?? sectionOfKind(kind);

  /// Everything in one app section ("all Parts", "all Jobs", ...).
  factory ShareTarget.section(String sec) {
    final label = sectionLabel[sec] ?? sec;
    switch (sec) {
      case 'assets':
        final t = ShareTarget.ofAssets('section', 'All $label', List.of(_allAssets), groups: List.of(TreeStore.i.groups));
        return ShareTarget('section', t.title, assets: t.assets, groups: t.groups, scope: 'section', section: sec);
      case 'jobs': return ShareTarget('section', 'All $label', jobs: List.of(_allJobs), scope: 'section', section: sec);
      case 'sops': return ShareTarget('section', 'All $label', sops: [for (final t in allSopTitles()) sopFor(t)], scope: 'section', section: sec);
      case 'parts': return ShareTarget('section', 'All $label', parts: List.of(PartsStore.i.parts), scope: 'section', section: sec);
      case 'docs': return ShareTarget('section', 'All $label', docs: List.of(DocStore.i.docs), scope: 'section', section: sec);
      case 'projects': return ShareTarget('section', 'All $label', projects: List.of(ProjectStore.i.projects), scope: 'section', section: sec);
      case 'vault': return ShareTarget('section', 'All $label', vault: VaultStore.i.unlocked ? List.of(VaultStore.i.entries) : const [], scope: 'section', section: sec);
      case 'shift': return ShareTarget('section', 'Shift & leave', shift: true, scope: 'section', section: sec);
    }
    throw ArgumentError('Unknown section $sec');
  }

  /// A part category (group level for Parts).
  factory ShareTarget.partCategory(String cat) => ShareTarget('category', cat.isEmpty ? 'Uncategorised parts' : cat, parts: PartsStore.i.parts.where((p) => p.category == cat).toList(), scope: 'group', section: 'parts');
  factory ShareTarget.project(Project p) => ShareTarget('project', p.name, projects: [p], scope: 'item', section: 'projects');
  factory ShareTarget.doc(DocRec d) => ShareTarget('doc', d.title, docs: [d], scope: 'item', section: 'docs');

  /// A machine or cell with everything inside: sub-groups, machines, their jobs, parts, SOPs and documents.
  factory ShareTarget.group(Group g) {
    final t = TreeStore.i;
    final gs = [g, ...t.groups.where((x) => x.id != g.id && t.isUnder(x.id, g.id))];
    final x = ShareTarget.ofAssets('group', g.name, t.allAssets(g.id), groups: gs);
    return ShareTarget('group', g.name, assets: x.assets, groups: x.groups, jobs: x.jobs, parts: x.parts, sops: x.sops, docs: x.docs, scope: 'group', section: 'assets');
  }
  factory ShareTarget.ofAssets(String kind, String title, List<Asset> as, {List<Group> groups = const []}) {
    final ids = as.map((a) => a.id).toSet();
    final sopTitles = {for (final a in as) ...hubFor(a.id).sops, for (final e in sopLinks.entries) if (e.value.any(ids.contains)) e.key};
    return ShareTarget(kind, title,
        assets: as, groups: groups,
        jobs: _allJobs.where((j) => j.onAny(ids)).toList(),
        parts: PartsStore.i.parts.where((p) => p.assetIds.any(ids.contains)).toList(),
        sops: [for (final s in sopTitles) sopFor(s)],
        docs: DocStore.i.docs.where((d) => d.assets.any(ids.contains)).toList());
  }
  factory ShareTarget.full({bool withVault = false, bool sealVault = false, bool gameFiles = false}) => ShareTarget('full', 'Full transfer', sealVault: sealVault && VaultStore.i.unlocked, gameFiles: gameFiles,
      jobs: List.of(_allJobs), parts: List.of(PartsStore.i.parts), sops: [for (final t in allSopTitles()) sopFor(t)], assets: List.of(_allAssets), groups: List.of(TreeStore.i.groups),
      vault: withVault && VaultStore.i.unlocked ? List.of(VaultStore.i.entries) : const [], docs: List.of(DocStore.i.docs));
}

Future<Bundle> buildBundle(ShareTarget t, {ShareOpts? opts, String from = 'Black Book'}) async {
  final o = opts ?? ShareOpts();
  return planBundle(t, opts: o, from: from, loadBytes: true);
}

/// Walks [t] and builds the JSON plus media sources. When [loadBytes] is false, files are not read
/// into memory (size comes from the file length), so a large backup can be estimated or packed to disk.
Future<Bundle> planBundle(ShareTarget t, {ShareOpts? opts, String from = 'Black Book', bool loadBytes = true}) async {
  final o = opts ?? ShareOpts();
  final b = _Builder(o, loadBytes: loadBytes);
  // v2.33.2: crossed-out items stay out; a crossed-out machine also takes its jobs with it.
  final outAssets = {for (final a in t.assets) if (o.skip.contains(a)) a.id};
  final tJobs = [for (final j in t.jobs) if (!o.skip.contains(j) && !(j.machines.isNotEmpty && j.machines.every(outAssets.contains))) j];
  final tParts = [for (final p in t.parts) if (!o.skip.contains(p)) p];
  final tSops = [for (final s in t.sops) if (!o.skip.contains(s)) s];
  final tAssets = [for (final a in t.assets) if (!o.skip.contains(a)) a];
  final json = <String, dynamic>{
    'format': 'fixit', 'v': 1, 'kind': t.kind, 'title': t.title, 'from': from, 'created': DateTime.now().toIso8601String(),
    'jobs': [for (final j in tJobs) await b.job(j)],
    'parts': [for (final p in tParts) await b.part(p)],
    'sops': {for (final s in tSops) s.title: s.toJson()},
    'sopInfo': {for (final s in tSops) if (s.info.isNotEmpty) s.title: await b.content(s.info)},
    'sopLinks': {for (final s in tSops) if (sopLinks[s.title] != null) s.title: sopLinks[s.title]!.toList()},
    'assets': [for (final a in tAssets) await b.asset(a)],
    'groups': [for (final g in t.groups) g.toJson()],
    'vault': [for (final e in t.vault) await b.vaultEntry(e)],
    'docs': [for (final d in t.docs) await b.doc(d)].whereType<Map>().toList(),
  };
  for (final s in tSops) {
    b.refs.addAll(sopLinks[s.title] ?? {});
  }
  for (final s in tSops) { (b.items['SOPs'] ??= []).add(ShareEntry('SOPs', s, s.title)); }
  final included = tAssets.map((a) => a.id).toSet();
  // Machines that shared SOPs/parts/jobs point to but that aren't in the file (named with their cell).
  json['refAssets'] = {for (final id in b.refs.difference(included)) id: machineName(id)};
  if (t.kind != 'full') {
    if (t.projects.isNotEmpty) json['projects'] = [for (final p in t.projects) p.toJson()];
    if (t.shift) json['shift'] = ShiftStore.i.toJson();
  }
  json['manifest'] = {
    'scope': t.scope, 'section': t.section, 'type': t.kind, 'title': t.title, 'appVersion': appVersion, 'created': json['created'], 'device': deviceName.value,
    'counts': countsOfJson(json),
  };
  if (t.kind == 'full') {
    json['projects'] = [for (final p in ProjectStore.i.projects) p.toJson()];
    json['assetGroup'] = Map<String, String>.from(TreeStore.i.assetGroup);
    json['shift'] = ShiftStore.i.toJson();
    json['crew'] = CrewStore.i.toJson(); // v2.17
    json['safetyLib'] = SafetyStore.i.toJson(); // v2.34: custom PPE, isolation points, tools
    json['team'] = TeamStore.i.toJson(); // v2.20 Team centre (profiles, scores, crew key)
    if (t.gameFiles) {
      try { json['arcade'] = await arcadeWithFiles(b); } catch (e) { json['arcadeError'] = '${e.runtimeType}'; }
    } else {
      try { json['arcade'] = await EmuStore.i.backup((bytes, ext) async => (await b._add(inline: bytes, ext: ext, kind: 'game saves')) ?? ''); } catch (_) {} // v2.19: saves, not games
    }
    if (t.sealVault && VaultStore.i.unlocked) {
      final blob = await VaultStore.i.sealedExport();
      if (blob != null) {
        final files = <String, String>{};
        for (final path in List<String>.from(blob.remove('paths'))) {
          if (await ShareIO.sizeOf(path) <= 0) continue;
          final n = await b._add(path: path, ext: 'enc', kind: 'vault files');
          if (n != null) files[path] = n;
        }
        json['vaultSealed'] = {...blob, 'files': files};
      }
    }
    json['settings'] = {for (final e in StoredSettings.values.entries) e.key: e.value.value, for (final e in StoredSettings.ints.entries) e.key: e.value.value};
    json['inbox'] = [for (final p in inboxRef()) await b.photo(p)].whereType<Map>().toList();
    json['inboxGroups'] = await b.content(quickGroups);
    json['profile'] = Map<String, dynamic>.from(profileRef());
  }
  // Attachment counts and sizes exactly as packed, so the import screen shows the sender's figures.
  (json['manifest'] as Map)['media'] = {for (final e in b.stats.entries) e.key: [e.value.$1, e.value.$2]};
  return Bundle(json, b.media, b.stats, b.items, b.mediaRefs);
}

/// v2.39: the Arcade record for a Full transfer with every file the app can read (games, saves, states, other per-game files).
Future<Map<String, dynamic>> arcadeWithFiles(dynamic b) async {
  final inv = await EmuStore.i.arcadeInventory(games: true);
  final files = <Map<String, dynamic>>[];
  for (final i in inv.items) {
    final n = await b._add(path: i.path, ext: extOf(i.rel), kind: i.role == 'rom' ? 'game files' : 'game saves', knownSize: i.size);
    if (n != null) files.add({'rel': i.rel, 'role': i.role, if (i.rom != null) 'rom': i.rom, 'size': i.size, 'file': n});
  }
  return {...inv.json, 'files': files, 'summary': {...inv.summary, 'bytes': files.fold<int>(0, (a, f) => a + (f['size'] as int))}};
}

// ───────────────────────── encoding ─────────────────────────
/// v2.9: written with the strict zip writer (CRC and sizes in the local headers). Older files still read fine.
Uint8List zipBundle(Bundle b) => zipStrict({'bundle.json': utf8.encode(jsonEncode(b.json)), ...b.media});

/// Import limits. Older one-shot (in-memory) .blackbook files are still refused above [maxLegacyImportBytes].
/// Streamed v2.38 files have no pre-read cap; unpacked contents above [maxUnpackedBytes] are refused (zip bomb).
const maxImportBytes = 16 << 30, maxLegacyImportBytes = 512 << 20, maxUnpackedBytes = 16 << 30, maxCsvBytes = 20 << 20;

/// Throws a readable FormatException if [size] bytes is over the import limit.
void checkImportSize(int size, {int limit = maxImportBytes}) {
  if (size > limit) throw FormatException('File too large to import (${(size / (1 << 20)).toStringAsFixed(0)} MB, limit ${limit >> 20} MB)');
}

Bundle unzipBundle(Uint8List z) {
  final a = ZipDecoder().decodeBytes(z);
  final unpacked = a.files.fold<int>(0, (n, f) => n + f.size);
  if (unpacked > maxUnpackedBytes) throw const FormatException('This file unpacks to more than the import limit');
  Map<String, dynamic>? json;
  final media = <String, Uint8List>{};
  for (final f in a.files) {
    if (!f.isFile) continue;
    if (f.name == 'bundle.json') {
      json = jsonDecode(utf8.decode(f.content)) as Map<String, dynamic>;
    } else {
      media[f.name] = Uint8List.fromList(f.content);
    }
  }
  if (json == null || json['format'] != 'fixit') throw const FormatException('Not a Black Book file');
  return Bundle(json, media);
}

const pinIterations = 60000;
/// v2.10: passphrase-protected files (mode 3) use PBKDF2-HMAC-SHA256 at 600,000 rounds (OWASP 2023 guidance).
const passphraseIterations = 600000;
const minPassphrase = 10;
/// v2.32: new PIN-protected files need 6+ digits (with Argon2id each guess costs ~1 s of a phone's time).
const minPin = 6;

/// File layout: "FIXIT1" | mode (0 = unprotected, 1 = PIN, 2 = session key, 3 = passphrase [v2.10]) | salt(16) | AES-256-GCM(iv ‖ zip ‖ tag).
/// Mode 0 (v2.8, 'Protect with PIN' off): the zip is stored as-is. Vault logins are NEVER written unprotected:
/// they and their media are left out ([withoutVault]).
Uint8List sealBundle(Bundle b, {String? pin, Uint8List? sessionKey, bool strong = false}) {
  if (pin == null && sessionKey == null) return Uint8List.fromList([...ascii.encode(bundleMagic), 0, ...List.filled(16, 0), ...zipBundle(withoutVault(b))]);
  final salt = vc.randomBytes(16);
  final key = pin != null ? vc.pbkdf2(pin, salt, strong ? passphraseIterations : pinIterations) : sessionKey!;
  return Uint8List.fromList([...ascii.encode(bundleMagic), pin == null ? 2 : strong ? 3 : 1, ...salt, ...vc.sealBytes(key, zipBundle(b))]);
}

/// v2.32: new PIN (mode 4) and passphrase (mode 5) files use Argon2id: 64 MiB of memory and 3 passes per guess, so
/// guessing on a graphics card is slow as well (PBKDF2 is cheap to run in parallel). Layout: magic | mode | salt(16) |
/// memory KiB (u32) | passes (u8) | AES-256-GCM(iv ‖ zip ‖ tag). Older files (modes 1 and 3) still open.
const argonMemoryKiB = 65536, argonPasses = 3;
Future<Uint8List> argonKey(String secret, List<int> salt, {int memory = argonMemoryKiB, int passes = argonPasses}) async =>
    Uint8List.fromList(await (await Argon2id(parallelism: 1, memory: memory, iterations: passes, hashLength: 32).deriveKeyFromPassword(password: secret, nonce: salt)).extractBytes());

Future<Uint8List> sealBundleArgon(Bundle b, {String? pin, Uint8List? sessionKey, bool strong = false, int memory = argonMemoryKiB, int passes = argonPasses}) async {
  if (pin == null) return sealBundle(b, sessionKey: sessionKey);
  final salt = vc.randomBytes(16);
  final key = await argonKey(pin, salt, memory: memory, passes: passes);
  final p = Uint8List(5); ByteData.sublistView(p).setUint32(0, memory); p[4] = passes;
  return Uint8List.fromList([...ascii.encode(bundleMagic), strong ? 5 : 4, ...salt, ...p, ...vc.sealBytes(key, zipBundle(b))]);
}

/// Opens every mode (v2.32 Argon2id files included). Throws FormatException on a wrong PIN/key or a damaged file.
Future<Bundle> openBundleAny(Uint8List f, {String? pin, Uint8List? sessionKey}) async {
  if (!isFixit(f) || (f[6] != 4 && f[6] != 5)) return openBundle(f, pin: pin, sessionKey: sessionKey);
  checkImportSize(f.length, limit: maxLegacyImportBytes);
  if (f.length < 28 + 28) throw const FormatException('Damaged file');
  final memory = ByteData.sublistView(f, 23, 27).getUint32(0), passes = f[27];
  if (memory < 8192 || memory > 1 << 20 || passes < 1 || passes > 10) throw const FormatException('Damaged file');
  final key = await argonKey(pin ?? '', f.sublist(7, 23), memory: memory, passes: passes);
  try { return unzipBundle(vc.openBytes(key, f.sublist(28))); } on FormatException { rethrow; } catch (_) { throw FormatException(f[6] == 5 ? 'Wrong passphrase or damaged file' : 'Wrong PIN or damaged file'); }
}

bool isFixit(Uint8List f) => f.length > 23 && ascii.decode(f.sublist(0, 6), allowInvalid: true) == bundleMagic;
/// PIN (mode 1) or passphrase (mode 3) needed to open.
bool needsPin(Uint8List f) => const {1, 3, 4, 5, 6, 7}.contains(f[6]);
bool isPassphrase(Uint8List f) => const {3, 5, 7}.contains(f[6]);
/// v2.8: false for files saved with 'Protect with PIN' off.
bool isProtected(Uint8List f) => f[6] != 0;

/// The same bundle minus vault logins and every media file they reference.
Bundle withoutVault(Bundle b) {
  if (b.vault.isEmpty) return b;
  final refs = <String>{};
  void walk(Object? o) {
    if (o is Map) { for (final e in o.entries) { if (e.key == 'm' && e.value is String) refs.add(e.value as String); walk(e.value); } }
    else if (o is List) { for (final x in o) { walk(x); } }
  }
  walk(b.vault);
  // keep a medium if anything outside the vault still uses it
  final rest = <String>{};
  void walkRest(Object? o) {
    if (o is Map) { for (final e in o.entries) { if (e.key == 'vault') continue; if (e.key == 'm' && e.value is String) rest.add(e.value as String); walkRest(e.value); } }
    else if (o is List) { for (final x in o) { walkRest(x); } }
  }
  walkRest(b.json);
  final json = Map<String, dynamic>.from(b.json)..['vault'] = <dynamic>[]..['vaultOmitted'] = b.vault.length;
  if (json['manifest'] is Map) json['manifest'] = {...json['manifest'] as Map, 'counts': countsOfJson(json)};
  bool keep(String name) => !refs.contains(name) || rest.contains(name);
  return Bundle(json, {for (final e in b.media.entries) if (keep(e.key)) e.key: e.value}, b.stats, b.items, [for (final r in b.refs) if (keep(r.name)) r]);
}

/// Throws FormatException on a wrong PIN/key or a damaged file.
Bundle openBundle(Uint8List f, {String? pin, Uint8List? sessionKey}) {
  if (!isFixit(f)) throw const FormatException('Not a Black Book file');
  if (const {6, 7, 8}.contains(f[6])) throw const FormatException('This backup must be opened from a file');
  checkImportSize(f.length, limit: maxLegacyImportBytes);
  if (f[6] == 0) return unzipBundle(f.sublist(23));
  final salt = f.sublist(7, 23);
  final key = f[6] == 1 || f[6] == 3 ? vc.pbkdf2(pin ?? '', salt, f[6] == 3 ? passphraseIterations : pinIterations) : sessionKey!;
  try {
    return unzipBundle(vc.openBytes(key, f.sublist(23)));
  } on FormatException {
    rethrow;
  } catch (_) {
    throw FormatException(f[6] == 3 ? 'Wrong passphrase or damaged file' : 'Wrong PIN or damaged file');
  }
}

// ───────────────────────── preview ─────────────────────────
class Preview {
  final String kind, title;
  final Map<String, int> counts;
  /// Machines IN the file (one name each, with its cell when known).
  final List<String> machines;
  /// v2.33.2: machines the shared SOPs, parts or jobs mention but that are NOT in the file.
  final List<String> linked;
  Preview(this.kind, this.title, this.counts, this.machines, [this.linked = const []]);
}

Preview previewOf(Bundle b) {
  int steps = 0, photos = 0, videos = 0, voice = 0;
  void countPhotos(List? l) => photos += l?.length ?? 0;
  for (final j in b.jobs) {
    for (final s in j['steps'] as List) {
      steps++;
      countPhotos(s['photos']);
      videos += (s['clips'] as List).length;
      voice += (s['audio'] as List).length;
    }
  }
  for (final p in b.parts) { countPhotos(p['photos']); }
  for (final a in b.assetsJ) { countPhotos(a['hub']?['photos']); if (a['photo'] != null) photos++; }
  for (final e in b.vault) {
    for (final c in e['content'] as List) {
      if (c['k'] == 'photo') photos++;
      if (c['k'] == 'video') videos++;
      if (c['k'] == 'voice') voice++;
    }
  }
  // Newer files carry the packed attachment counts; older ones fall back to counting references.
  final pm = b.manifest['media'] as Map?;
  if (pm != null) {
    int n(String k) => (pm[k] as List?)?.first as int? ?? 0;
    photos = n('Photos'); videos = n('Videos'); voice = n('Voice notes');
  }
  final counts = {
    'machines': b.assetsJ.length, 'groups': b.groups.length, 'jobs': b.jobs.length, 'steps': steps, 'photos': photos, 'videos': videos, 'voice notes': voice,
    'parts': b.parts.length, 'procedures (become jobs)': b.sops.length, 'documents': b.docs.length, 'vault logins': b.vault.length,
  }..removeWhere((_, v) => v == 0);
  // v2.33.2 fix: this list used to add the linked (not included) machines too, so '1 machine' listed many,
  // and same-named machines in different cells looked like repeats. Now: included only, each named with its cell.
  final gname = {for (final g in b.groups) g['id']: g['name']};
  String nm(Map a) { final g = gname[a['group']] ?? (a['group'] == null ? null : TreeStore.i.groups.where((x) => x.id == a['group']).map((x) => x.name).firstOrNull); return g == null ? a['name'] as String : '${a['name']} · $g'; }
  final machines = dedupNames([for (final a in b.assetsJ) nm(a as Map)]);
  final inNames = machines.toSet();
  final linked = dedupNames([for (final v in b.refAssets.values) '$v']).where((x) => !inNames.contains(x)).toList();
  return Preview(b.kind, b.title, counts, machines, linked);
}

/// Same name more than once → one entry with '×n'.
List<String> dedupNames(List<String> l) {
  final n = <String, int>{};
  for (final x in l) { n[x] = (n[x] ?? 0) + 1; }
  return [for (final e in n.entries) e.value == 1 ? e.key : '${e.key} ×${e.value}'];
}

// ───────────────────────── import ─────────────────────────
enum Dup { keepBoth, replace, merge }

class Conflict {
  final String type, key, label;
  Conflict(this.type, this.key, this.label);
  String get id => '$type:$key';
}

/// Existing items the bundle would collide with.
List<Conflict> conflictsOf(Bundle b) {
  final out = <Conflict>[];
  for (final a in b.assetsJ) {
    if (assets.any((x) => x.id == a['id'])) out.add(Conflict('machine', a['id'], a['name']));
  }
  for (final j in b.jobs) {
    if (jobs.any((x) => x.id == j['id'])) out.add(Conflict('job', j['id'], '${j['id']} ${j['title']}'));
  }
  for (final p in b.parts) {
    if (_findPart(p) != null) out.add(Conflict('part', p['id'], '${p['partNo']} · ${p['desc']}'));
  }
  for (final d in b.docs) {
    if (DocStore.i.docs.any((x) => x.title == d['title'])) out.add(Conflict('document', d['title'], d['title']));
  }
  for (final e in b.vault) {
    if (_findVault(e) != null) out.add(Conflict('login', e['id'], e['title']));
  }
  return out;
}

PartRec? _findPart(Map p) => PartsStore.i.parts.where((x) => x.id == p['id'] || (x.partNo.toLowerCase() == (p['partNo'] ?? '').toString().toLowerCase() && x.partNo.isNotEmpty)).firstOrNull;
VaultEntry? _findVault(Map e) => VaultStore.i.entries.where((x) => x.id == e['id'] || (x.title == e['title'] && x.host == e['host'])).firstOrNull;

/// Referenced machines that aren't in the bundle: matched by id, then by name; null = needs the user.
Map<String, String?> matchMachines(Bundle b) => {
      for (final e in b.refAssets.entries)
        e.key as String: assets.any((a) => a.id == e.key) ? e.key as String : assets.where((a) => a.name.toLowerCase() == (e.value as String).toLowerCase()).map((a) => a.id).firstOrNull,
    };

class ImportResult {
  final counts = <String, int>{};
  void add(String k) => counts[k] = (counts[k] ?? 0) + 1;
  @override
  String toString() => counts.entries.map((e) => '${e.value} ${e.key}').join(', ');
}

dynamic _copyJson(dynamic value) => jsonDecode(jsonEncode(value));


Future<String?> _stageMedia(Bundle b, String ref, String ext, {bool vault = false, bool document = false}) async {
  if (b.stageMediaFn != null) return b.stageMediaFn!(ref, ext, vault: vault, document: document);
  final bytes = await b.readMedia(ref);
  if (bytes == null) return null;
  if (document) return DocStore.i.stageBytes(ext, bytes);
  return ShareIO.write(vault ? await ShareIO.sealVault(bytes) : bytes, vault ? 'enc' : ext);
}

class _ImportStage {
  final paths = <String, String?>{};
  final documents = <String, String>{};
  final _mediaPaths = <String>[];
  EmuRestoreStage? arcade;
  /// v2.39: where each sealed vault attachment from a Full transfer was written (original path on the sending phone → here).
  final vaultFiles = <String, String>{};
  /// Attachments the file points to but doesn't contain (skipped, shown in the restore summary).
  int missing = 0;

  static Future<_ImportStage> prepare(Bundle b) async {
    final out = _ImportStage();
    final references = <String, bool>{};
    final bundledAssets = <String, String>{};
    final docRefs = {for (final d in b.docs) if (d['m'] is String) d['m'] as String: d['type'] ?? 'pdf'};
    void medium(dynamic value, {bool vault = false, bool photo = false}) {
      if (value is Map && value.containsKey('m')) {
        final ref = value['m'];
        // v2.36.3: a missing attachment is skipped (and counted) instead of failing the whole restore.
        if (ref is! String || !b.hasMedia(ref)) { out.missing++; return; }
        if (!(vault && photo)) {
          final key = '$vault:$ref';
          references[key] = vault;
          if (value['a'] is String) bundledAssets[key] = value['a'];
          if (value['path'] is String && (value['path'] as String).startsWith('asset:')) bundledAssets[key] = (value['path'] as String).substring(6);
        }
      }
    }
    void photos(dynamic values, {bool vault = false}) {
      for (final value in values as List? ?? []) { medium(value, vault: vault, photo: true); }
    }
    void content(dynamic values, {bool vault = false}) {
      for (final c in values as List? ?? []) {
        switch (c['k']) {
          case 'photo': medium(c['ph'], vault: vault, photo: true);
          case 'group': photos(c['ps'], vault: vault);
          case 'video': medium(c['v'], vault: vault);
          case 'voice': medium(c['au'], vault: vault);
        }
      }
    }
    // Validation precedes all writes, including arcade save validation below.
    // Only attachment schemas use `m` as a media reference. Team scores and
    // gamer profiles also use that key for members/main characters.
    for (final j in b.jobs) {
      content(j['info']);
      for (final s in j['steps'] as List) {
        photos(s['photos']); content(s['info']);
        for (final clip in s['clips'] as List? ?? []) { medium(clip); }
        for (final voice in s['audio'] as List? ?? []) { medium(voice); }
      }
    }
    for (final p in b.parts) { photos(p['photos']); content(p['info']); }
    for (final a in b.assetsJ) { medium(a['photo'], photo: true); photos(a['hub']?['photos']); content(a['hub']?['info']); }
    for (final d in b.docs) { medium(d); }
    for (final values in (b.json['sopInfo'] as Map? ?? {}).values) { content(values); }
    for (final e in b.vault) { content(e['content'], vault: true); }
    photos(b.json['inbox']); content(b.json['inboxGroups']);
    if (b.vault.isNotEmpty && !VaultStore.i.unlocked) throw StateError('Unlock the vault before importing logins');
    try {
      var done = 0;
      _phase('Copying attachments', 0);
      for (final e in references.entries) {
        done++;
        if (done % 5 == 0 || done == references.length) _phase('Copying attachments ($done of ${references.length})', done / references.length);
        final asset = bundledAssets[e.key];
        if (asset != null && await ShareIO.readAsset(asset) != null) continue;
        final ref = e.key.substring(e.key.indexOf(':') + 1);
        final rawExt = ref.split('.').last;
        final ext = RegExp(r'^[a-zA-Z0-9]+$').hasMatch(rawExt) ? rawExt : 'bin';
        try {
          if (!e.value && docRefs.containsKey(ref)) {
            final path = await _stageMedia(b, ref, '${docRefs[ref]}', document: true);
            if (path != null) out.documents[ref] = path;
            out.paths[e.key] = path;
          } else {
            final path = await _stageMedia(b, ref, e.value ? 'enc' : ext, vault: e.value);
            out.paths[e.key] = path;
            if (path != null) out._mediaPaths.add(path);
          }
        } catch (err, st) {
          // v2.38.6: one damaged attachment is skipped and counted (and logged).
          // only a damaged or missing entry inside the file (FormatException) is skipped; a write failure, a full disk or a locked vault still stops the import
          if (err is! FormatException) rethrow;
          out.missing++;
          out.paths[e.key] = null;
          _ilog('import: skipped attachment $ref (${err.runtimeType}: ${'$err'.replaceAll('\n', ' ')}) | ${st.toString().split('\n').take(3).join(' / ')}');
        }
      }
      if (b.full && b.vaultKey != null && b.json['vaultSealed'] is Map) {
        _phase('Vault attachments');
        // still sealed with the vault key: written as they are, never as plain files
        for (final e in Map<String, dynamic>.from((b.json['vaultSealed'] as Map)['files'] as Map? ?? const {}).entries) {
          final bytes = await b.readMedia('${e.value}');
          if (bytes == null) { out.missing++; continue; }
          final path = await ShareIO.write(bytes, 'enc');
          if (path != null) { out.vaultFiles[e.key] = path; out._mediaPaths.add(path); }
        }
      }
      if (b.full && b.json['arcade'] is Map) {
        _phase('Game files and saves');
        // v2.38.6: save states go from the file straight to disk (a gamer's saves can be hundreds of MB; they were all read into memory).
        out.arcade = await EmuRestoreStage.prepare(b.json['arcade'], (name) => b.media[name],
            has: b.hasMedia, extract: b.extractMediaFn);
        out.missing += out.arcade!.skipped;
      }
      return out;
    } catch (_) { await out.discard(); rethrow; }
  }

  Future<void> discard() async {
    await arcade?.rollback();
    for (final path in _mediaPaths) { await ShareIO.remove(path); }
    for (final path in documents.values) { await DocStore.i.discardStaged(path); }
  }
}

/// In-process rollback across the independent stores. This is deliberately not
/// a crash journal: records are staged before mutation, and caught failures put
/// back both memory and preferences while the main autosave is suspended.
class _ImportScope {
  final Set<String> stores = {}, dbFields = {};
  _ImportScope(Bundle b, bool replace) {
    bool section(String name) => replace && b.scope == 'section' && b.section == name;
    final machines = (b.full && b.inc('machines')) || b.assetsJ.isNotEmpty || section('assets');
    if (machines || b.groups.isNotEmpty) stores.add('tree');
    if (machines) { stores.add('assets'); dbFields.addAll(['hubs', 'assetPhotos']); }
    if ((b.full && b.inc('docs')) || b.docs.isNotEmpty || section('docs')) stores.add('docs');
    if ((b.full && b.inc('projects')) || b.projectsJ.isNotEmpty || section('projects')) stores.add('projects');
    if (b.json['shift'] is Map) stores.add('shift');
    if (b.full && b.json['safetyLib'] is Map) stores.add('safety');
    if (b.full && b.json['crew'] is Map) stores.add('crew');
    if (b.full && b.json['team'] is Map) stores.add('team');
    if (b.full && b.json['arcade'] is Map) stores.add('arcade');
    if (b.vault.isNotEmpty || section('vault') || (b.full && b.vaultKey != null && b.json['vaultSealed'] is Map)) stores.add('vault');
    if (b.full && b.json['profile'] is Map) stores.add('profile');
    if ((b.full && b.inc('jobs')) || b.jobs.isNotEmpty || b.sops.isNotEmpty || section('jobs')) dbFields.add('jobs');
    if (b.sops.isNotEmpty) dbFields.add('hubs'); // Legacy conversion materialises linked hubs.
    if ((b.full && b.inc('parts')) || b.parts.isNotEmpty || section('parts')) dbFields.add('parts');
    if ((b.full && b.inc('sops')) || section('sops')) dbFields.addAll(['sops', 'sopLinks', 'sopInfo']);
    if (b.full && b.inc('inbox')) dbFields.addAll(['inbox', 'inboxGroups']);
    if (b.full && b.json['settings'] is Map) dbFields.add('settings');
  }
  bool has(String store) => stores.contains(store);
  // Each independent store owns one preference document; vault owns two.
  Set<String> get preferenceKeys => {
    if (has('tree')) 'fixit_tree_v2', if (has('docs')) 'fixit_docs_v1',
    if (has('projects')) 'fixit_projects_v1', if (has('shift')) 'fixit_shift_v1',
    if (has('safety')) 'bb_safety_v234', if (has('crew')) 'fixit_crew_v1',
    if (has('team')) 'bb_team_v220', if (has('arcade')) 'bb_emu_v219',
    if (has('vault')) ...['fixit_vault_data', 'fixit_vault_links'],
    if (has('profile')) 'fixit_me_name',
  };
}

class _ImportSnapshot {
  final _ImportScope scope;
  final Map<String, dynamic> state;
  final Map<String, Object> preferences;
  _ImportSnapshot(this.scope, this.state, this.preferences);

  static Future<_ImportSnapshot> capture(_ImportScope scope) async {
    final tree = TreeStore.i, vault = VaultStore.i;
    final p = await SharedPreferences.getInstance();
    return _ImportSnapshot(scope, Map<String, dynamic>.from(_copyJson({
      if (scope.dbFields.isNotEmpty) 'db': {for (final e in (await AppDb.i.snapshot()).entries) if (scope.dbFields.contains(e.key)) e.key: e.value},
      if (scope.has('assets')) ...{
        'assets': [for (final a in assets) a.toJson()], 'users': [for (final a in tree.userAssets) a.id],
        'assetGroup': tree.assetGroup, 'edits': tree.edits, 'deleted': tree.deleted.toList(),
      },
      if (scope.has('tree')) 'groups': [for (final g in tree.groups) g.toJson()],
      if (scope.has('docs')) 'docs': [for (final d in DocStore.i.docs) d.toJson()],
      if (scope.has('projects')) 'projects': [for (final x in ProjectStore.i.projects) x.toJson()],
      if (scope.has('shift')) 'shift': ShiftStore.i.toJson(), if (scope.has('safety')) 'safety': SafetyStore.i.toJson(),
      if (scope.has('crew')) 'crew': CrewStore.i.toJson(), if (scope.has('team')) 'team': TeamStore.i.toJson(),
      if (scope.has('arcade')) 'arcade': EmuStore.i.toJson(), if (scope.has('profile')) 'profile': profileRef(),
      if (scope.has('vault')) ...{
        'vault': [for (final e in vault.entries) e.toJson()],
        'vaultLinks': {for (final e in vault.links.entries) e.key: e.value.toList()},
      },
    })), {for (final key in scope.preferenceKeys) if (p.containsKey(key)) key: p.get(key) is List<String> ? List<String>.from(p.getStringList(key)!) : p.get(key)!});
  }

  Future<void> restore() async {
    final s = state, tree = TreeStore.i, vault = VaultStore.i;
    if (scope.has('assets')) {
      assets..clear()..addAll([for (final a in s['assets']) Asset(a['id'], a['name'], a['make'], a['control'], a['area'], a['rs'])..apply(a)]);
      tree.userAssets..clear()..addAll(assets.where((a) => (s['users'] as List).contains(a.id)));
      tree.assetGroup..clear()..addAll(Map<String, String>.from(s['assetGroup']));
      tree.edits..clear()..addAll(Map<String, Map>.from(s['edits']));
      tree.deleted..clear()..addAll(List<String>.from(s['deleted']));
    }
    if (scope.has('tree')) tree.groups..clear()..addAll([for (final g in s['groups']) Group.fromJson(g)]);
    if (scope.dbFields.isNotEmpty) {
      final current = await AppDb.i.snapshot();
      current.addAll(Map<String, dynamic>.from(s['db']));
      AppDb.i.restore(current, migrateLegacy: false);
    }
    if (scope.has('docs')) DocStore.i.docs..clear()..addAll([for (final d in s['docs']) DocRec.fromJson(d)]);
    if (scope.has('projects')) ProjectStore.i.projects..clear()..addAll([for (final p in s['projects']) Project.fromJson(p)]);
    if (scope.has('shift')) ShiftStore.i.fromJson(s['shift']);
    if (scope.has('safety')) SafetyStore.i.fromJson(s['safety']);
    if (scope.has('crew')) CrewStore.i.fromJson(s['crew']);
    if (scope.has('team')) TeamStore.i.fromJson(s['team'], restore: true);
    if (scope.has('arcade')) EmuStore.i.fromJson(s['arcade']);
    if (scope.has('vault')) {
      vault.entries..clear()..addAll(vault.unlocked ? [for (final e in s['vault']) VaultEntry.fromJson(e)] : <VaultEntry>[]);
      vault.links..clear()..addAll({for (final e in (s['vaultLinks'] as Map).entries) e.key as String: Set<String>.from(e.value)});
    }
    if (scope.has('profile')) await restoreProfile(s['profile']);
    final p = await SharedPreferences.getInstance();
    for (final key in scope.preferenceKeys.difference(preferences.keys.toSet())) { if (p.containsKey(key) && !await p.remove(key)) throw StateError('Could not roll back preferences'); }
    for (final e in preferences.entries) {
      final v = e.value;
      final ok = switch (v) {
        String() => await p.setString(e.key, v), bool() => await p.setBool(e.key, v),
        int() => await p.setInt(e.key, v), double() => await p.setDouble(e.key, v),
        List<String>() => await p.setStringList(e.key, v), _ => false,
      };
      if (!ok) throw StateError('Could not roll back preferences');
    }
  }
}

bool _importing = false;

/// v2.38.6: where an import is up to (shown on the Import screen, and written to the debug log if it fails).
String importPhase = '';
void Function(String phase, double? fraction)? importProgress;
void _phase(String p, [double? f]) { importPhase = p; importProgress?.call(p, f); }

/// v2.38.6: the debug-log writer (set in main; the failure text and skipped attachments go here).
void Function(String line)? importLog;
void _ilog(String m) { try { importLog?.call(m); } catch (_) {} }

class ImportRecoveryError implements Exception {
  final Object cause;
  ImportRecoveryError(this.cause);
  @override
  String toString() => 'Import failed and recovery could not finish: $cause';
}

Future<ImportResult> applyBundle(Bundle b, {Map<String, Dup> decisions = const {}, Map<String, String> machineMap = const {}, String? groupParent, String? assetGroup, bool replace = false}) async {
  if (_importing) throw StateError('Another import is already running');
  _importing = true;
  importPhase = 'start';
  try {
    return await AppDb.i.withSavesPaused(() async {
      final scope = _ImportScope(b, replace);
      final stage = await _ImportStage.prepare(b);
      _phase('Saving your records');
      late final _ImportSnapshot before;
      try { before = await _ImportSnapshot.capture(scope); } catch (_) { await stage.discard(); rethrow; }
      var dbCommitStarted = false;
      Future<void> Function()? vaultUndo;
      try {
        final result = await _applyBundle(b, decisions: decisions, machineMap: machineMap, groupParent: groupParent, assetGroup: assetGroup, replace: replace, stage: stage);
        await stage.arcade?.commit();
        if (stage.arcade != null) { await EmuStore.i.refreshPresent(cues: (b.json['arcade'] as Map)['cues'] as Map?); }
        if (scope.has('vault') && b.vaultKey != null && b.json['vaultSealed'] is Map) {
          _phase('Vault');
          vaultUndo = await VaultStore.i.installSealed(b.json['vaultSealed'] as Map, b.vaultKey!, stage.vaultFiles);
          result.add('vault restored');
        } else if (b.full && b.json['vaultSealed'] is Map) {
          result.add('vault skipped (still locked, not restored)');
        }
        if (scope.has('tree')) await TreeStore.i.save(strict: true);
        if (scope.has('docs')) await DocStore.i.save(strict: true);
        if (scope.has('projects')) await ProjectStore.i.save(strict: true);
        if (scope.has('shift')) await ShiftStore.i.save(strict: true);
        if (scope.has('safety')) await SafetyStore.i.save(strict: true);
        if (scope.has('crew')) await CrewStore.i.save(strict: true);
        if (scope.has('team')) await TeamStore.i.save(strict: true);
        if (scope.has('arcade')) await EmuStore.i.save(strict: true);
        if (scope.has('vault')) await VaultStore.i.persistImported();
        if (scope.has('profile')) await restoreProfile(b.json['profile']);
        if (scope.dbFields.isNotEmpty) {
          dbCommitStarted = true;
          await AppDb.i.save(strict: true, allowWhilePaused: true);
        }
        await stage.arcade?.finish();
        if (stage.missing > 0) result.counts['missing attachments skipped'] = stage.missing;
        if (vaultUndo != null) result.counts['vault logins (locked again when the app closes)'] = VaultStore.i.entries.length;
        if (stage.arcade != null && stage.arcade!.files > 0) result.counts['arcade files'] = stage.arcade!.files;
        return result;
      } catch (_) {
        Object? recoveryError;
        // Reclaim staged files before rewriting the old state (e.g. disk full),
        // but still restore records if removing an orphan attachment fails.
        try { await stage.discard(); } catch (e) { recoveryError = e; }
        try {
          await vaultUndo?.call();
          await before.restore();
          if (dbCommitStarted) await AppDb.i.save(strict: true, allowWhilePaused: true);
        } catch (e) { recoveryError ??= e; }
        if (recoveryError != null) throw ImportRecoveryError(recoveryError);
        rethrow;
      }
    });
  } finally { _importing = false; }
}

/// Applies a bundle. [machineMap] maps bundle machine ids to local ids ('' = none).
/// [decisions] per Conflict.id (default Keep both). [groupParent] = where new groups go (null = top level).
Future<ImportResult> _applyBundle(Bundle b, {Map<String, Dup> decisions = const {}, Map<String, String> machineMap = const {}, String? groupParent, String? assetGroup, bool replace = false, required _ImportStage stage}) async {
  final r = ImportResult();
  if (b.full) clearForFull(b);
  if (replace && !b.full) { clearForReplace(b); decisions = {for (final c in conflictsOf(b)) c.id: Dup.replace}; }
  final m = <String, String>{...machineMap};
  Dup dec(String type, String key) => decisions['$type:$key'] ?? Dup.keepBoth;
  String uniq(String base, bool Function(String) taken) { var t = base; for (var n = 2; taken(t); n++) { t = '$base ($n)'; } return t; }
  String mapA(String id) => m[id] ?? id;

  Future<Photo?> photo(Map? j, {bool vault = false}) async {
    if (j == null) return null;
    if (j['a'] != null && (j['m'] == null || await ShareIO.readAsset(j['a']) != null)) return Photo(asset: j['a'], label: j['l'] ?? '');
    // Vault photos are embedded in the encrypted entry. Never create a plain
    // media file as a side effect of importing them.
    if (vault) {
      final bytes = await b.readMedia(j['m']);
      return bytes == null ? null : Photo(bytes: bytes, label: j['l'] ?? '');
    }
    final p = stage.paths['false:${j['m']}'];
    if (p != null) return Photo(path: p, label: j['l'] ?? '');
    final bytes = await b.readMedia(j['m']);
    return bytes == null ? null : Photo(bytes: bytes, label: j['l'] ?? '');
  }
  Future<List<Photo>> photos(List? l) async => [for (final j in l ?? const []) await photo(j)].whereType<Photo>().toList();
  Future<String?> file(Map j, String ext, bool vault) async {
    return stage.paths['$vault:${j['m']}'];
  }
  Future<VideoClip?> clip(Map j, {bool vault = false}) async {
    if (j['a'] != null && (j['m'] == null || await ShareIO.readAsset(j['a']) != null)) return VideoClip.fromJson(j);
    final p = await file(j, 'mp4', vault);
    return p == null ? null : VideoClip.fromJson({...j, 'p': p, 'a': null, 'e': vault});
  }
  Future<VoiceNote> voice(Map j, {bool vault = false}) async {
    if (j['m'] == null || (j['a'] != null && await ShareIO.readAsset(j['a']) != null)) return VoiceNote.fromJson(j);
    final p = await file(j, 'm4a', vault);
    return VoiceNote.fromJson({...j, 'p': p, if (p != null) 'a': null, 'e': vault && p != null});
  }

  Future<List<ContentItem>> contentOf(List? l, {bool vault = false}) async {
    final content = <ContentItem>[];
    for (final c in l ?? const []) {
      switch (c['k']) {
        case 'photo':
          final ph = await photo(c['ph'], vault: vault);
          if (ph != null) content.add(ContentItem(ContentKind.photo, photo: ph));
        case 'video':
          final k = await clip(c['v'], vault: vault);
          if (k != null) content.add(ContentItem(ContentKind.video, clip: k, text: c['t'] ?? ''));
        case 'voice':
          content.add(ContentItem(ContentKind.voice, audio: await voice(c['au'], vault: vault), text: c['t'] ?? ''));
        case 'group':
          final ps = <Photo>[];
          for (final pj in (c['ps'] ?? const []) as List) {
            final ph = await photo(pj, vault: vault);
            if (ph != null) ps.add(ph);
          }
          content.add(ContentItem(ContentKind.group, photos: ps, notes: [for (final n in (c['pn'] ?? const []) as List) '$n'], text: c['t'] ?? '', at: DateTime.tryParse(c['at'] ?? '')));
        default:
          content.add(ContentItem.fromJson(c));
      }
    }
    return content;
  }

  // Groups (cell / area share): recreate the sub-tree under [groupParent].
  final gmap = <String, String>{};
  Group addGroup(String name, String? parent) {
    final g = Group('g${DateTime.now().microsecondsSinceEpoch}-${TreeStore.i.groups.length}', name, parent);
    TreeStore.i.groups.add(g);
    return g;
  }
  if (b.groups.isNotEmpty && !b.full) {
    final ids = {for (final g in b.groups) g['id']};
    for (final g in b.groups) {
      final parent = ids.contains(g['parent']) ? null : groupParent;
      if (!ids.contains(g['parent'])) gmap[g['id']] = addGroup(g['name'], parent).id;
    }
    var progress = true;
    while (progress) {
      progress = false;
      for (final g in b.groups) {
        if (gmap.containsKey(g['id']) || !gmap.containsKey(g['parent'])) continue;
        gmap[g['id']] = addGroup(g['name'], gmap[g['parent']]).id;
        progress = true;
      }
    }
    r.counts['groups'] = gmap.length;
  }
  if (b.full && b.inc('groups')) {
    TreeStore.i.groups..clear()..addAll([for (final g in b.groups) Group.fromJson(g)]);
    TreeStore.i.assetGroup..clear()..addAll(Map<String, String>.from(b.json['assetGroup'] ?? {}));
  }

  // Machines
  for (final a in b.assetsJ) {
    final id = a['id'] as String;
    final local = assets.where((x) => x.id == id).firstOrNull;
    Asset target;
    if (local != null && !b.full && dec('machine', id) == Dup.keepBoth) {
      target = Asset('USR-${DateTime.now().microsecondsSinceEpoch % 100000000}', a['name'], a['make'] ?? '—', a['control'] ?? '—', a['area'] ?? '', a['rs'] ?? '')..apply(a);
      assets.add(target);
      TreeStore.i.userAssets.add(target);
      m[id] = target.id;
    } else if (local != null) {
      target = local;
      if (b.full || dec('machine', id) == Dup.replace) {
        target.apply(a);
        hubs.remove(id);
      } else {
        for (final k in ['make', 'model', 'serial', 'control', 'area', 'rs']) {
          if (((target.toJson()[k] ?? '') as String).isEmpty || target.toJson()[k] == '—') target.apply({k: a[k]});
        }
      }
    } else {
      target = Asset(id, a['name'], a['make'] ?? '—', a['control'] ?? '—', a['area'] ?? '', a['rs'] ?? '')..apply(a);
      assets.add(target);
      TreeStore.i.userAssets.add(target);
    }
    if (a['photo'] != null && target.photo == null) target.photo = await photo(a['photo']);
    final h = a['hub'] as Map? ?? {};
    if (b.full) {
      // Exact copy: no merging into auto-created hubs, and no empty hubs.
      final has = ['sops', 'manuals', 'notes', 'links', 'parts', 'photos', 'info'].any((k) => (h[k] as List?)?.isNotEmpty == true);
      hubs.remove(target.id);
      if (has) hubs[target.id] = Hub();
    }
    if (b.full && !hubs.containsKey(target.id)) { r.add('machines'); continue; }
    final hub = hubFor(target.id);
    void union(List<String> to, List? from) { for (final x in from ?? const []) { if (!to.contains(x)) to.add(x); } }
    union(hub.manuals, h['manuals']); union(hub.notes, h['notes']);
    for (final l in (h['links'] ?? const []) as List) { if (!hub.links.any((x) => x[0] == l[0] && x[1] == l[1])) hub.links.add(List<String>.from(l)); }
    for (final p in (h['parts'] ?? const []) as List) { if (!hub.parts.any((x) => x.name == p['name'])) hub.parts.add(Part(p['name'], p['source'] ?? '', p['qty'] ?? 1)); }
    hub.photos.addAll(await photos(h['photos']));
    hub.info.addAll(await contentOf(h['info'] as List?));
    if (!b.full) {
      final g = gmap[a['group']] ?? assetGroup;
      if (g != null) TreeStore.i.assetGroup[target.id] = g;
    }
    r.add('machines');
  }

  // Parts
  final pmap = <String, String>{};
  for (final p in b.parts) {
    final local = _findPart(p);
    final mapped = {for (final x in (p['assets'] ?? const []) as List) mapA(x)}..remove('');
    final ph = await photos(p['photos']);
    final pinfo = await contentOf(p['info'] as List?);
    final d = local == null ? Dup.keepBoth : (b.full ? Dup.replace : dec('part', p['id']));
    if (local != null && d != Dup.keepBoth) {
      if (d == Dup.replace) {
        final i = PartsStore.i.parts.indexOf(local);
        PartsStore.i.parts[i] = PartRec(local.id, p['partNo'] ?? '', p['desc'] ?? '', p['maker'] ?? '', p['rs'] ?? '', p['location'] ?? '', p['category'] ?? local.category, source: p['source'] ?? 'Shared', assets: mapped, notes: List<String>.from(p['notes'] ?? []), photos: ph, info: pinfo, stock: p['stock'] ?? local.stock, minStock: p['min'] ?? local.minStock);
      } else {
        local.info.addAll(pinfo);
        local.assetIds.addAll(mapped);
        for (final n in (p['notes'] ?? const []) as List) { if (!local.notes.contains(n)) local.notes.add(n); }
        local.photos.addAll(ph);
      }
      pmap[p['id']] = local.id;
    } else {
      final id = local == null && !PartsStore.i.parts.any((x) => x.id == p['id']) ? p['id'] as String : 'P${DateTime.now().microsecondsSinceEpoch % 100000000}';
      final rec = PartRec(id, p['partNo'] ?? '', p['desc'] ?? '', p['maker'] ?? '', p['rs'] ?? '', p['location'] ?? '', p['category'] ?? 'Consumables', source: p['source'] ?? 'Shared', assets: mapped, notes: List<String>.from(p['notes'] ?? []), photos: ph, info: pinfo, stock: p['stock'], minStock: p['min']);
      b.full ? PartsStore.i.parts.add(rec) : PartsStore.i.parts.insert(0, rec);
      pmap[p['id']] = id;
    }
    r.add('parts');
  }
  PartsStore.i.changed();

  // Jobs
  Future<JobStep> step(Map s) async => JobStep(s['text'] ?? '',
      voice: List<String>.from(s['voice'] ?? []), docs: List<String>.from(s['docs'] ?? []),
      parts: {for (final e in Map<String, dynamic>.from(s['parts'] ?? {}).entries) pmap[e.key] ?? e.key: e.value as int},
      photos: await photos(s['photos']),
      clips: [for (final k in (s['clips'] ?? const []) as List) await clip(k)].whereType<VideoClip>().toList(),
      audio: [for (final v in (s['audio'] ?? const []) as List) await voice(v)], info: await contentOf(s['info'] as List?), safety: StepSafety.fromJson(s['safety'] as Map?), done: s['done'] == true);
  for (final j in b.jobs) {
    final steps = [for (final s in j['steps'] as List) await step(s)];
    final jinfo = await contentOf(j['info'] as List?);
    final local = jobs.where((x) => x.id == j['id']).firstOrNull;
    final d = local == null ? Dup.keepBoth : (b.full ? Dup.replace : dec('job', j['id']));
    final assetId = mapA(j['assetId'] ?? '');
    final machines = j['assetIds'] is List ? [for (final m in j['assetIds'] as List) mapA('$m')] : null;
    if (local != null && d == Dup.merge) {
      for (final s in steps) {
        final same = local.steps.where((x) => x.text == s.text).firstOrNull;
        if (same == null) {
          local.steps.add(s);
        } else {
          same.photos.addAll(s.photos); same.clips.addAll(s.clips); same.audio.addAll(s.audio);
          for (final v in s.voice) { if (!same.voice.contains(v)) same.voice.add(v); }
          for (final x in s.docs) { if (!same.docs.contains(x)) same.docs.add(x); }
          s.parts.forEach((k, v) => same.parts.putIfAbsent(k, () => v));
        }
      }
      if (local.notes.isEmpty) local.notes = j['notes'] ?? '';
      for (final m in machines ?? [assetId]) { if (m.isNotEmpty && !local.on(m)) local.machines.add(m); }
      local.info.addAll(jinfo);
    } else {
      final id = local == null ? j['id'] as String : (d == Dup.replace ? local.id : uniq('${j['id']}-S', (t) => jobs.any((x) => x.id == t)));
      final job = Job(id, assetId, j['title'] ?? '', j['alarm'] ?? '—', j['date'] ?? '', steps, notes: j['notes'] ?? '', projectId: b.full ? j['projectId'] : null, info: jinfo, status: j['status'] ?? 'done', doneAt: DateTime.tryParse(j['doneAt'] ?? ''), machines: machines)
        ..fromSop = j['fromSop'] as String?
        ..fromSopFingerprint = j['fromSopFingerprint'] as String?;
      if (local != null && d == Dup.replace) { jobs[jobs.indexOf(local)] = job; } else if (b.full) { jobs.add(job); } else { jobs.insert(0, job); }
    }
    r.add('jobs');
  }

  // v2.36: SOPs in older files arrive as regular jobs ("Not started"), with their steps, safety, media, parts and machines
  for (final e in b.sops.entries) {
    final t = e.key as String;
    final incoming = Sop.fromJson(e.value);
    final sourceInfo = (b.json['sopInfo'] as Map?)?[t] as List? ?? const [];
    final links = {for (final id in (b.json['sopLinks']?[t] ?? const []) as List) mapA(id)}..remove('');
    final fingerprint = sopFingerprint(incoming, machines: links, sourceInfo: sourceInfo, media: b.media);
    if (jobs.any((x) => x.fromSopFingerprint == fingerprint)) continue;
    incoming.info.addAll(await contentOf(sourceInfo));
    jobs.insert(0, sopToJob(incoming, machines: links, fingerprint: fingerprint)..machines.removeWhere((m) => !links.contains(m)));
    r.add('Jobs');
  }

  // Documents
  for (final d in b.docs) {
    final title = d['title'] as String;
    final local = DocStore.i.docs.where((x) => x.title == title).firstOrNull;
    final dd = local == null ? Dup.keepBoth : (b.full ? Dup.replace : dec('document', title));
    final links = {for (final id in (d['assets'] ?? const []) as List) mapA(id)}..remove('');
    if (local != null && (dd == Dup.merge || (d['demo'] == true && local.demo))) {
      local.assets.addAll(links);
    } else if ((d['path'] ?? '').toString().startsWith('asset:') && await ShareIO.readAsset((d['path'] as String).substring(6)) != null) {
      // Built-in demo document: this phone has it, keep the reference.
      if (local != null && dd != Dup.keepBoth) { local.assets.addAll(links); } else if (local == null) { DocStore.i.docs.add(DocRec.fromJson({...d, 'assets': links.toList()})); }
    } else if (d['m'] == null && local != null) {
      local.assets.addAll(links);
    } else if (d['m'] != null && !b.hasMedia(d['m']) && stage.documents[d['m']] == null) {
      // v2.36.3: the file is missing from the backup; skip this document (counted in the summary)
      continue;
    } else {
      if (local != null && dd == Dup.replace) DocStore.i.docs.remove(local);
      if (d['m'] != null) {
        final staged = stage.documents[d['m']];
        final bytes = staged != null ? Uint8List(0) : (await b.readMedia(d['m']) ?? Uint8List(0));
        final rec = await DocStore.i.addBytes(local != null && dd == Dup.keepBoth ? '$title (shared)' : title, d['type'] ?? 'pdf', bytes, tags: List<String>.from(d['tags'] ?? []), stagedPath: staged, persist: false);
        rec.assets.addAll(links);
      } else {
        DocStore.i.docs.add(DocRec.fromJson({...d, 'assets': links.toList()}));
      }
    }
    r.add('documents');
  }

  // Vault (arrives encrypted: entries go through VaultStore.save, media files are re-sealed)
  for (final e in b.vault) {
    final local = _findVault(e);
    final d = local == null ? Dup.keepBoth : (b.full ? Dup.replace : dec('login', e['id']));
    final content = await contentOf(e['content'] as List?, vault: true);
    final links = {for (final id in (e['assets'] ?? const []) as List) mapA(id)}..remove('');
    if (local != null && d == Dup.merge) {
      local.assets.addAll(links);
      local.content.addAll(content);
      for (final f in (e['fields'] ?? const []) as List) { if (!local.fields.any((x) => x[0] == f[0])) local.fields.add(List<String>.from(f)); }
      await VaultStore.i.save(local, persist: false);
    } else {
      final id = local == null ? e['id'] as String : (d == Dup.replace ? local.id : 'V${DateTime.now().microsecondsSinceEpoch}');
      if (local != null && d == Dup.replace) VaultStore.i.entries.remove(local);
      await VaultStore.i.save(VaultEntry(id: id, title: local != null && d == Dup.keepBoth ? '${e['title']} (shared)' : e['title'], user: e['user'] ?? '', pass: e['pass'] ?? '', host: e['host'] ?? '', assets: links, fields: [for (final f in (e['fields'] ?? const []) as List) List<String>.from(f)], content: content), persist: false);
    }
    r.add('vault logins');
  }

  if (!b.full) {
    for (final p in b.projectsJ) {
      final x = Project.fromJson(p);
      final i = ProjectStore.i.projects.indexWhere((q) => q.id == x.id);
      if (i >= 0 && dec('project', x.id) == Dup.replace) { ProjectStore.i.projects[i] = x; }
      else if (i >= 0) { ProjectStore.i.projects.add(Project.fromJson({...p, 'id': 'PR${DateTime.now().microsecondsSinceEpoch}', 'name': uniq(x.name, (t) => ProjectStore.i.projects.any((q) => q.name == t))})); }
      else { ProjectStore.i.projects.add(x); }
      r.add('projects');
    }
    if (b.json['shift'] is Map) {
      ShiftStore.i.fromJson(b.json['shift']);
      r.counts['shift pattern'] = ShiftStore.i.pattern == null ? 0 : 1;
    }
  }
  if (b.full) {
    if (b.json['projects'] is List) {
      ProjectStore.i.projects..clear()..addAll([for (final p in b.json['projects'] as List) Project.fromJson(p)]);
      r.counts['projects'] = ProjectStore.i.projects.length;
    }
    if (b.json['shift'] is Map) {
      ShiftStore.i.fromJson(b.json['shift']);
      r.counts['shift pattern'] = ShiftStore.i.pattern == null ? 0 : 1;
      r.counts['shift/leave entries'] = ShiftStore.i.exc.values.fold<int>(0, (a, l) => a + l.length) + ShiftStore.i.adj.length;
      r.counts['teams'] = ShiftStore.i.teams.length;
    }
    if (b.json['safetyLib'] is Map) { SafetyStore.i.fromJson(b.json['safetyLib']); }
    if (b.json['crew'] is Map) { // v2.17 Crew: scoreboards, spinners, game links
      CrewStore.i.fromJson(b.json['crew']);
      r.counts['team boards'] = CrewStore.i.boards.length;
    }
    if (b.json['team'] is Map) { // v2.20
      TeamStore.i.fromJson(b.json['team'], restore: true);
      r.counts['team members'] = TeamStore.i.active.length;
    }
    if (b.json['arcade'] is Map) { // v2.19 Arcade: library list, core options, battery saves and states
      r.counts['game saves'] = await EmuStore.i.restore(b.json['arcade'], (n) {
        // v2.38.6: the save files were streamed to disk in prepare; this only counts the ones the file holds
        return n.isNotEmpty && b.hasMedia(n) ? (b.media[n] ?? Uint8List(0)) : null;
      }, writeFiles: false, persist: false);
    }
    if (b.json['settings'] is Map) {
      var n = 0;
      for (final e in (b.json['settings'] as Map).entries) {
        final v = e.value;
        if (v is bool && StoredSettings.values[e.key] != null) { StoredSettings.values[e.key]!.value = v; n++; }
        if (v is int && StoredSettings.ints[e.key] != null) { StoredSettings.ints[e.key]!.value = v; n++; }
      }
      r.counts['settings'] = n;
    }
    if (b.json['inbox'] is List) {
      final inbox = inboxRef()..clear();
      inbox.addAll(await photos(b.json['inbox']));
      r.counts['inbox photos'] = inbox.length;
    }
    if (b.json['inboxGroups'] is List) {
      quickGroups..clear()..addAll(await contentOf(b.json['inboxGroups'] as List));
      r.counts['inbox entries'] = quickGroups.length;
    }
    // Machines restored with ids that a Start-empty reset marked as deleted must not vanish on the next launch.
    TreeStore.i.deleted.removeAll(b.assetsJ.map((a) => a['id']));
  }
  return r;
}

/// Full transfer: clear this phone's records first (the bundle then becomes the whole dataset).
void clearForFull(Bundle b) {
  final incoming = {for (final a in b.assetsJ) a['id'] as String};
  final t = TreeStore.i;
  // v2.39.3: with a partial selection only the ticked categories are cleared (and then replaced); the rest of the phone stays.
  if (b.inc('machines')) {
    t.deleted.addAll(assets.where((a) => !a.id.startsWith('USR') && !incoming.contains(a.id)).map((a) => a.id));
    assets.clear();
    t.userAssets.clear();
    hubs.clear();
  }
  if (b.inc('jobs')) jobs.clear();
  if (b.inc('parts')) PartsStore.i.parts.clear();
  if (b.inc('sops')) { sops.clear(); sopLinks.clear(); }
  if (b.inc('docs')) DocStore.i.docs.clear();
  if (b.inc('projects')) ProjectStore.i.projects.clear();
  if (b.inc('inbox')) { inboxRef().clear(); quickGroups.clear(); }
}

/// Replace for a section/group: remove what the bundle replaces, then import it.
void clearForReplace(Bundle b) {
  if (b.scope == 'section') {
    switch (b.section) {
      case 'jobs': jobs.clear();
      case 'parts': PartsStore.i.parts.clear();
      case 'sops': sops.clear(); sopLinks.clear();
      case 'docs': DocStore.i.docs.clear();
      case 'projects': ProjectStore.i.projects.clear();
      case 'vault': VaultStore.i.entries.clear();
      case 'assets':
        final t = TreeStore.i;
        t.deleted.addAll(assets.where((a) => !a.id.startsWith('USR')).map((a) => a.id));
        assets.clear(); t.userAssets.clear(); t.groups.clear(); hubs.clear();
    }
  } else if (b.scope == 'group' && b.section == 'parts') {
    final cats = {for (final p in b.parts) p['category']};
    PartsStore.i.parts.removeWhere((p) => cats.contains(p.category));
  }
  // Groups (cells): duplicates are replaced item by item, so nothing outside the group is touched.
}

/// Live per-category counts, shown on the restore summary so the user can confirm.
List<(String, int, String)> restoreCounts() {
  final s = ShiftStore.i;
  final leave = s.adj.length;
  return [
    ('Jobs', jobs.length, '${jobs.fold<int>(0, (a, j) => a + j.steps.length)} steps'),
    ('Parts', PartsStore.i.parts.length, ''),
    ('Machines', assets.length, ''),
    ('Groups', TreeStore.i.groups.length, ''),
    ('Projects', ProjectStore.i.projects.length, ''),
    ('Documents', DocStore.i.docs.length, ''),
    ('Vault logins', VaultStore.i.count, VaultStore.i.count == 0 ? '' : VaultStore.i.unlocked ? '' : 'unlock to view'),
    ('Shift pattern', s.pattern == null ? 0 : 1, s.pattern?.name ?? 'not set'),
    ('Shift exceptions', s.exc.values.fold<int>(0, (a, l) => a + l.length), ''),
    ('Leave register entries', leave, ''),
    ('Teams', s.teams.length, ''),
    ('Inbox photos', inboxRef().length + quickGroups.fold<int>(0, (a, g) => a + g.photos.length), ''),
  ];
}
