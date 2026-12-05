// v2.29.3 Send file, game saves and invites over Crew Link (the existing encrypted, crew-key-authenticated channel).
// Only files the user picks are sent: nothing from the vault, assets or jobs goes automatically. The receiver
// always confirms first. Transfers go in chunks and resume where they stopped if the link drops.
// Game saves: save files and save states only (never games, discs or BIOS), size-capped, and the receiver's
// current save is backed up before one is applied. Received files go where the receiver chooses on accept
// (BlackBook/Received by default, or any folder they pick; the last choice is remembered).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'bundle_io.dart' show isRawZipHeader;
import 'crewlink/link.dart';
import 'crewsec/sec.dart' as sec;
import 'crew_drop.dart' show sendToCrew, CrewPayload;
import 'crew_link_switch.dart' show needCrewLink;
import 'ds.dart';
import 'emu_cores.dart';
import 'emu_store.dart';
import 'ext_emu.dart';
import 'transfer_progress.dart';
import 'game_folders.dart';
import 'arcade_transfer.dart' show BatchRow;

/// Where a file to send comes from.
abstract class FileSource {
  int get size;
  Future<Uint8List> read(int off, int len);
}
class BytesSource implements FileSource {
  final Uint8List b; BytesSource(this.b);
  @override int get size => b.length;
  @override Future<Uint8List> read(int off, int len) async => Uint8List.sublistView(b, off, math.min(b.length, off + len));
}
class PathSource implements FileSource {
  final File f; @override final int size; PathSource(this.f) : size = f.lengthSync();
  @override Future<Uint8List> read(int off, int len) async { final r = await f.open(); try { await r.setPosition(off); return await r.read(len); } finally { await r.close(); } }
}
class UriSource implements FileSource {
  final String uri; @override final int size; UriSource(this.uri, this.size);
  @override Future<Uint8List> read(int off, int len) async => (await ExtHost.ch.invokeMethod<Uint8List>('readChunk', {'uri': uri, 'off': off, 'len': len}))!;
}

// ───── save-only rules ─────
const kSaveExts = {'sav', 'srm', 'st1', 'st2', 'st3', 'state', 'mcr'};
const kSaveMax = 8 << 20; // a PS1 save state is ~5 MB
/// Game and BIOS file types, never accepted as a save.
Set<String> get kBlockedForSaves => {...allExtensions, ...{for (final a in kExtApps) ...a.exts}, 'bin', 'rom', 'bios', 'zip', '7z', 'rar', 'apk'};
/// Why a file can't go as a save (null = fine).
String? saveProblem(String name, int size) {
  final e = extOf(name);
  if (kBlockedForSaves.contains(e) || !kSaveExts.contains(e)) return 'Only save files and save states can be shared (.sav, .srm, .st1–.st3). Games, discs and BIOS files never are.';
  if (size > kSaveMax) return 'That save is too big to share (${(size / (1 << 20)).toStringAsFixed(1)} MB, limit ${kSaveMax >> 20} MB)';
  if (size <= 0) return 'That save is empty';
  return null;
}
const kFileMax = 4 << 30; // Send file cap to a phone still on v2.31 or older (what its app accepts)
/// v2.32: no fixed cap between v2.32 phones; the receiver checks its free storage first.
const kV2Chunk = 1 << 20;
/// How much a sender keeps in flight before the receiver says it has written it (bounded memory on both sides).
const kV2Window = 6;

/// v2.38.3: [delivered] = the other phone confirmed it has the offer and is waiting for its user to accept;
/// [queued] = the offer has not reached the other phone (link down, send failed): it is sent again when that phone links.
enum TState { offered, waiting, delivered, queued, sending, receiving, paused, done, declined, blocked, failed }

/// A received backup file kept in the app. [orphan] = an older v2.38.3 file still named `<id>.part`.
class ReceivedFile {
  final File file; final String name; final int size; final DateTime modified; final bool orphan;
  const ReceivedFile(this.file, this.name, this.size, this.modified, this.orphan);
}
const bundleMagicName = 'FIXIT1';

class Transfer {
  final String id, kind, name; // kind: file | save | invite
  final int size;
  final Map<String, dynamic> meta;
  final bool incoming;
  String peerId, peerName;
  int done = 0;
  TState state;
  String note = '';
  /// v2.38.3: the other phone's device id (the offer is re-sent to it when it links again), when the offer was made,
  /// how many times it was sent, and whether the receiver has been asked on screen.
  String toDev = '';
  DateTime? offeredAt;
  int tries = 0;
  bool prompted = false;
  Timer? ackTimer;
  String? savedAt;
  /// v2.38.4: when the data started to flow, where it started from (resume), a rolling speed mark, the check in progress,
  /// and the finished file (a received backup is renamed from `<id>.part` to its real .blackbook name).
  DateTime? startedAt;
  int from0 = 0, _markBytes = 0;
  DateTime? _markAt;
  bool finishing = false, verifying = false;
  /// v2.39.2: this phone said yes to it once (it carries on by itself after a drop or a restart, never asks again), and which send loop owns it.
  bool everAccepted = false;
  int sendGen = 0;
  /// Cancelled here while the other phone was away: it is told when it links again.
  bool cancelPending = false;
  String? finalPath;
  /// Where a received file goes: a granted folder tree, a path inside it, and how to show it.
  ({String tree, String path, String label})? dest;
  LinkSession? s;
  FileSource? src;
  // v2.32 end-to-end: content key (sealed to the receiver in the offer), nonce prefix, chunk size
  bool v2 = false;
  Uint8List? ck, np;
  int cs = 0, acked = 0;
  RandomAccessFile? out;
  /// Throughput of the last run (bytes / second), for the transfer card and the report.
  double rate = 0;
  Transfer({required this.id, required this.kind, required this.name, required this.size, required this.meta, required this.incoming, required this.peerId, required this.peerName, required this.state, this.s, this.src});
  double get progress => size <= 0 ? (state == TState.done ? 1 : 0) : done / size;
  bool get active => state == TState.sending || state == TState.receiving;
  /// Seconds left at the current speed (null = not known yet).
  int? get etaSeconds => rate > 1 && size > done ? ((size - done) / rate).ceil() : null;
  /// Call as bytes move: keeps [rate] as a smoothed bytes-per-second over about a second.
  void tick() {
    final now = DateTime.now();
    final m = _markAt;
    if (m == null) { _markAt = now; _markBytes = done; return; }
    final dt = now.difference(m).inMilliseconds;
    if (dt >= 1000) {
      final inst = (done - _markBytes) * 1000 / dt;
      rate = rate <= 0 ? inst : rate * 0.6 + inst * 0.4;
      _markAt = now; _markBytes = done;
    }
  }
  /// An outgoing offer that the other phone has not accepted yet and that should be sent again after a drop.
  bool get resendable => !incoming && (state == TState.waiting || state == TState.delivered || state == TState.queued || state == TState.paused);
}

/// Collects the one digest a chunked SHA-256 produces.
class _DigestSink implements Sink<Digest> {
  Digest? digest;
  @override void add(Digest d) => digest = d;
  @override void close() {}
}
/// SHA-256 of a file, read in pieces (a 320 MB backup never sits in memory).
Future<String> sha256OfFile(File f) async {
  final out = _DigestSink();
  final c = sha256.startChunkedConversion(out);
  await for (final b in f.openRead()) { c.add(b); }
  c.close();
  return out.digest.toString();
}
/// A file that is a Black Book backup or a team-sent bundle zip that arrived complete (FIXIT1 header, or a whole zip).
Future<bool> looksLikeBackupFile(File f) async {
  try {
    final len = await f.length();
    if (len < 24) return false;
    final head = await f.openRead(0, 6).fold<List<int>>([], (a, b) => a..addAll(b));
    if (ascii.decode(head, allowInvalid: true) == bundleMagicName) return true;
    if (!isRawZipHeader(head)) return false;
    final r = await f.open();
    try { await r.setPosition(len - 22); final t = await r.read(22); return t.length == 22 && t[0] == 0x50 && t[1] == 0x4B && t[2] == 5 && t[3] == 6; } finally { await r.close(); }
  } catch (_) { return false; }
}
bool isBlackbookName(String n) => n.toLowerCase().endsWith('.blackbook');

String fileId(String name, int size, String peer, String kind) => 'F${sha1.convert(utf8.encode('$kind|$name|$size|$peer')).toString().substring(0, 15)}';

/// v2.39: many files that go as one offer (the Arcade transfer). The receiver accepts once; the files then arrive one after
/// another. Each file keeps its own progress, checksum, retry and the 1-hour retry queue of a single file.
class Batch {
  final String id, name;
  final int total, bytes;
  final bool incoming;
  String peerId, peerName;
  bool accepted = false, declined = false, prompted = false, pumping = false, merged = false;
  String note = '';
  Batch(this.id, this.name, this.total, this.bytes, this.incoming, this.peerId, this.peerName);
}

