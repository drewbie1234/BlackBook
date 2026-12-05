// v1.8 – One local store for jobs, SOPs, parts, asset hubs, quick-capture inbox, asset photos and settings.
// Versioned JSON document, atomic writes (native) with a .bak copy, autosave every few seconds and on pause.
// Shift, groups, documents, projects and the vault keep their own (already persisted) stores.
import 'add_content.dart' show ContentItem, infoToJson, infoFromJson, quickGroups;
import 'dart:async';
import 'dart:convert';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'data.dart';
import 'safety.dart';
import 'parts.dart';
import 'sop_migrate.dart' show migrateSopsToJobs;
import 'store_io.dart' if (dart.library.js_interop) 'store_io_web.dart' as io;

/// Settings that live in the store (set by main.dart).
class StoredSettings {
  static final values = <String, ValueNotifier<bool>>{};
  static final ints = <String, ValueNotifier<int>>{};
}

/// Hook for globals that live outside data.dart (e.g. main.dart's quick-capture inbox).
List<Photo> Function() inboxRef = () => [];

class AppDb with WidgetsBindingObserver {
  static final i = AppDb._();
  AppDb._();
  static const schema = 1;
  bool loaded = false, firstRun = false;
  String? _last;
  Timer? _timer;
  DateTime? lastSaved;
  final _written = Expando<String>();
  // Keep cached files until the process ends: a removed byte-backed Photo may
  // be restored/reused later and _written would still point at the same file.
  final _writtenPaths = <String>{};

  /// Loads the store. On the very first run (no file yet) the in-memory demo data is kept and saved.
  Future<void> load() async {
    String? s;
    try {
      s = await io.readDb();
    } catch (_) {}
    if (s == null) {
      firstRun = true;
    } else {
      try {
        final raw = jsonDecode(s) as Map<String, dynamic>;
        // v2.36: one-time copy of everything before SOPs become jobs
        if (raw['sopsMigrated'] != true) { try { await io.keepDbCopy('pre-v2.36', s); } catch (_) {} }
        restore(migrate(raw));
      } catch (e) {
        debugPrint('Black Book store: could not read saved data ($e). Keeping demo data.');
      }
    }
    if (!sopsMigrated) migrateSopsToJobs();
    loaded = true;
    WidgetsBinding.instance.addObserver(this);
    await save();
    // v2.9: autosave only when something may have changed. Data only changes after the user touches or types
    // (or the app comes back from the camera / another app), so those mark the store dirty and a save follows
    // 2 s after the last one. A 60 s safety-net save still runs, and explicit save() calls always write.
    if (!_hooked) {
      _hooked = true;
      GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
      HardwareKeyboard.instance.addHandler(_onKey);
    }
    _timer ??= Timer.periodic(safetyInterval, (_) => save());
  }

  static const debounce = Duration(seconds: 2), safetyInterval = Duration(seconds: 60);
  bool _hooked = false;
  /// True when the in-memory data may differ from the saved file.
  bool dirty = false;
  Timer? _debounce;
  /// Number of snapshots actually built by autosave (for tests and the perf report).
  int snapshots = 0;

  void _onPointer(PointerEvent e) { if (e is PointerUpEvent) markDirty(); }
  bool _onKey(KeyEvent e) { markDirty(); return false; }

  /// Something may have changed: save once things are quiet for [debounce].
  void markDirty() {
    if (!loaded) return;
    dirty = true;
    _debounce?.cancel();
    _debounce = Timer(debounce, () { if (dirty) save(); });
  }