class FileShare extends ChangeNotifier implements LinkChannel {
  static final i = FileShare();
  @override
  String get name => 'files';
  CrewLink? hub;
  int chunk = 48 << 10;
  final transfers = <String, Transfer>{};
  /// v2.39 batches by id (both the ones being sent and the ones being received).
  final batches = <String, Batch>{};
  Batch? batchOf(Transfer t) { final id = t.meta['batch']; return id is String ? batches['${t.incoming ? 'in' : 'out'}:$id'] : null; }
  /// The files of a batch in the order they were offered.
  List<Transfer> members(Batch b) => [for (final t in transfers.values) if (t.incoming == b.incoming && t.meta['batch'] == b.id) t]..sort((a, c) => ((a.meta['bi'] as num?) ?? 0).compareTo((c.meta['bi'] as num?) ?? 0));
  /// "3 of 12": how many files have arrived (or been sent) out of all of them, and the bytes so far.
  ({int done, int total, int failed, int bytesDone, int bytesTotal}) batchProgress(Batch b) {
    final ms = members(b);
    final done = ms.where((t) => t.state == TState.done).length, failed = ms.where((t) => t.state == TState.failed || t.state == TState.blocked).length;
    return (done: done, total: b.total, failed: failed, bytesDone: ms.fold(0, (a, t) => a + (t.state == TState.done ? t.size : t.done)), bytesTotal: b.bytes);
  }
  /// Test hooks: where partial files live, and how a finished general file is saved (default: Download/BlackBook/Received).
  /// v2.32: on Android, staged in the app's folder on shared storage, so a finished file can be moved into the chosen
  /// folder instead of copied (no second copy's worth of free space needed).
  Future<Directory> Function() partDir = () async {
    if (Platform.isAndroid) { try { final e = await getExternalStorageDirectory(); if (e != null) return Directory('${e.path}/received'); } catch (_) {} }
    return Directory('${(await getApplicationSupportDirectory()).path}/received');
  };
  Future<String> Function(File part, String name)? saveHook;
  /// v2.31.5: a received controller preset (meta 'preset') is also added to Controller presets.
  Future<void> Function(String name, String text, Map<String, dynamic> meta)? presetHook;
  /// A received Black Book share/backup (.blackbook). The app opens the preview.
  Future<void> Function(Transfer t, File p)? bundleHook;
  void useHub(CrewLink h) { if (h.channels.containsKey(name)) return; hub = h; h.register(this); h.addListener(_hubChanged); }

  // ───── v2.38.3: delivery, queue and the activity log ─────
  /// How long to wait for the other phone to confirm an offer before sending it once more.
  static Duration deliveryWait = const Duration(seconds: 8);
  /// A queued offer that nobody picked up for this long is given up (the sender is told).
  static Duration queueLimit = const Duration(hours: 1);
  /// Called on the receiving phone for a new incoming offer (the app shows the accept prompt and a notification).
  void Function(Transfer t)? onIncomingOffer;
  void _log(String text, {String kind = 'transfer', String? fix}) { try { hub?.note(kind, text, fix: fix); } catch (_) {} }
  static String _what(Transfer t) => t.kind == 'invite' ? 'an invite "${t.name}"' : t.kind == 'save' ? 'the save "${t.name}"' : '"${t.name}"';
  String _who(Transfer t) => t.peerName.isEmpty ? 'a team mate' : t.peerName;

  // ───── v2.39.2: progress updates are coalesced (a fast transfer used to rebuild every open screen hundreds of times a second) ─────
  Timer? _pn;
  bool _pnDirty = false;
  void _progressNotify() {
    if (_pn != null) { _pnDirty = true; return; }
    notifyListeners();
    _pn = Timer(const Duration(milliseconds: 250), () { _pn = null; if (_pnDirty) { _pnDirty = false; notifyListeners(); } });
  }
  @override
  void dispose() { _pn?.cancel(); super.dispose(); }

  // ───── v2.39.2: what this phone already said yes to is remembered on disk, so a restart of the app (or a fold that kills it) never
  // turns a transfer in progress into a new "Incoming" question ─────
  final _okBatches = <String>{}, _okIds = <String>{}, _deadBatches = <String>{}, _deadIds = <String>{};
  bool _okLoaded = false;
  String _okFor = '';
  Future<File> _okFile() async { final d = await partDir(); await d.create(recursive: true); return File('${d.path}/accepted.json'); }
  Future<void> _okLoad() async {
    final dir = (await partDir()).path;
    if (_okLoaded && _okFor == dir) return;
    if (_okLoaded) { _okBatches.clear(); _okIds.clear(); _deadBatches.clear(); _deadIds.clear(); } // another staging folder (a test, or the folder was moved)
    _okLoaded = true; _okFor = dir;
    try {
      final f = await _okFile();
      if (await f.exists()) { final j = jsonDecode(await f.readAsString()) as Map; _okBatches.addAll([for (final x in (j['b'] as List? ?? const [])) '$x']); _okIds.addAll([for (final x in (j['t'] as List? ?? const [])) '$x']); _deadBatches.addAll([for (final x in (j['xb'] as List? ?? const [])) '$x']); _deadIds.addAll([for (final x in (j['xt'] as List? ?? const [])) '$x']); }
    } catch (_) {}
  }
  /// Cancelled or declined here (or cancelled by the sender): an offer for it is never asked about again.
  Future<bool> isDead({String? batch, String? id}) async { await _okLoad(); return (batch != null && _deadBatches.contains(batch)) || (id != null && _deadIds.contains(id)); }
  Future<void> _bury({String? batch, String? id}) async {
    await _okLoad();
    if (batch != null) { _deadBatches.add(batch); _okBatches.remove(batch); }
    if (id != null) { _deadIds.add(id); _okIds.remove(id); }
    while (_deadBatches.length > 200) { _deadBatches.remove(_deadBatches.first); }
    while (_deadIds.length > 600) { _deadIds.remove(_deadIds.first); }
    await _saveOk();
  }
  Future<void> _saveOk() async { try { await (await _okFile()).writeAsString(jsonEncode({'b': _okBatches.toList(), 't': _okIds.toList(), 'xb': _deadBatches.toList(), 'xt': _deadIds.toList()})); } catch (_) {} }
  Future<bool> wasAccepted({String? batch, String? id}) async { await _okLoad(); return (batch != null && _okBatches.contains(batch)) || (id != null && _okIds.contains(id)); }
  Future<void> _remember({String? batch, String? id, bool forget = false}) async {
    await _okLoad();
    var changed = false;
    if (batch != null) changed |= forget ? _okBatches.remove(batch) : _okBatches.add(batch);
    if (id != null) changed |= forget ? _okIds.remove(id) : _okIds.add(id);
    if (!changed) return;
    while (_okBatches.length > 100) { _okBatches.remove(_okBatches.first); }
    while (_okIds.length > 300) { _okIds.remove(_okIds.first); }
    await _saveOk();
  }

  /// A session closed or opened: offers waiting on a closed link are queued, with the reason.
  void _hubChanged() {
    var changed = false;
    for (final t in transfers.values) {
      // v2.39.2: a transfer that was arriving when the link dropped says so (one calm state: it resumes by itself, or Cancel), instead of looking alive
      if (t.incoming && t.state == TState.receiving && t.s != null && t.s!.state == SessionState.closed) {
        t..state = TState.paused..note = 'Transfer stopped: the link dropped. It carries on by itself when ${_who(t)} links again, or tap Cancel.';
        _log('The link to ${_who(t)} dropped while ${_what(t)} was arriving. It carries on by itself when they link again', kind: 'error');
        changed = true;
      }
      if (!t.resendable || t.state == TState.queued || t.state == TState.paused) continue;
      final s = t.s;
      if (s != null && s.state == SessionState.closed) {
        t.ackTimer?.cancel();
        t..state = TState.queued..note = 'The link to ${_who(t)} dropped. Will send it again when they link.';
        _log('Not delivered to ${_who(t)} yet: the link dropped. ${_what(t)} will go when they link again', fix: 'Keep both phones near each other with Black Book open');
        changed = true;
      }
      if (t.offeredAt != null && !(batchOf(t)?.accepted ?? false) && DateTime.now().difference(t.offeredAt!) > queueLimit) {
        t..state = TState.failed..note = 'Not delivered: ${_who(t)} did not link within ${queueLimit.inMinutes} minutes';
        _log('Gave up sending ${_what(t)} to ${_who(t)}: they did not link in time', kind: 'error');
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  /// A phone linked: send it again whatever it has not accepted yet (it carries on from what already arrived).
  Future<void> _resendTo(LinkSession s) async {
    final dev = s.peerCard?.dev ?? s.peerId;
    for (final t in [...transfers.values]) {
      if (t.cancelPending && !t.incoming && t.toDev == dev) { try { await s.send(name, 'cancel', {'id': t.id}); t.cancelPending = false; } catch (_) {} continue; }
      if (!t.resendable || t.toDev != dev || t.state == TState.failed) continue;
      if (identical(t.s, s) && t.state != TState.queued && t.state != TState.paused) continue; // this link already carries it
      try {
        _log('${_who(t)} is back: sending the offer for ${_what(t)} again');
        await offer(s, kind: t.kind, name: t.name, src: t.src, meta: t.meta, idOverride: t.id);
      } catch (e) { _log('Could not send the offer for ${_what(t)} to ${_who(t)}: $e', kind: 'error'); }
    }
  }

  /// No confirmation yet: send the offer once more on the same open link (a few times), then say so.
  void _watchDelivery(Transfer t) {
    t.ackTimer?.cancel();
    t.ackTimer = Timer(deliveryWait, () async {
      if (t.state != TState.waiting) return;
      final s = t.s;
      if (s == null || s.state != SessionState.open) return;
      if (t.tries >= 3) {
        t.note = '${_who(t)}\'s phone has not confirmed yet. It may need the latest Black Book (2.38.3).';
        _log('${_who(t)} has not confirmed ${_what(t)}. Update Black Book on both phones', fix: 'Update Black Book to 2.38.3 on both phones');
        notifyListeners();
        return;
      }
      try { await offer(s, kind: t.kind, name: t.name, src: t.src, meta: t.meta, idOverride: t.id); } catch (_) {}
    });
  }
  List<LinkSession> get linked => [for (final s in hub?.sessions ?? const <LinkSession>[]) if (s.state == SessionState.open) s];

  Future<File> _part(String id) async { final d = await partDir(); await d.create(recursive: true); return File('${d.path}/$id.part'); }
  /// Free bytes where received files are staged (−1 = unknown). Tests replace this.
  Future<int> Function(String dir) freeBytes = (dir) async { try { return (await ExtHost.ch.invokeMethod<int>('freeSpace', {'path': dir})) ?? -1; } catch (_) { return -1; } };
  /// Can a finished file be moved into the chosen folder (same storage, no second copy)? Tests replace this.
  Future<bool> Function(String tree) canMove = (tree) async { try { return await ExtHost.ch.invokeMethod<bool>('canMove', {'tree': tree}) ?? false; } catch (_) { return false; } };
  static const _margin = 64 << 20;
  /// v2.32: is there room for [t] (what's left to arrive, plus a second copy if it can't be moved)? null = fine.
  Future<String?> roomFor(Transfer t, int have) async {
    final free = await freeBytes((await partDir()).path);
    if (free < 0) return null;
    final copy = t.kind == 'file' && t.dest != null && !await canMove(t.dest!.tree) ? t.size : 0;
    final need = (t.size - have) + copy + _margin;
    return need > free ? 'Not enough space on this phone: needs ${_mb(need)}, ${_mb(free)} free' : null;
  }

  static List<int> _signedOffer(String id, String n, int z, int cs, Uint8List w, Uint8List np) => utf8.encode('BBFILE2|$id|$n|$z|$cs|${sec.b64(sec.sha256(w))}|${sec.b64(np)}');
  static Uint8List _nonce(Uint8List np, int i) { final b = Uint8List(12)..setRange(0, 4, np); ByteData.sublistView(b).setUint32(8, i); ByteData.sublistView(b).setUint32(4, 0); return b; }
  static List<int> _aad(String id, int i) => utf8.encode('BBFILE2|$id|$i');

  /// Offer a file (or save, or invite) to one linked crew mate. Re-offering the same file resumes it.
  Future<Transfer> offer(LinkSession s, {required String kind, required String name, FileSource? src, Map<String, dynamic> meta = const {}, String? idOverride}) async {
    final size = src?.size ?? 0;
    if (kind == 'save') { final p = saveProblem(name, size); if (p != null) throw p; }
    final v2 = s.v2 && s.peerCard != null && s.id.sec != null;
    if (kind == 'file' && size > kFileMax && !v2) throw 'That file is too big to send to ${s.peerName} (limit ${kFileMax >> 30} GB until they update Black Book)';
    final bid = meta['batch'];
    final key = bid is String ? '$bid/$name' : name;
    var id = fileId(key, size, s.peerId, kind);
    // v2.39.2: a transfer that was cancelled or declined is final. Sending the same file again (the person tapped Send) is a new
    // transfer with its own id, so the other phone, which remembers the old id as refused, asks about it afresh.
    if (idOverride == null && transfers[id] != null && !transfers[id]!.incoming && transfers[id]!.state == TState.declined) {
      transfers.remove(id);
      id = fileId('$key#${DateTime.now().microsecondsSinceEpoch}', size, s.peerId, kind);
    }
    if (idOverride != null) id = idOverride;
    final first = transfers[id] == null;
    // v2.38.4: the same file again while it is moving or already delivered: no second offer (it produced a second
    // "accepted / Sent" and a second "Received" in the logs)
    final prev = transfers[id];
    if (prev != null && !prev.incoming && (prev.state == TState.done || (prev.state == TState.sending && identical(prev.s, s) && s.state == SessionState.open))) {
      if (prev.state == TState.done) _log('${_who(prev)} already has ${_what(prev)}. Not sent again');
      return prev;
    }
    final t = transfers[id] ?? Transfer(id: id, kind: kind, name: name, size: size, meta: meta, incoming: false, peerId: s.peerId, peerName: s.peerName, state: TState.waiting);
    final delivered = t.state == TState.delivered;
    t..s = s..src = src..state = (delivered ? TState.delivered : TState.waiting)..note = ''..toDev = s.peerCard?.dev ?? s.peerId;
    t.offeredAt ??= DateTime.now();
    t.tries++;
    transfers[id] = t;
    if (bid is String) { batches.putIfAbsent('out:$bid', () => Batch(bid, '${meta['bname'] ?? 'Arcade transfer'}', (meta['bn'] as num?)?.toInt() ?? 1, (meta['bz'] as num?)?.toInt() ?? 0, false, s.peerId, s.peerName)); }
    if (first || t.tries == 1) _log('Offered ${_what(t)}${size > 0 ? ' (${_mb(size)})' : ''} to ${_who(t)}');
    notifyListeners();
    try {
      if (v2) {
        // a fresh content key for this file, sealed to the receiver's own key; the offer is signed by this phone
        final pc = s.peerCard!, me = s.id.sec!.dev;
        t..v2 = true..ck = sec.rnd(32)..np = sec.rnd(4)..cs = kV2Chunk;
        final w = await sec.sealTo(pc.x, t.ck!, ctx: 'BBFILE2|$id');
        final sig = await sec.sign(me.ed, _signedOffer(id, name, size, t.cs, w, t.np!));
        await s.send(name0, 'offer', {'id': id, 'k': kind, 'n': name, 'z': size, 'm': meta, 'v': 2, 'cs': t.cs, 'w': sec.b64(w), 'np': sec.b64(t.np!), 'sig': sec.b64(sig)});
      } else {
        await s.send(name0, 'offer', {'id': id, 'k': kind, 'n': name, 'z': size, 'm': meta});
      }
    } catch (e) {
      t..state = TState.queued..note = 'The offer did not go: $e. Will try again when ${_who(t)} links.';
      _log('Not delivered to ${_who(t)}: $e', kind: 'error', fix: 'Keep both phones near each other with Black Book open; it is sent again by itself');
      notifyListeners();
      return t;
    }
    if (t.state == TState.waiting) _watchDelivery(t);
    return t;
  }
  String get name0 => name;

  /// Wait (up to [wait]) for the other phone to confirm it has the offer. Returns the state it ended in.
  Future<TState> awaitDelivery(Transfer t, {Duration wait = const Duration(seconds: 4)}) async {
    final end = DateTime.now().add(wait);
    while (t.state == TState.waiting && DateTime.now().isBefore(end)) { await Future<void>.delayed(const Duration(milliseconds: 100)); }
    return t.state;
  }

  /// Receiver: yes. Picks up from what already arrived.
  Future<void> accept(Transfer t, {bool again = false}) async {
    final s = t.s; if (s == null || !t.incoming) return;
    var from = 0;
    if (t.kind != 'invite') { final p = await _part(t.id); from = await p.exists() ? await p.length() : 0; if (from > t.size) { await p.delete(); from = 0; } }
    if (t.v2 && t.cs > 0) from -= from % t.cs; // whole chunks only
    if (t.v2 && t.kind != 'invite') {
      final why = await roomFor(t, from);
      if (why != null) { t..state = TState.failed..note = why; notifyListeners(); await s.send(name, 'no', {'id': t.id, 'why': 'space'}); return; }
      final p = await _part(t.id);
      await t.out?.close();
      t.out = await p.open(mode: FileMode.append);
      await t.out!.truncate(from); await t.out!.setPosition(from);
    }
    t..done = from..state = (t.kind == 'invite' ? TState.done : TState.receiving);
    if (t.kind != 'invite' && t.meta['batch'] == null) { t.everAccepted = true; unawaited(_remember(id: t.id)); }
    t..startedAt = DateTime.now()..from0 = from..rate = 0.._markAt = null;
    t.tick();
    notifyListeners();
    _log('You accepted ${_what(t)} from ${_who(t)}');
    await s.send(name, 'accept', {'id': t.id, 'from': from, if (again) 'again': true});
    if (t.kind != 'invite' && from == t.size) await _finish(t);
  }

  /// Cancel is final, from either side, at any point: nothing is sent again, the other phone is told (now, or when it links), and an
  /// offer for it that turns up later is ignored. Sending the file again is a new transfer.
  Future<void> cancel(Transfer t) async {
    if (t.state == TState.done || t.state == TState.declined) return;
    t.sendGen++;
    t.ackTimer?.cancel();
    _ack.remove(t.id)?.complete();
    try { await t.out?.close(); } catch (_) {}
    t.out = null;
    if (t.incoming) { try { final p = await _part(t.id); if (await p.exists()) await p.delete(); } catch (_) {} }
    t..state = TState.declined..note = 'Cancelled'..cancelPending = !t.incoming;
    await _bury(id: t.id);
    _log('You cancelled ${_what(t)} ${t.incoming ? 'from' : 'to'} ${_who(t)}');
    var told = false;
    if (t.s != null && t.s!.state == SessionState.open) { try { await t.s!.send(name, 'cancel', {'id': t.id}); told = true; } catch (_) {} }
    if (told) t.cancelPending = false;
    notifyListeners();
  }

  /// Cancel the whole batch (every file that is not finished). A receiver's staged files are removed too.
  Future<void> cancelBatch(Batch b) async {
    b..declined = true..note = 'Cancelled';
    await _bury(batch: b.id);
    for (final t in members(b)) { await cancel(t); }
    if (b.incoming) { await discardBatch(b); }
    else { notifyListeners(); }
  }

  Future<void> decline(Transfer t) async {
    t.state = TState.declined; notifyListeners();
    unawaited(_bury(id: t.id));
    _log('You declined ${_what(t)} from ${_who(t)}');
    try { await t.s?.send(name, 'no', {'id': t.id}); } catch (_) {}
  }

  /// v2.32: read + encrypt the next chunk while the current one is on its way; at most [kV2Window] chunks unacknowledged.
  Future<void> _send2(Transfer t, int from) async {
    final s = t.s!, src = t.src!;
    final gen = ++t.sendGen; // a newer send of the same file (after a relink) takes over; this loop then stops without touching it
    t..state = TState.sending..done = from..acked = from;
    notifyListeners();
    final sw = Stopwatch()..start();
    t..startedAt = DateTime.now()..from0 = from..rate = 0.._markAt = null;
    // v2.38.4: a SHA-256 of the whole file goes in the 'done' message, so the receiver can check what it wrote
    final hsink = _DigestSink();
    final hconv = sha256.startChunkedConversion(hsink);
    final id = utf8.encode(t.id);
    Future<Uint8List> prep(int off) async {
      final b = await src.read(off, math.min(t.cs, t.size - off));
      if (b.isEmpty) throw 'read stopped at $off';
      hconv.add(b);
      final i = off ~/ t.cs;
      final ct = await sec.gcmSeal(t.ck!, _nonce(t.np!, i), b, aad: _aad(t.id, i));
      final m = Uint8List(1 + id.length + 4 + ct.length)..[0] = id.length..setRange(1, 1 + id.length, id);
      ByteData.sublistView(m).setUint32(1 + id.length, i);
      m.setRange(5 + id.length, m.length, ct);
      return m;
    }
    Future<Uint8List>? next;
    try {
      // carrying on part-way: hash what the receiver already has first
      for (var o = 0; o < from; o += t.cs) { final b = await src.read(o, math.min(t.cs, from - o)); if (b.isEmpty) throw 'read stopped at $o'; hconv.add(b); }
      next = t.done < t.size ? prep(t.done) : null;
      while (t.done < t.size) {
        if (t.sendGen != gen) { next?.ignore(); return; }
        if (s.state != SessionState.open) { t.state = TState.paused; t.note = 'Link dropped. Send again to carry on.'; _log('The link to ${_who(t)} dropped while sending ${_what(t)}. It carries on when they link again', kind: 'error'); notifyListeners(); return; }
        if (t.state != TState.sending) return;
        while (t.done - t.acked >= kV2Window * t.cs && s.state == SessionState.open && t.state == TState.sending) { await (_ack[t.id] = Completer<void>()).future.timeout(const Duration(seconds: 60)); }
        final m = await next!;
        if (t.sendGen != gen) return;
        final n = math.min(t.cs, t.size - t.done);
        next = t.done + n < t.size ? prep(t.done + n) : null;
        await s.sendBulk(name, m);
        t.done += n;
        t.tick();
        t.rate = t.done - from > 0 ? (t.done - from) / (sw.elapsedMicroseconds / 1e6) : 0;
        _progressNotify();
      }
      if (t.sendGen != gen) return;
      hconv.close();
      await s.send(name, 'done', {'id': t.id, 'z': t.size, 'h': hsink.digest.toString()});
      t.state = TState.done;
      t.rate = t.rate > 0 ? t.rate : (t.done - from) / math.max(0.001, sw.elapsedMicroseconds / 1e6);
      _log('Sent ${_what(t)} to ${_who(t)}');
    } catch (e) {
      next?.ignore();
      if (t.sendGen != gen) return;
      t..state = TState.paused..note = 'Stopped: ${e is TimeoutException ? 'no answer from ${t.peerName}' : e}. Send again to carry on.'; _log('Stopped sending ${_what(t)} to ${_who(t)}: ${t.note}', kind: 'error');
      // v2.39: a file of an Arcade batch that cannot be read tells the other phone, so the rest of the batch carries on and this file can be tried again
      if (e is! TimeoutException && t.meta['batch'] != null && s.state == SessionState.open) { try { await s.send(name, 'fail', {'id': t.id, 'why': '$e'}); } catch (_) {} }
    }
    notifyListeners();
  }
  final _ack = <String, Completer<void>>{};

  @override
  Future<void> onBulk(LinkSession s, Uint8List d) => _q = _q.then((_) => _bulk(s, d)).catchError((Object e) { hub?.trace('files: could not handle a chunk: $e'); });
  Future<void> _bulk(LinkSession s, Uint8List d) async {
    if (d.length < 6) return;
    final n = d[0];
    final id = utf8.decode(Uint8List.sublistView(d, 1, 1 + n));
    final t = transfers[id];
    if (t == null || !t.incoming || !t.v2 || t.state != TState.receiving || t.out == null || t.s != s || s.state != SessionState.open) return;
    final i = ByteData.sublistView(d).getUint32(1 + n);
    if (i * t.cs != t.done) return; // out of step: the sender re-offers and we carry on from what's written
    final p = await sec.gcmOpen(t.ck!, _nonce(t.np!, i), Uint8List.sublistView(d, 5 + n), aad: _aad(id, i)); // throws if changed
    if (t.done + p.length > t.size || (p.length != t.cs && t.done + p.length != t.size)) return;
    await t.out!.writeFrom(p);
    t.done += p.length;
    t.tick();
    if (i % 2 == 1 || t.done == t.size) { try { await s.send(name, 'ack', {'id': id, 'd': t.done}); } catch (_) {} }
    if (t.done == t.size) { notifyListeners(); } else { _progressNotify(); }
  }

  Future<void> _send(Transfer t, int from) async {
    if (t.v2 && t.src != null) return _send2(t, from);
    final s = t.s!, src = t.src;
    if (src == null) { t.state = TState.done; notifyListeners(); return; }
    t..state = TState.sending..done = from;
    notifyListeners();
    try {
      while (t.done < t.size) {
        if (s.state != SessionState.open) { t.state = TState.paused; t.note = 'Link dropped. Send again to carry on.'; _log('The link to ${_who(t)} dropped while sending ${_what(t)}. It carries on when they link again', kind: 'error'); notifyListeners(); return; }
        final b = await src.read(t.done, math.min(chunk, t.size - t.done));
        if (b.isEmpty) throw 'read stopped at ${t.done}';
        await s.send(name, 'chunk', {'id': t.id, 'o': t.done, 'd': base64Encode(b)});
        t.done += b.length;
        notifyListeners();
      }
      await s.send(name, 'done', {'id': t.id});
      t.state = TState.done;
      _log('Sent ${_what(t)} to ${_who(t)}');
    } catch (e) { t..state = TState.paused..note = 'Stopped: $e. Send again to carry on.'; _log('Stopped sending ${_what(t)} to ${_who(t)}: $e', kind: 'error'); }
    notifyListeners();
  }

  /// Where finished received backups live (inside the app's received folder, next to the .part staging files).
  Future<Directory> finalDir() async { final d = Directory('${(await partDir()).path}/done'); await d.create(recursive: true); return d; }
  static String _safeName(String n) { final x = n.split(RegExp(r'[\\/]')).last.replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001F]'), '_').trim(); return x.isEmpty ? 'received.blackbook' : x; }
  /// "name.blackbook", then "name (1).blackbook", "name (2).blackbook" … never over an existing file.
  static Future<File> uniqueIn(Directory d, String name) async {
    var f = File('${d.path}/$name');
    if (!await f.exists()) return f;
    final dot = name.lastIndexOf('.');
    final base = dot > 0 ? name.substring(0, dot) : name, ext = dot > 0 ? name.substring(dot) : '';
    for (var i = 1; i < 1000; i++) { f = File('${d.path}/$base ($i)$ext'); if (!await f.exists()) return f; }
    return File('${d.path}/$base ${DateTime.now().millisecondsSinceEpoch}$ext');
  }

  Future<void> _finish(Transfer t, {String? sha}) async {
    // v2.38.4: once. A second "done" (or a second accept) used to run this again and log a second "Received".
    if (t.finishing || t.state != TState.receiving) return;
    t.finishing = true;
    try {
      await t.out?.flush(); await t.out?.close(); t.out = null;
      final p = await _part(t.id);
      if (!await p.exists() || await p.length() != t.size) { t..state = TState.failed..note = 'Incomplete: ${await p.exists() ? _mb(await p.length()) : 'nothing'} of ${_mb(t.size)} arrived'; _log('${_what(t)} from ${_who(t)} did not arrive complete', kind: 'error'); notifyListeners(); return; }
      if (sha != null && sha.isNotEmpty) {
        t..verifying = true..note = 'Checking the file…';
        notifyListeners();
        final got = await sha256OfFile(p);
        t..verifying = false..note = '';
        if (got != sha) {
          try { await p.delete(); } catch (_) {}
          t..state = TState.failed..note = 'The file did not arrive intact (its checksum differs from the sender\'s). It was not kept. Send it again.';
          _log('${_what(t)} from ${_who(t)} failed the checksum check and was removed', kind: 'error', fix: 'Send it again. If it keeps failing, keep both phones close and Black Book open');
          notifyListeners();
          return;
        }
      }
      _log('Received ${_what(t)} from ${_who(t)}${sha != null ? ' (size and checksum match)' : ''}');
      if (t.kind == 'file' && t.meta['batch'] is String && t.meta['arcade'] == true) {
        // v2.39: an Arcade transfer file waits in the app until the person taps Merge into Arcade
        final dir = await stagingDir('${t.meta['batch']}');
        final target = File('${dir.path}/${((t.meta['bi'] as num?) ?? 0).toInt()}.f');
        if (await target.exists()) await target.delete();
        await p.rename(target.path);
        t..savedAt = target.path..state = TState.done;
      } else if (t.kind == 'file' && (t.meta['bb'] == 'bundle' || (isBlackbookName(t.name) && t.dest == null))) {
        // v2.38.4: give it its real name and extension (it stayed `<id>.part` in an app-only folder, which nothing can open)
        final dir = await finalDir();
        final target = await uniqueIn(dir, _safeName(t.name));
        await p.rename(target.path);
        t..savedAt = target.path..finalPath = target.path..state = TState.done;
        try { await bundleHook?.call(t, target); } catch (e) { t.note = '$e'; }
      } else if (t.kind == 'file') {
        if (t.meta['preset'] != null && presetHook != null && t.size <= 256 * 1024) {
          try { await presetHook!(t.name, utf8.decode(await p.readAsBytes()), t.meta); } catch (_) {}
        }
        try { t.savedAt = saveHook != null ? await saveHook!(p, t.name) : await _saveTo(p, t); t.state = TState.done; } catch (e) { t..state = TState.failed..note = '$e'; }
      } else {
        t.state = TState.done; // a save waits for the user to pick the game it goes on
      }
      notifyListeners();
    } catch (e) {
      t..verifying = false..state = TState.failed..note = 'Could not finish: $e';
      _log('Could not finish ${_what(t)} from ${_who(t)}: $e', kind: 'error');
      notifyListeners();
    } finally {
      t.finishing = false;
      if (t.state != TState.receiving && t.meta['batch'] == null) unawaited(_remember(id: t.id, forget: true)); // finished: a later send of the same file is a new question
      final b = batchOf(t);
      if (b != null) unawaited(pump(b));
    }
  }

  /// Where the files of a received batch wait for the merge.
  Future<Directory> stagingDir(String batch) async {
    final d = Directory('${(await partDir()).path}/arcade/${batch.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}');
    await d.create(recursive: true);
    return d;
  }

  // ───── v2.39 batches ─────
  /// Receiver: yes to the whole batch. Checks there is room for all of it, then takes the files one after another.
  Future<void> acceptBatch(Batch b) async {
    if (!b.incoming) return;
    // already said yes (a second tap, a screen that was rebuilt, an old prompt): nothing is sent again, the files just carry on
    if (b.accepted) { unawaited(pump(b)); return; }
    final free = await freeBytes((await partDir()).path);
    // a console game is copied into the BlackBook folder when merged: room for the biggest one twice over while it moves
    final biggest = members(b).where((t) => t.meta['role'] == 'ext').fold<int>(0, (a, t) => t.size > a ? t.size : a);
    final need = b.bytes + biggest + _margin;
    if (free >= 0 && need > free) {
      b..declined = true..note = 'Not enough space on this phone: needs ${_mb(need)}, ${_mb(free)} free';
      for (final t in members(b)) { if (t.state == TState.offered) { t..state = TState.failed..note = b.note; try { await t.s?.send(name, 'no', {'id': t.id, 'why': 'space'}); } catch (_) {} } }
      _log('Could not take ${b.name} from ${b.peerName}: ${b.note}', kind: 'error');
      notifyListeners();
      return;
    }
    b.accepted = true;
    unawaited(_remember(batch: b.id));
    try { await members(b).firstOrNull?.s?.send(name, 'bacc', {'batch': b.id}); } catch (_) {}
    _log('You accepted ${b.name} from ${b.peerName}: ${b.total} files');
    notifyListeners();
    await pump(b);
  }

  Future<void> declineBatch(Batch b) async {
    b..declined = true..note = 'Declined';
    unawaited(_bury(batch: b.id));
    for (final t in members(b)) { if (t.state == TState.offered) { await decline(t); } }
    _log('You declined ${b.name} from ${b.peerName}');
    notifyListeners();
  }

  /// One file at a time: when none is arriving, take the next one that was offered.
  Future<void> pump(Batch b) async {
    if (!b.accepted || b.declined || b.pumping) return;
    b.pumping = true;
    try {
      final ms = members(b);
      if (ms.any((t) => t.state == TState.receiving && t.s?.state == SessionState.open)) return;
      final next = ms.where((t) => t.state == TState.offered && t.s?.state == SessionState.open).firstOrNull;
      if (next != null) await accept(next);
    } finally { b.pumping = false; }
  }

  /// Receiver: try a file that did not arrive intact again, without touching the rest of the batch.
  Future<void> retryFile(Transfer t) async {
    final b = batchOf(t);
    if (b == null || !t.incoming) return;
    try { final p = await _part(t.id); if (await p.exists()) await p.delete(); } catch (_) {}
    t..state = TState.offered..note = ''..done = 0;
    notifyListeners();
    if (t.s != null && t.s!.state == SessionState.open) { await accept(t, again: true); } else { _log('${_who(t)} is not linked: ${_what(t)} is tried again when they link'); }
  }

  /// Sender: a file that was given up (the other phone did not link within the hour) goes again, the others carry on.
  Future<void> retrySend(Transfer t, LinkSession s) async {
    transfers.remove(t.id);
    await offer(s, kind: t.kind, name: t.name, src: t.src, meta: t.meta);
  }

  /// Delete what a received batch left behind (after the merge, or when the person drops it).
  Future<void> discardBatch(Batch b) async {
    try { final d = await stagingDir(b.id); if (await d.exists()) await d.delete(recursive: true); } catch (_) {}
    for (final t in members(b)) { transfers.remove(t.id); }
    batches.remove('${b.incoming ? 'in' : 'out'}:${b.id}');
    if (b.incoming) unawaited(_remember(batch: b.id, forget: true));
    notifyListeners();
  }

  /// Backups received from the team and kept in the app (newest first), plus older files left in the staging folder
  /// by v2.38.3 (a received backup used to stay `<id>.part`). Nothing here is opened by itself.
  Future<List<ReceivedFile>> receivedFiles() async {
    final out = <ReceivedFile>[];
    try {
      final base = await partDir();
      if (!await base.exists()) return out;
      final active = {for (final t in transfers.values) if (t.incoming && (t.active || t.state == TState.paused || t.state == TState.offered)) t.id};
      final done = Directory('${base.path}/done');
      if (await done.exists()) {
        await for (final e in done.list()) { if (e is File && isBlackbookName(e.path)) { final st = await e.stat(); out.add(ReceivedFile(e, e.path.split('/').last, st.size, st.modified, false)); } }
      }
      await for (final e in base.list()) {
        if (e is File && e.path.endsWith('.part')) {
          final id = e.path.split('/').last.replaceAll('.part', '');
          if (active.contains(id)) continue;
          final tr = transfers[id];
          if (tr != null && tr.state != TState.done) continue; // a transfer that can still carry on
          final st = await e.stat();
          if (!await looksLikeBackupFile(e)) continue;
          out.add(ReceivedFile(e, 'Received backup (${id.substring(0, math.min(5, id.length))}…)', st.size, st.modified, true));
        }
      }
    } catch (e) { hub?.trace('files: could not list received files: $e'); }
    out.sort((a, b) => b.modified.compareTo(a.modified));
    return out;
  }

  /// Old half-finished staging files that no transfer can carry on (a week old) are removed.
  Future<void> cleanStale({Duration age = const Duration(days: 7)}) async {
    try {
      final base = await partDir();
      if (!await base.exists()) return;
      final keep = {for (final t in transfers.values) if (t.incoming && t.state != TState.done && t.state != TState.declined && t.state != TState.failed) t.id};
      await for (final e in base.list()) {
        if (e is! File || !e.path.endsWith('.part')) continue;
        final id = e.path.split('/').last.replaceAll('.part', '');
        if (keep.contains(id)) continue;
        final st = await e.stat();
        if (DateTime.now().difference(st.modified) < age) continue;
        if (await looksLikeBackupFile(e)) continue; // a received backup is never deleted by itself: the user decides
        try { await e.delete(); } catch (_) {}
      }
    } catch (_) {}
  }

  static Future<String> _saveTo(File p, Transfer t) async {
    final d = t.dest;
    if (d == null) throw 'No folder chosen';
    final name = t.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    await ExtHost.ch.invokeMethod('place', {'tree': d.tree, 'path': d.path, 'name': name, 'src': p.path});
    await p.delete();
    return '${d.label}/$name';
  }

  @override
  Future<void> onOpen(LinkSession s) async { await _resendTo(s); }

  Future<void> _q = Future.value();
  /// Messages are handled one at a time, so chunks are written in order.
  @override
  Future<void> onMessage(LinkSession s, LinkMessage m) => _q = _q.then((_) => _handle(s, m)).catchError((Object e) {
        hub?.trace('files: could not handle ${m.type}: $e');
        if (m.type == 'offer') _log('An offer from ${s.peerName.isEmpty ? 'a team mate' : s.peerName} could not be read: $e', kind: 'error', fix: 'Update Black Book to 2.38.3 on both phones');
      });

  Future<void> _handle(LinkSession s, LinkMessage m) async {
    final id = '${m.body['id']}';
    var t = transfers[id];
    switch (m.type) {
      case 'offer':
        final kind = '${m.body['k']}', n = '${m.body['n']}', z = (m.body['z'] as num? ?? 0).toInt();
        final who = s.peerName.isEmpty ? 'a team mate' : s.peerName;
        if (!const {'file', 'save', 'invite'}.contains(kind)) { _log('$who offered something this version cannot take ("$kind")', kind: 'error', fix: 'Update Black Book to 2.38.3 on both phones'); return; }
        // v2.39.2: refused or cancelled here before (this offer is a re-send from the other phone's retry queue): never asked about again.
        // The other phone is told quietly so it drops the offer from its queue.
        final obid = (m.body['m'] is Map ? (m.body['m'] as Map)['batch'] : null);
        if (await isDead(id: id, batch: obid is String ? obid : null) || (t != null && t.incoming && t.state == TState.declined)) {
          try { await s.send(name, 'no', {'id': id, 'why': 'dead'}); } catch (_) {}
          return;
        }
        final v2 = m.body['v'] == 2;
        if (v2 != (s.v2 && s.peerCard != null && s.id.sec != null)) {
          _log('An offer from $who was dropped: the link is not the secured kind it needs', kind: 'error', fix: 'Turn Team Link off and on on both phones, then send again');
          await s.send(name, 'no', {'id': id, 'why': 'blocked'});
          return;
        }
        final bad = kind == 'save' ? saveProblem(n, z) : (z > kFileMax && !v2 ? 'too big' : null);
        if (bad != null || z < 0) { _log('Refused ${kind == 'save' ? 'the save' : 'a file'} "$n" from $who: ${bad ?? 'bad size'}', kind: 'error'); await s.send(name, 'no', {'id': id, 'why': 'blocked'}); return; }
        if (t != null && t.state == TState.done) { await s.send(name, 'accept', {'id': id, 'from': t.size}); return; }
        // the same offer again on a link that is already carrying it: just confirm it, never reset it
        if (t != null && t.incoming && (t.state == TState.receiving || t.state == TState.offered) && t.s != null && t.s!.state == SessionState.open && identical(t.s, s)) {
          try { await s.send(name, 'got', {'id': id}); } catch (_) {}
          return;
        }
        Uint8List? ck, np; var cs = 0;
        if (v2) {
          // signed by the sender's own key, content key sealed to this phone only
          final w = sec.unb64('${m.body['w']}'), sig = sec.unb64('${m.body['sig']}');
          np = sec.unb64('${m.body['np']}'); cs = (m.body['cs'] as num? ?? 0).toInt();
          final pc = s.peerCard!;
          if (np.length != 4 || cs < 4096 || cs > 4 << 20 || !await sec.verify(pc.ed, _signedOffer(id, n, z, cs, w, np), sig)) {
            _log('An offer from $who did not check out (bad signature) and was refused', kind: 'error');
            await s.send(name, 'no', {'id': id, 'why': 'blocked'});
            return;
          }
          ck = await sec.openFrom(s.id.sec!.dev.x, w, ctx: 'BBFILE2|$id');
        }
        if (t != null && t.incoming) {
          // re-offered after a drop: same transfer carries on
          await t.out?.close(); t.out = null;
          t..s = s..v2 = v2..ck = ck..np = np..cs = cs..state = TState.offered..note = '';
        } else {
        t = transfers[id] = Transfer(id: id, kind: kind, name: n.split(RegExp(r'[\\/]')).last, size: z, meta: Map<String, dynamic>.from(m.body['m'] as Map? ?? {}), incoming: true, peerId: s.peerId, peerName: s.peerName, state: TState.offered, s: s)
          ..v2 = v2..ck = ck..np = np..cs = cs;
        }
        // v2.38.3: tell the sender it arrived (it shows "Delivered"), write it in the activity log, then ask the user
        try { await s.send(name, 'got', {'id': id}); } catch (_) {}
        // v2.39: a file of a batch (Arcade transfer): one prompt for the whole batch, the files then come one at a time
        final bid = t.meta['batch'];
        if (bid is String && bid.isNotEmpty && kind == 'file') {
          final b = batches.putIfAbsent('in:$bid', () => Batch(bid, '${t!.meta['bname'] ?? 'Arcade transfer'}', (t.meta['bn'] as num?)?.toInt() ?? 1, (t.meta['bz'] as num?)?.toInt() ?? z, true, s.peerId, s.peerName));
          if (b.declined) { await decline(t); return; }
          if (!b.accepted && await wasAccepted(batch: bid)) { b..accepted = true..prompted = true; } // said yes before, then the app restarted
          if (b.accepted) { unawaited(pump(b)); return; }
          notifyListeners();
          if (!b.prompted) { b.prompted = true; _log('${_who(t)} wants to send you ${b.name}: ${b.total} files (${_mb(b.bytes)}). Tap Accept', fix: 'Open Black Book and tap Accept'); try { onIncomingOffer?.call(t); } catch (_) {} }
          return;
        }
        // a transfer that stopped part-way and was accepted before carries on by itself
        if (kind != 'invite' && (t.everAccepted || await wasAccepted(id: id) || await (await _part(id)).exists())) { _log('Carrying on with ${_what(t)} from ${_who(t)}'); await accept(t); }
        else {
          _log('${_who(t)} wants to send you ${_what(t)}${z > 0 ? ' (${_mb(z)})' : ''}. Tap Accept', fix: 'Open Black Book and tap Accept (Team › Team Link, or the prompt)');
          notifyListeners();
          if (!t.prompted) { t.prompted = true; try { onIncomingOffer?.call(t); } catch (_) {} }
        }
      case 'bacc':
        // the other phone accepted the whole batch: the files now go one after another, so the 1-hour wait for an answer restarts
        final ob = batches['out:${m.body['batch']}'];
        if (ob != null) { ob.accepted = true; for (final x in members(ob)) { x.offeredAt = DateTime.now(); } notifyListeners(); }
      case 'got':
        if (t == null || t.incoming) return;
        t.ackTimer?.cancel();
        if (t.state == TState.waiting || t.state == TState.queued) {
          t..state = TState.delivered..note = '';
          _log('${_who(t)} has the offer for ${_what(t)}. Waiting for them to accept');
          notifyListeners();
        }
      case 'accept':
        if (t == null || t.incoming) return;
        t.ackTimer?.cancel();
        // v2.38.4: a repeated accept (finished already, or already sending on this link) changes nothing and logs nothing
        if (t.state == TState.declined) { try { await s.send(name, 'cancel', {'id': id}); } catch (_) {} return; } // cancelled here: a late accept starts nothing
        if ((t.state == TState.done && m.body['again'] != true) || (t.state == TState.sending && identical(t.s, s))) return;
        t.s = s;
        _log('${_who(t)} accepted ${_what(t)}${t.kind == 'invite' ? '' : '. Sending'}');
        if (t.kind == 'invite') { t.state = TState.done; notifyListeners(); return; }
        unawaited(_send(t, (m.body['from'] as num? ?? 0).toInt()));
      case 'no':
        if (t == null) return;
        if (m.body['why'] == 'space') { t..state = TState.failed..note = '${t.peerName} hasn\'t enough free space'; notifyListeners(); return; }
        t.ackTimer?.cancel();
        if (m.body['why'] == 'dead') { t.sendGen++; t..state = TState.declined..note = '${t.peerName} said no earlier'; notifyListeners(); return; }
        t.state = m.body['why'] == 'blocked' ? TState.blocked : TState.declined; notifyListeners();
        _log(m.body['why'] == 'blocked' ? '${_who(t)} refused ${_what(t)} (not allowed)' : '${_who(t)} declined ${_what(t)}', kind: 'transfer');
      case 'cancel':
        // the other phone cancelled: final. Stop, drop what arrived, remember it so a re-offer is ignored.
        unawaited(_bury(id: id));
        if (t == null || t.state == TState.done || t.state == TState.declined) return;
        t.sendGen++; t.ackTimer?.cancel(); _ack.remove(t.id)?.complete();
        try { await t.out?.close(); } catch (_) {}
        t.out = null;
        if (t.incoming) { try { final p = await _part(t.id); if (await p.exists()) await p.delete(); } catch (_) {} }
        t..state = TState.declined..note = 'Cancelled by ${_who(t)}';
        _log('${_who(t)} cancelled ${_what(t)}');
        notifyListeners();
      case 'fail':
        // the sender could not read this file of a batch: mark it, take the next one, let the person retry it later
        if (t == null || !t.incoming || t.state == TState.done) return;
        t..state = TState.failed..note = 'The other phone could not read this file';
        try { final p = await _part(t.id); if (await p.exists()) await p.delete(); } catch (_) {}
        _log('${_who(t)} could not read ${_what(t)}: ${m.body['why']}', kind: 'error');
        notifyListeners();
        final fb = batchOf(t);
        if (fb != null) { unawaited(pump(fb)); }
      case 'ack':
        if (t == null || t.incoming) return;
        t.acked = math.max(t.acked, (m.body['d'] as num? ?? 0).toInt());
        _ack.remove(t.id)?.complete();
      case 'chunk':
        if (t == null || !t.incoming || t.state != TState.receiving || t.v2) return;
        final p = await _part(id);
        final have = await p.exists() ? await p.length() : 0;
        if ((m.body['o'] as num).toInt() != have) return; // out of step: the sender re-offers and we carry on from `have`
        final b = base64Decode('${m.body['d']}');
        if (have + b.length > t.size) return;
        await p.writeAsBytes(b, mode: FileMode.append, flush: false);
        t.done = have + b.length;
        notifyListeners();
      case 'done':
        if (t == null || !t.incoming) return;
        await _finish(t, sha: m.body['h'] is String ? m.body['h'] as String : null);
    }
  }

  /// Put a received save on one of this phone's games. The current save is copied to saves/backup first.
  Future<String> applySave(Transfer t, Rom r, {EmuStore? store}) async {
    final st = store ?? EmuStore.i;
    if (t.kind != 'save' || t.state != TState.done) throw 'Not a finished save';
    final p = await _part(t.id);
    final e = extOf(t.name);
    final slot = RegExp(r'^st([1-3])$').firstMatch(e)?.group(1);
    final dest = File(slot != null ? await st.statePath(r, int.parse(slot)) : await st.sramPath(r));
    String backup = '';
    if (await dest.exists()) {
      final bd = await st.dir('saves/backup');
      backup = '${bd.path}/${r.id}.${DateTime.now().millisecondsSinceEpoch}.${dest.path.split('.').last}';
      await dest.copy(backup);
    }
    await p.copy(dest.path);
    await p.delete();
    t.note = 'Applied to ${r.name}';
    notifyListeners();
    return backup;
  }

  /// Invite to a tournament or game night (no file).
  Future<Transfer> invite(LinkSession s, {required String what, required String title, String tid = '', int at = 0}) =>
      offer(s, kind: 'invite', name: title, meta: {'what': what, 't': tid, 'at': at});
}

String _mb(int b) => b >= 1 << 20 ? '${(b / (1 << 20)).toStringAsFixed(1)} MB' : '${(b / 1024).ceil()} KB';

/// The app wires this to open a received .blackbook in the import preview.
Future<void> Function(BuildContext c, Transfer t)? openBundleHook;

/// Pick a linked crew mate (null = none linked).
Future<LinkSession?> pickLinked(BuildContext c) async {
  if (!await needCrewLink(c, 'This') || !c.mounted) return null;
  final l = FileShare.i.linked;
  if (l.isEmpty) { snack(c, 'Team Link is on and looking for your team. Link with your team mate (Team › Team Link), then try again.'); return null; }
  if (l.length == 1) return l.first;
  return showPanel<LinkSession>(context: c, title: 'Send to', builder: (d) => ListView(shrinkWrap: true, children: [for (final s in l) ListTile(leading: const Icon(Icons.person), title: Text(s.peerName), onTap: () => Navigator.pop(d, s))]));
}

/// Crew Link → Send file: any file you pick, to one linked crew mate.
Future<void> sendFile(BuildContext c) async {
  final s = await pickLinked(c);
  if (s == null || !c.mounted) return;
  final r = await ExtHost.pick();
  if (r == null || !c.mounted) return;
  final size = (r['size'] as num?)?.toInt() ?? -1;
  if (size < 0) { snack(c, 'Couldn\'t read that file\'s size'); return; }
  try { await FileShare.i.offer(s, kind: 'file', name: '${r['name']}', src: UriSource('${r['uri']}', size)); if (c.mounted) snack(c, 'Waiting for ${s.peerName} to accept'); }
  catch (e) { if (c.mounted) snack(c, '$e'); }
}

/// Game ⋮ → Send save: the battery save or a save state slot of that game.
Future<void> sendSave(BuildContext c, Rom r) async {
  final st = EmuStore.i;
  final opts = <(String, File)>[];
  final sr = File(await st.sramPath(r)); if (await sr.exists()) opts.add(('Save file', sr));
  for (var i = 1; i <= 3; i++) { final f = File(await st.statePath(r, i)); if (await f.exists()) opts.add(('Save state $i', f)); }
  if (!c.mounted) return;
  if (opts.isEmpty) { snack(c, 'No saves for ${r.name} yet'); return; }
  final pick = opts.length == 1 ? opts.first : await showPanel<(String, File)>(context: c, title: 'Send which save?', builder: (d) => ListView(shrinkWrap: true, children: [for (final o in opts) ListTile(title: Text(o.$1), subtitle: Text(_mb(o.$2.lengthSync())), onTap: () => Navigator.pop(d, o))]));
  if (pick == null || !c.mounted) return;
  final ext = pick.$2.path.split('.').last;
  final p = saveProblem('${r.name}.$ext', pick.$2.lengthSync());
  if (p != null) { snack(c, p); return; }
  // v2.33: the one Send to crew panel; the receiver's own save is backed up before it's applied
  await sendToCrew(c, CrewPayload(kind: 'save', name: '${r.name}.$ext', detail: 'Game save · ${pick.$1}', src: PathSource(pick.$2), meta: {'sys': r.system, 'title': r.name}));
}

/// Incoming offers and transfers with progress. Shown in Crew Link and Arcade; hides when there's nothing.
class TransfersCard extends StatelessWidget {
  final bool all;
  const TransfersCard({super.key, this.all = true});
  @override
  Widget build(BuildContext c) => ListenableBuilder(listenable: FileShare.i, builder: (_, _) {
        final l = FileShare.i.transfers.values.where((t) => (all || t.incoming) && t.meta['batch'] == null).toList().reversed.toList();
        final bs = FileShare.i.batches.values.where((b) => all || b.incoming).toList().reversed.toList();
        if (l.isEmpty && bs.isEmpty) return const SizedBox.shrink();
        final t = Theme.of(c).textTheme;
        return Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s), child: Material(
            key: const Key('transfers'), color: Theme.of(c).colorScheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(Radii.l),
            child: Padding(padding: const EdgeInsets.all(Space.m), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('FILES', style: AppText.section),
              for (final b in bs) BatchRow(b),
              for (final x in l.take(6)) Padding(padding: const EdgeInsets.only(top: Space.s), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(x.kind == 'save' ? Icons.save_outlined : x.kind == 'invite' ? Icons.event : Icons.insert_drive_file_outlined, size: 20),
                  const SizedBox(width: Space.s),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(x.kind == 'invite' ? '${x.incoming ? '${x.peerName} invites you' : 'Invite to ${x.peerName}'}: ${x.name}' : x.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(_status(x), style: t.bodySmall),
                  ])),
                  if (x.incoming && x.state == TState.offered) ...[
                    TextButton(key: Key('decline_${x.id}'), onPressed: () => FileShare.i.decline(x), child: const Text('No')),
                    TextButton(key: Key('accept_${x.id}'), onPressed: () => acceptTransfer(c, x), child: const Text('Accept')),
                  ],
                  if (x.incoming && x.kind == 'save' && x.state == TState.done && x.note.isEmpty) TextButton(key: Key('apply_${x.id}'), onPressed: () => applySavePanel(c, x), child: const Text('Use save')),
                  // v2.38.4: a received backup: one tap to restore from it (the preview, PIN prompt and checks of Restore)
                  if (isReceivedBackup(x)) TextButton(key: Key('open_${x.id}'), onPressed: () => showTransferProgress(c, x), child: const Text('Restore')),
                  if (x.incoming && (x.state == TState.receiving || x.state == TState.paused)) TextButton(key: Key('watch_${x.id}'), onPressed: () => showTransferProgress(c, x), child: const Text('Progress')),
                  // v2.39.2: Cancel is final (from either side) and the other phone is told
                  if (x.kind != 'invite' && const {TState.waiting, TState.delivered, TState.queued, TState.sending, TState.receiving, TState.paused}.contains(x.state)) IconButton(key: Key('cancel_${x.id}'), tooltip: 'Cancel', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close, size: 20), onPressed: () => FileShare.i.cancel(x)),
                ]),
                if (x.active || x.state == TState.paused) Padding(padding: const EdgeInsets.only(top: 4), child: LinearProgressIndicator(key: Key('progress_${x.id}'), value: x.progress, minHeight: 4, borderRadius: BorderRadius.circular(2))),
              ])),
            ]))));
      });

  @visibleForTesting
  static String statusText(Transfer x) => _status(x);
  static String _status(Transfer x) {
    final sz = x.size > 0 ? ' · ${_mb(x.size)}' : '';
    return switch (x.state) {
      TState.offered => x.kind == 'invite' ? 'Tap Accept to say you\'re in' : '${x.peerName} wants to send this$sz${x.kind == 'save' ? ' (a game save)' : ''}',
      TState.waiting => x.note.isNotEmpty ? x.note : 'Sent the offer to ${x.peerName}$sz. Waiting for it to arrive',
      TState.delivered => 'Delivered. Waiting for ${x.peerName} to accept$sz',
      TState.queued => x.note.isNotEmpty ? x.note : 'Not delivered yet. Will send when ${x.peerName} links',
      TState.sending || TState.receiving => x.verifying ? 'Checking the file…' : progressLine(x),
      TState.paused => x.note.isEmpty ? 'Paused' : x.note,
      TState.done => x.note.isNotEmpty ? x.note : x.finalPath != null ? 'Received and kept in Black Book. Tap Restore to use it' : x.savedAt != null ? 'Saved to ${x.savedAt}' : x.kind == 'save' && x.incoming ? 'Received. Tap Use save to pick the game' : x.kind == 'invite' ? (x.incoming ? 'Accepted' : '${x.peerName} accepted') : 'Sent',
      TState.declined => x.incoming ? 'Declined' : '${x.peerName} said no',
      TState.blocked => 'Not allowed: only save files and save states can be shared as saves',
      TState.failed => 'Didn\'t arrive${x.note.isEmpty ? '' : ': ${x.note}'}',
    };
  }
}