  /// Schema migrations. v0 (no schema field) → v1: nothing to convert yet.
  static Map<String, dynamic> migrate(Map<String, dynamic> m) {
    final v = (m['schema'] as int?) ?? 0;
    if (v < 1) m['schema'] = 1;
    return m;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) markDirty();
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive || state == AppLifecycleState.detached) save();
  }

  /// Stops autosave (before a reset wipes the files).
  void halt() {
    loaded = false;
    _timer?.cancel();
    _timer = null;
    _debounce?.cancel();
    _debounce = null;
    dirty = false;
    _last = null;
  }

  Future<void>? _saving;
  int _savePauses = 0;

  /// Drain a running write before a multi-store operation changes live records.
  /// The caller commits explicitly, or restores its snapshot before returning.
  Future<T> withSavesPaused<T>(Future<T> Function() body) async {
    _savePauses++;
    _debounce?.cancel();
    try {
      await _saving;
      return await body();
    } finally {
      _savePauses--;
    }
  }

  Future<void> save({bool strict = false, bool allowWhilePaused = false}) async {
    if (!loaded || (_savePauses > 0 && !allowWhilePaused)) return;
    // A strict transaction commit must snapshot the final state after any
    // preceding write, rather than return while that older write is in flight.
    while (_saving != null) {
      try { await _saving; } catch (_) {
        // The preceding caller observes its own failure; retry this snapshot.
      }
    }
    if (!loaded || (_savePauses > 0 && !allowWhilePaused)) return;
    final write = _writeSnapshot(strict: strict);
    _saving = write;
    try {
      await write;
    } finally {
      _saving = null;
    }
  }

  Future<void> _writeSnapshot({required bool strict}) async {
    dirty = false;
    snapshots++;
    try {
      final json = jsonEncode(await snapshot(writeMedia: io.storeHasFiles));
      if (json != _last) {
        await io.writeDb(json);
        _last = json;
        lastSaved = DateTime.now();
      }
    } catch (e) {
      dirty = true;
      debugPrint('Black Book store: save failed ($e)');
      if (strict) rethrow;
    }
  }

  Future<int> mediaBytes() => io.mediaBytes();
  int get dbBytes => _last?.length ?? 0;

  /// Cleanup must protect both live records and the last committed database.
  /// A regular in-memory snapshot embeds photo bytes and omits cached paths.
  Future<String> mediaCleanupReferences() async =>
      '${_last ?? ''}\n${jsonEncode(await snapshot())}\n${_writtenPaths.join('\n')}';

  // ───────── encoding ─────────
  Future<Map<String, dynamic>> _photo(Photo p, bool writeMedia) async {
    if (p.asset != null && p.bytes == null) return {'a': p.asset, 'l': p.label};
    if (p.path != null && p.bytes == null) return {'p': p.path, 'l': p.label};
    if (writeMedia && p.bytes != null) {
      final path = _written[p] ??= await io.saveMedia(p.bytes!, 'jpg');
      _writtenPaths.add(path);
      return {'p': path, 'l': p.label};
    }
    return {'b': p.bytes == null ? null : base64Encode(p.bytes!), 'a': p.asset, 'l': p.label};
  }

  Future<List<Map<String, dynamic>>> _photos(List<Photo> ps, bool w) async => [for (final p in ps) await _photo(p, w)];

  /// v2.10: Information items with their group photos written to files like every other photo.
  Future<List<Map<String, dynamic>>> _info(List<ContentItem> l, bool w) async => [for (final c in l) {...c.toJson(), if (c.photos.isNotEmpty) 'ps': await _photos(c.photos, w)}];

  static Job jobOf(Map j) => Job(j['id'], j['assetId'] ?? '', j['title'] ?? '', j['alarm'] ?? '—', j['date'] ?? '', [
              for (final s in (j['steps'] ?? []) as List)
                JobStep(s['text'] ?? '', audio: [for (final v in (s['audio'] ?? []) as List) VoiceNote.fromJson(v)], clips: s['clips'] is List ? [for (final k in s['clips'] as List) VideoClip.fromJson(k)] : null, videos: s['videos'] ?? 0, voice: List<String>.from(s['voice'] ?? []), docs: List<String>.from(s['docs'] ?? []),
                    parts: Map<String, int>.from(s['parts'] ?? {}), photos: [for (final p in (s['photos'] ?? []) as List) photoOf(p)], info: infoFromJson(s['info']), safety: StepSafety.fromJson(s['safety'] as Map?), done: s['done'] == true),
            ], notes: j['notes'] ?? '', projectId: j['projectId'], info: infoFromJson(j['info']), status: j['status'] ?? 'done', doneAt: DateTime.tryParse(j['doneAt'] ?? ''), machines: j['assetIds'] is List ? List<String>.from(j['assetIds']) : null)
      ..fromSop = j['fromSop'] as String?
      ..fromSopFingerprint = j['fromSopFingerprint'] as String?;
  static PartRec partOf(Map p) => PartRec(p['id'], p['partNo'] ?? '', p['desc'] ?? '', p['maker'] ?? '', p['rs'] ?? '', p['location'] ?? '', p['category'] ?? 'Consumables',
                source: p['source'] ?? 'Manual', assets: Set<String>.from(p['assets'] ?? []), notes: List<String>.from(p['notes'] ?? []), photos: [for (final x in (p['photos'] ?? []) as List) photoOf(x)], info: infoFromJson(p['info']), stock: p['stock'], minStock: p['min']);
  static Photo photoOf(Map j) => j['p'] != null ? Photo(path: j['p'], label: j['l'] ?? '') : j['b'] != null ? Photo(bytes: base64Decode(j['b']), label: j['l'] ?? '') : Photo(asset: j['a'], label: j['l'] ?? '');

  Future<Map<String, dynamic>> _job(Job j, bool w) async =>
            {
              'id': j.id, 'assetId': j.assetId, 'assetIds': j.machines, 'title': j.title, 'alarm': j.alarm, 'date': j.date, 'notes': j.notes, 'projectId': j.projectId, if (j.fromSop != null) 'fromSop': j.fromSop, if (j.fromSopFingerprint != null) 'fromSopFingerprint': j.fromSopFingerprint, 'info': infoToJson(j.info), 'status': j.status, if (j.doneAt != null) 'doneAt': j.doneAt!.toIso8601String(),
              'steps': [for (final s in j.steps) {'text': s.text, if (s.info.isNotEmpty) 'info': await _info(s.info, w), 'clips': [for (final k in s.clips) k.toJson()], 'audio': [for (final v in s.audio) v.toJson()], 'voice': s.voice, 'docs': s.docs, 'parts': s.parts, 'photos': await _photos(s.photos, w), if (!s.safety.isEmpty) 'safety': s.safety.toJson(), if (s.done) 'done': true}],
            };

  Future<Map<String, dynamic>> _part(PartRec p, bool w) async =>
            {
              'id': p.id, 'partNo': p.partNo, 'desc': p.desc, 'maker': p.maker, 'rs': p.rs, 'location': p.location, 'category': p.category, 'source': p.source,
              'assets': p.assetIds.toList(), 'notes': p.notes, 'photos': await _photos(p.photos, w), 'info': infoToJson(p.info), if (p.stock != null) 'stock': p.stock, if (p.minStock != null) 'min': p.minStock,
            };

  Future<Map<String, dynamic>> snapshot({bool writeMedia = false}) async => {
        'schema': schema,
        'savedAt': DateTime.now().toIso8601String(),
        'jobs': [for (final j in jobs) await _job(j, writeMedia)],
        'trash': [for (final t in Trash.i.items) {'at': t.at.toIso8601String(), if (t.job != null) 'job': await _job(t.job!, writeMedia), if (t.part != null) 'part': await _part(t.part!, writeMedia), if (t.kind != null) 'kind': t.kind, if (t.data.isNotEmpty) 'data': t.data, if (t.label.isNotEmpty) 'label': t.label, if (t.step != null) 'step': await _job(Job('_', '', '', '', '', [t.step!]), writeMedia)}],
        'deletedSops': deletedSops.toList(),
        'sopsMigrated': sopsMigrated,
        'hubs': {
          for (final a in assets)
            if (_hubUsed(a.id))
              a.id: {
                'sops': hubFor(a.id).sops, 'manuals': hubFor(a.id).manuals, 'notes': hubFor(a.id).notes, 'links': hubFor(a.id).links,
                'parts': [for (final p in hubFor(a.id).parts) {'name': p.name, 'source': p.source, 'qty': p.qty}],
                'photos': await _photos(hubFor(a.id).photos, writeMedia), 'info': infoToJson(hubFor(a.id).info),
              }
        },
        'assetPhotos': {for (final a in assets) if (a.photo != null) a.id: await _photo(a.photo!, writeMedia)},
        'parts': [for (final p in PartsStore.i.parts) await _part(p, writeMedia)],
        'sops': {for (final e in sops.entries) e.key: e.value.toJson()},
        'sopInfo': {for (final e in sops.entries) if (e.value.info.isNotEmpty) e.key: infoToJson(e.value.info)},
        'sopLinks': {for (final e in sopLinks.entries) e.key: e.value.toList()},
        'inbox': await _photos(inboxRef(), writeMedia),
        'inboxGroups': await _info(quickGroups, writeMedia),
        'settings': {for (final e in StoredSettings.values.entries) e.key: e.value.value, for (final e in StoredSettings.ints.entries) e.key: e.value.value},
      };

  bool _hubUsed(String id) => hubs.containsKey(id);

  /// Replaces the in-memory data with a saved snapshot.
  void restore(Map<String, dynamic> m, {bool migrateLegacy = true}) {
    if (m['jobs'] is List) {
      jobs
        ..clear()
        ..addAll([
          for (final j in m['jobs'] as List) jobOf(j),
        ]);
    }
    if (m['hubs'] is Map) {
      hubs.clear();
      for (final e in (m['hubs'] as Map).entries) {
        final h = e.value as Map;
        hubs[e.key] = Hub(
            sops: List<String>.from(h['sops'] ?? []), manuals: List<String>.from(h['manuals'] ?? []), notes: List<String>.from(h['notes'] ?? []),
            links: [for (final l in (h['links'] ?? []) as List) List<String>.from(l)], parts: [for (final p in (h['parts'] ?? []) as List) Part(p['name'], p['source'] ?? '', p['qty'] ?? 1)],
            photos: [for (final p in (h['photos'] ?? []) as List) photoOf(p)], info: infoFromJson(h['info']));
      }
    }
    if (m['assetPhotos'] is Map) {
      final ap = m['assetPhotos'] as Map;
      for (final a in assets) {
        a.photo = ap[a.id] == null ? null : photoOf(ap[a.id]);
      }
    }
    if (m['parts'] is List) {
      PartsStore.i.parts
        ..clear()
        ..addAll([
          for (final p in m['parts'] as List) partOf(p),
        ]);
      PartsStore.i.changed();
    }
    Trash.i.items..clear()..addAll([for (final t in (m['trash'] ?? []) as List) TrashItem(DateTime.tryParse(t['at'] ?? '') ?? DateTime.now(), job: t['job'] is Map ? jobOf(t['job']) : null, part: t['part'] is Map ? partOf(t['part']) : null, kind: t['kind'], data: t['data'] is Map ? Map<String, dynamic>.from(t['data']) : null, label: t['label'] ?? '', step: t['step'] is Map ? jobOf(t['step']).steps.firstOrNull : null)]);
    if (migrateLegacy) Trash.i.prune();
    deletedSops..clear()..addAll([for (final x in (m['deletedSops'] ?? []) as List) '$x']);
    if (m['sops'] is Map) {
      sops..clear()..addAll({for (final e in (m['sops'] as Map).entries) e.key as String: Sop.fromJson(e.value)});
      if (m['sopInfo'] is Map) { for (final e in (m['sopInfo'] as Map).entries) { sops[e.key]?.info.addAll(infoFromJson(e.value)); } }
    }
    if (m['sopLinks'] is Map) {
      sopLinks..clear()..addAll({for (final e in (m['sopLinks'] as Map).entries) e.key as String: Set<String>.from(e.value)});
    }
    // v2.36: SOPs live on as jobs (old saves, backups and imports convert here)
    sopsMigrated = m['sopsMigrated'] == true;
    if (migrateLegacy && (!sopsMigrated || sops.isNotEmpty)) migrateSopsToJobs();
    quickGroups..clear()..addAll(infoFromJson(m['inboxGroups']));
    if (m['inbox'] is List) {
      inboxRef()..clear()..addAll([for (final p in m['inbox'] as List) photoOf(p)]);
    }
    if (m['settings'] is Map) {
      for (final e in (m['settings'] as Map).entries) {
        if (e.value is int) {
          StoredSettings.ints[e.key]?.value = e.value as int;
        } else {
          StoredSettings.values[e.key]?.value = e.value == true;
        }
      }
    }
  }
}