/// Pick which of your games the received save goes on (same console, best title match first).
Future<void> applySavePanel(BuildContext c, Transfer t, {List<Rom>? roms}) async {
  final sys = '${t.meta['sys']}', title = '${t.meta['title']}'.toLowerCase();
  final l = [for (final r in roms ?? EmuStore.i.roms) if (r.system == sys && r.partOf == null) r]..sort((a, b) => (b.name.toLowerCase() == title ? 1 : 0) - (a.name.toLowerCase() == title ? 1 : 0));
  final r = await showPanel<Rom>(context: c, title: 'Use save on which game?', builder: (d) => ListView(key: const Key('apply_save'), shrinkWrap: true, children: [
        Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xs), child: Text('From ${t.peerName}: ${t.meta['title']}. Your current save is backed up first.', style: Theme.of(d).textTheme.bodySmall)),
        if (l.isEmpty) ListTile(title: Text('No ${systemById(sys)?.short ?? sys} games on this phone. Add the game first.')),
        for (final x in l) ListTile(key: Key('apply_${x.id}'), leading: const Icon(Icons.videogame_asset), title: Text(x.name), onTap: () => Navigator.pop(d, x)),
      ]));
  if (r == null || !c.mounted) return;
  try { await FileShare.i.applySave(t, r); if (c.mounted) snack(c, 'Save applied to ${r.name}. The old one is backed up.'); } catch (e) { if (c.mounted) snack(c, '$e'); }
}

// ───── v2.29.4: the receiver picks where a file goes ─────
const _kRecv = 'bb_recv_v2294';
Future<({String tree, String path, String label})?> lastReceiveDest() async {
  try { final j = jsonDecode((await SharedPreferences.getInstance()).getString(_kRecv) ?? 'null'); if (j is Map) return (tree: '${j['t']}', path: '${j['p']}', label: '${j['l']}'); } catch (_) {}
  return null;
}
Future<void> rememberReceiveDest(({String tree, String path, String label}) d) async {
  try { await (await SharedPreferences.getInstance()).setString(_kRecv, jsonEncode({'t': d.tree, 'p': d.path, 'l': d.label})); } catch (_) {}
}
/// Default: the last folder chosen, else BlackBook/Received (if the BlackBook folder is set up).
Future<({String tree, String path, String label})?> defaultReceiveDest() async {
  final g = GameFolders.i;
  return await lastReceiveDest() ?? (g.ready ? (tree: g.tree, path: g.rel(kReceivedDir), label: 'BlackBook/$kReceivedDir') : null);
}

/// Accept panel for a file: where to save it, with Choose folder. Remembers the choice.
Future<void> receivePanel(BuildContext c, Transfer t, {({String tree, String path, String label})? demoDest}) async {
  var dest = demoDest ?? await defaultReceiveDest();
  if (!c.mounted) return;
  final g = GameFolders.i;
  final ok = await showPanel<bool>(context: c, title: 'Save ${t.name}?', builder: (d) => StatefulBuilder(builder: (d, ss) => ListView(key: const Key('receive_panel'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        Text('From ${t.peerName} · ${_mb(t.size)}', style: Theme.of(d).textTheme.bodySmall),
        const SizedBox(height: Space.s),
        Text('Save to', style: Theme.of(d).textTheme.titleSmall),
        if (g.ready) ListTile(key: const Key('recv_default'), contentPadding: EdgeInsets.zero, leading: Icon(dest?.label == 'BlackBook/$kReceivedDir' ? Icons.check_circle : Icons.circle_outlined, color: dest?.label == 'BlackBook/$kReceivedDir' ? AppColors.accent : null), title: const Text('BlackBook/Received'), onTap: () => ss(() => dest = (tree: g.tree, path: g.rel(kReceivedDir), label: 'BlackBook/$kReceivedDir'))),
        if (dest != null && dest!.label != 'BlackBook/$kReceivedDir') ListTile(key: const Key('recv_last'), contentPadding: EdgeInsets.zero, leading: const Icon(Icons.check_circle, color: AppColors.accent), title: Text(dest!.label), subtitle: const Text('Folder you chose')),
        ListTile(key: const Key('recv_choose'), contentPadding: EdgeInsets.zero, leading: const Icon(Icons.folder_open), title: const Text('Choose folder'), onTap: () async {
          final tr = await ExtHost.ch.invokeMethod<String>('tree', {'hint': ''});
          if (tr != null) ss(() => dest = (tree: tr, path: '', label: treePath(tr).replaceFirst('/storage/emulated/0', 'Internal storage')));
        }),
        if (dest == null) Text('Choose a folder to save it in.', style: Theme.of(d).textTheme.bodySmall),
        const SizedBox(height: Space.s),
        Row(children: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('No thanks')),
          const Spacer(),
          FilledButton(key: const Key('recv_accept'), onPressed: dest == null ? null : () => Navigator.pop(d, true), child: const Text('Accept')),
        ]),
      ])));
  if (demoDest != null) return;
  if (ok == false) { await FileShare.i.decline(t); return; }
  if (ok != true || dest == null) return;
  t.dest = dest;
  await rememberReceiveDest(dest!);
  await FileShare.i.accept(t);
}
