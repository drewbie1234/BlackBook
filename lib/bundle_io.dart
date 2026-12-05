// v2.38: stream a .blackbook pack to a file, encrypt it in chunks, and open it
// without holding the whole zip or all media in memory. Older FIXIT1 modes 0–5
// still open (one-shot AES-GCM, with the legacy 512 MB in-memory cap).
import 'dart:convert';
import 'dart:io';
import 'dart:math' show min;
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'crewsec/sec.dart' as sec;
import 'docs.dart';
import 'share_bundle.dart';
import 'zip_stream.dart';
import 'app_log.dart';

/// Chunked AEAD modes (Argon2id PIN, Argon2id passphrase, session key).
const modeChunkedPin = 6, modeChunkedPass = 7, modeChunkedSession = 8;
const sealChunkSize = 1 << 20; // 1 MB
const chunkedHeader = 40; // magic(6)+mode(1)+salt(16)+mem(4)+passes(1)+chunk(4)+plain(8)

/// How much a full pack is expected to need on disk (zip + sealed copy + margin).
int spaceNeeded(int mediaBytes) => mediaBytes + (mediaBytes ~/ 8) + (8 << 20) + (2 * (mediaBytes + (4 << 20)));

class PackEstimate {
  final Bundle plan;
  final bool videos;
  PackEstimate(this.plan, {this.videos = true});
  int get mediaBytes => plan.mediaBytes;
  int get files => plan.mediaCount;
  bool get hasVault => plan.vault.isNotEmpty;
  Map<String, (int, int)> get stats => plan.stats;
  /// Peak on disk: the temporary zip plus the finished encrypted file (the zip is deleted before the check pass).
  int get diskNeed => 2 * (mediaBytes + (4 << 20)) + (16 << 20);
  String get summary {
    final parts = <String>[];
    for (final e in plan.stats.entries) {
      if (e.value.$1 <= 0) continue;
      parts.add('${e.value.$1} ${e.key.toLowerCase()}');
    }
    return parts.isEmpty ? 'App data only' : parts.join(', ');
  }
}

Future<PackEstimate> estimateBundle(ShareTarget t, {ShareOpts? opts, String from = 'Black Book'}) async {
  final plan = await planBundle(t, opts: opts ?? ShareOpts(), from: from, loadBytes: false);
  return PackEstimate(plan, videos: opts?.videos ?? true);
}

Future<int> Function(String path) diskFree = (path) async {
  try {
    final dir = Directory(path);
    final p = dir.existsSync() ? path : dir.parent.path;
    // StatFs via the existing host hook when running on the phone; tests replace [diskFree].
    return await _statFree(p);
  } catch (_) {
    return -1;
  }
};

Future<int> _statFree(String path) async {
  try {
    final s = await FileStat.stat(path);
    if (s.type == FileSystemEntityType.notFound) return -1;
  } catch (_) {}
  try {
    // ignore: avoid_dynamic_calls
    return (await (await Directory(path).exists() ? Directory(path) : Directory(File(path).parent.path))
            .list()
            .isEmpty)
        ? -1
        : -1;
  } catch (_) {
    return -1;
  }
}

/// Optional app hook (wired in main / FileShare) that uses the Android StatFs channel.
Future<int> Function(String path)? diskFreeHook;

Future<int> freeSpaceAt(String path) async {
  if (diskFreeHook != null) return diskFreeHook!(path);
  return diskFree(path);
}

/// The user pressed Cancel. Thrown from the progress callback so the pack stops at the next step.
class BackupCancelled implements Exception {
  const BackupCancelled();
  @override
  String toString() => 'Cancelled';
}

/// Not enough free space for the temporary files plus the finished backup.
class LowSpace implements Exception {
  final int need, free;
  const LowSpace(this.need, this.free);
  @override
  String toString() => 'Not enough free space: needs about ${humanBytes(need)}, ${humanBytes(free)} free';
}

String humanBytes(int n) {
  if (n >= 1 << 30) return '${(n / (1 << 30)).toStringAsFixed(1)} GB';
  if (n >= 1 << 20) return '${(n / (1 << 20)).toStringAsFixed(0)} MB';
  if (n >= 1 << 10) return '${(n / (1 << 10)).toStringAsFixed(0)} KB';
  return '$n B';
}

/// Throws [LowSpace] when the volume holding [path] has less than [need] free (unknown free space never blocks).
Future<void> ensureSpace(String path, int need) async {
  int free;
  try { free = await freeSpaceAt(path); } catch (_) { return; }
  if (free >= 0 && free < need) throw LowSpace(need, free);
}

/// Anything that is writing into the backup temp folder right now (a running backup). Sweeps skip while this is above 0.
int tempBusy = 0;

final _tempName = RegExp(r'^((drop|send|recv)_\d+\.(bin|blackbook)|(z|pack|open|found|bb_pick)_\d+\.(zip|blackbook)|s_\d+\.blackbook|x_\d+\.\w+)$');

Future<List<File>> _tempFiles() async {
  final out = <File>[];
  try {
    final root = await getTemporaryDirectory();
    final d = Directory('${root.path}/bb_pack');
    if (await d.exists()) {
      await for (final e in d.list(recursive: true, followLinks: false)) { if (e is File) out.add(e); }
    }
    await for (final e in root.list(followLinks: false)) {
      if (e is File && _tempName.hasMatch(e.uri.pathSegments.last)) out.add(e);
    }
  } catch (_) {}
  return out;
}

/// Bytes of leftover backup temp files (zips being packed, sealed copies waiting to be shared, partial opens).
Future<int> backupTempBytes() async {
  var n = 0;
  for (final f in await _tempFiles()) { try { n += await f.length(); } catch (_) {} }
  return n;
}

/// Delete backup temp files older than [olderThan] (zero = all). Does nothing while a backup is running. Returns bytes freed.
Future<int> sweepBackupTemp({Duration olderThan = Duration.zero}) async {
  if (tempBusy > 0) return 0;
  var freed = 0;
  final now = DateTime.now();
  for (final f in await _tempFiles()) {
    try {
      if (olderThan > Duration.zero && now.difference(await f.lastModified()) < olderThan) continue;
      final n = await f.length();
      await f.delete();
      freed += n;
    } catch (_) {}
  }
  return freed;
}

String backupError(Object e, {String action = 'create the backup'}) {
  if (e is BackupCancelled) return 'Cancelled. Nothing was saved and the temporary files were removed.';
  if (e is LowSpace) return 'Not enough free space to $action. It needs about ${humanBytes(e.need)} free (temporary files plus the finished backup) and this phone has ${humanBytes(e.free)}. Clear the cache in Storage, free some space, or leave videos out.';
  final s = '$e';
  final low = s.toLowerCase();
  if (e is OutOfMemoryError || low.contains('out of memory') || low.contains('outofmemory')) {
    return 'The phone ran out of memory while trying to $action. Try leaving videos out, or copy some large files off the phone and try again.';
  }
  if (low.contains('no space') || low.contains('not enough space') || low.contains('enospc')) {
    return 'Not enough space on this phone to $action. Clear the cache in Storage (or Backups › Clear backup temp files) and free some space, then try again.';
  }
  if (low.contains('too large') || low.contains('over 4 gb') || low.contains('import limit') || low.contains('unpacks to more')) {
    return s.startsWith('FormatException:') ? s.substring(16).trim() : s;
  }
  if (low.contains('wrong pin') || low.contains('wrong passphrase') || low.contains('damaged')) return s.startsWith('FormatException:') ? s.substring(16).trim() : s;
  if (low.contains('download') || low.contains('save_failed') || low.contains('mediastore')) {
    final m = RegExp(r'save_failed, ?([^,)]+)').firstMatch(s);
    final why = m == null ? '' : ' (${m.group(1)!.trim()})';
    return 'Couldn\'t save to Downloads$why. Try Save as… or Keep on phone.';
  }
  final msg = s.startsWith('FormatException:') ? s.substring(16).trim() : s;
  return 'Couldn\'t $action${msg.isEmpty ? '' : ': $msg'}';
}

Future<Directory> workDir() async {
  final root = await getTemporaryDirectory();
  final d = Directory('${root.path}/bb_pack');
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}

Future<File> _unique(Directory dir, String name) async {
  final f = File('${dir.path}/$name');
  if (await f.exists()) await f.delete();
  return f;
}

/// Load one media source (for vault-encrypted files, bundled assets, or in-memory bytes).
Future<Uint8List> loadRef(MediaRef r) async {
  if (r.bytes != null && r.bytes!.isNotEmpty) return r.bytes!;
  if (r.path != null) {
    final raw = await ShareIO.read(r.path!);
    if (raw == null || raw.isEmpty) throw FormatException('Couldn\'t read ${r.path}');
    return r.enc ? await ShareIO.openVault(raw) : raw;
  }
  if (r.asset != null) {
    final b = await ShareIO.readAsset(r.asset!);
    if (b == null || b.isEmpty) throw FormatException('Couldn\'t read ${r.asset}');
    return b;
  }
  throw FormatException('Missing ${r.name}');
}

/// Write the zip for [plan] (from [planBundle]) to [zip]. Does not load every file at once.
Future<int> writeBundleZip(Bundle plan, File zip, {void Function(String msg, double? frac)? progress}) async {
  final w = await ZipStreamWriter.open(zip);
  try {
    final jsonBytes = utf8.encode(jsonEncode(plan.json));
    await w.addBytes('bundle.json', jsonBytes, store: false);
    final n = plan.refs.length;
    var i = 0;
    for (final r in plan.refs) {
      i++;
      progress?.call('Packing ${r.kind.toLowerCase()} ($i of $n)…', n == 0 ? 0 : i / (n + 1));
      if (r.path != null && !r.enc) {
        final f = File(r.path!);
        if (await f.exists()) {
          await w.addFile(r.name, f);
          continue;
        }
      }
      final bytes = await loadRef(r);
      await w.addBytes(r.name, bytes, store: storeMediaName(r.name));
    }
    progress?.call('Finishing the pack…', 1);
    return await w.close();
  } catch (e) {
    try { await w.close(); } catch (_) {}
    rethrow;
  }
}

Future<File> packBundleZip(ShareTarget t, {ShareOpts? opts, String from = 'Black Book', File? dest, void Function(String, double?)? progress}) async {
  final plan = await planBundle(t, opts: opts, from: from, loadBytes: false);
  dest ??= await _unique(await workDir(), 'pack_${DateTime.now().millisecondsSinceEpoch}.zip');
  await writeBundleZip(plan, dest, progress: progress);
  return dest;
}

Uint8List _u32(int v) {
  final b = Uint8List(4);
  ByteData.sublistView(b).setUint32(0, v);
  return b;
}

Uint8List _u64(int v) {
  final b = Uint8List(8);
  ByteData.sublistView(b).setUint64(0, v);
  return b;
}

int _g32(Uint8List b, int i) => ByteData.sublistView(b, i, i + 4).getUint32(0);
int _g64(Uint8List b, int i) => ByteData.sublistView(b, i, i + 8).getUint64(0);

List<int> _aad(int mode, List<int> salt, int index, int plainLen) {
  final b = BytesBuilder(copy: false)
    ..add(ascii.encode('FIXIT1-CHK'))
    ..add([mode])
    ..add(salt)
    ..add(_u32(index))
    ..add(_u32(plainLen));
  return b.takeBytes();
}

/// Stream-encrypt [zip] into [out] using chunked AES-256-GCM and Argon2id (or a session key).
Future<void> sealZipFile(File zip, File out, {String? pin, Uint8List? sessionKey, bool strong = false, int memory = argonMemoryKiB, int passes = argonPasses, int base = 0, void Function(String, double?)? progress}) async {
  final plainSize = await zip.length() - base;
  final mode = pin == null ? (sessionKey == null ? 0 : modeChunkedSession) : (strong ? modeChunkedPass : modeChunkedPin);
  if (mode == 0) {
    // Unprotected: same layout as before (magic | 0 | 16 zeros | zip), streamed.
    final dest = await out.open(mode: FileMode.write);
    final src = await zip.open();
    try {
      if (base > 0) await src.setPosition(base);
      await dest.writeFrom(Uint8List.fromList([...ascii.encode(bundleMagic), 0, ...List.filled(16, 0)]));
      final buf = Uint8List(sealChunkSize);
      var left = plainSize;
      while (left > 0) {
        final n = await src.readInto(buf, 0, min(left, buf.length));
        if (n <= 0) break;
        await dest.writeFrom(buf, 0, n);
        left -= n;
        progress?.call('Writing the backup…', 1 - left / (plainSize == 0 ? 1 : plainSize));
      }
    } finally {
      await src.close();
      await dest.close();
    }
    return;
  }
  final salt = sec.rnd(16);
  Uint8List key;
  if (pin != null) {
    progress?.call('Protecting the backup…', 0);
    key = await argonKey(pin, salt, memory: memory, passes: passes);
  } else {
    key = sessionKey!;
  }
  final dest = await out.open(mode: FileMode.write);
  final src = await zip.open();
  try {
    if (base > 0) await src.setPosition(base);
    await dest.writeFrom(Uint8List.fromList([
      ...ascii.encode(bundleMagic),
      mode,
      ...salt,
      ..._u32(pin == null ? 0 : memory),
      pin == null ? 0 : passes,
      ..._u32(sealChunkSize),
      ..._u64(plainSize),
    ]));
    var off = 0, index = 0;
    final buf = Uint8List(sealChunkSize);
    while (off < plainSize) {
      final n = await src.readInto(buf, 0, min(plainSize - off, buf.length));
      if (n <= 0) throw const FormatException('Couldn\'t read the packed backup');
      final chunk = Uint8List.sublistView(buf, 0, n);
      final nonce = Uint8List(12)..setRange(0, 8, salt.sublist(0, 8));
      ByteData.sublistView(nonce).setUint32(8, index);
      final ct = await sec.gcmSeal(key, nonce, chunk, aad: _aad(mode, salt, index, n));
      // nonce(12) ‖ ct‖tag  — gcmSeal already returns ct‖tag; we also write the nonce.
      await dest.writeFrom(nonce);
      await dest.writeFrom(ct);
      off += n;
      index++;
      progress?.call('Encrypting the backup…', off / plainSize);
    }
  } finally {
    await src.close();
    await dest.close();
  }
}

/// Header peek (first [chunkedHeader] bytes). Returns null if the file is too short.
Future<Uint8List> readHeader(File f, {int n = chunkedHeader}) async {
  final r = await f.open();
  try {
    final b = Uint8List(n);
    final got = await r.readInto(b);
    return Uint8List.sublistView(b, 0, got);
  } finally {
    await r.close();
  }
}

bool isChunkedMode(int mode) => mode == modeChunkedPin || mode == modeChunkedPass || mode == modeChunkedSession;

/// v2.38.5: a bundle sent to the team travels as a plain ZIP (the Team Link is already encrypted end to end), so a
/// received "Full transfer.blackbook" starts with "PK", not "FIXIT1". It is a real bundle (bundle.json inside) with no PIN.
bool isRawZipHeader(List<int> h) => h.length >= 4 && h[0] == 0x50 && h[1] == 0x4B && (h[2] == 3 || h[2] == 5) && (h[3] == 4 || h[3] == 6);

Future<(int mode, bool pin, bool pass)> peekProtection(File f) async {
  final h = await readHeader(f, n: 7);
  if (isRawZipHeader(h)) return (0, false, false);
  if (h.length < 7 || ascii.decode(h.sublist(0, 6), allowInvalid: true) != bundleMagic) {
    throw const FormatException('That file isn\'t a Black Book backup or share file');
  }
  final m = h[6];
  return (m, const {1, 3, 4, 5, 6, 7}.contains(m), const {3, 5, 7}.contains(m));
}

/// Decrypt a sealed file to [zip]. For mode 0 the zip is the same file from offset 23 (no copy).
/// Returns the byte offset of the zip in [zip] (23 for mode 0 when [zip] is the sealed file itself).
Future<({File zip, int base, bool owned})> openSealedToZip(File sealed, {String? pin, Uint8List? sessionKey, File? zipOut, void Function(String, double?)? progress}) async {
  final h = await readHeader(sealed);
  if (isRawZipHeader(h)) return (zip: sealed, base: 0, owned: false); // v2.38.5: a team-sent bundle: the zip is the whole file
  if (h.length < 23 || ascii.decode(h.sublist(0, 6), allowInvalid: true) != bundleMagic) {
    throw const FormatException('That file isn\'t a Black Book backup or share file');
  }
  final mode = h[6];
  if (mode == 0) return (zip: sealed, base: 23, owned: false);
  if (!isChunkedMode(mode)) {
    // Legacy one-shot modes 1–5: load only if under the legacy cap, decrypt, write a temp zip.
    final size = await sealed.length();
    checkImportSize(size, limit: maxLegacyImportBytes);
    progress?.call('Opening the backup…', 0);
    final bytes = await sealed.readAsBytes();
    final b = await openBundleAny(bytes, pin: pin, sessionKey: sessionKey);
    zipOut ??= await _unique(await workDir(), 'open_${DateTime.now().millisecondsSinceEpoch}.zip');
    // Re-pack from in-memory bundle (legacy files already fitted in RAM).
    var okLegacy = false;
    try {
      final w = await ZipStreamWriter.open(zipOut);
      await w.addBytes('bundle.json', utf8.encode(jsonEncode(b.json)), store: false);
      for (final e in b.media.entries) {
        await w.addBytes(e.key, e.value, store: storeMediaName(e.key));
      }
      await w.close();
      okLegacy = true;
    } finally {
      if (!okLegacy) { try { await zipOut.delete(); } catch (_) {} }
    }
    return (zip: zipOut, base: 0, owned: true);
  }
  if (h.length < chunkedHeader) throw const FormatException('Damaged file');
  final salt = h.sublist(7, 23);
  final memory = _g32(h, 23), passes = h[27], chunk = _g32(h, 28), plain = _g64(h, 32);
  if (chunk < 4096 || chunk > 8 << 20) throw const FormatException('Damaged file');
  if (plain < 0 || plain > maxUnpackedBytes) throw const FormatException('This file unpacks to more than the import limit');
  Uint8List key;
  if (mode == modeChunkedSession) {
    if (sessionKey == null) throw const FormatException('This file needs the transfer key');
    key = sessionKey;
  } else {
    if (memory < 8192 || memory > 1 << 20 || passes < 1 || passes > 10) throw const FormatException('Damaged file');
    if (pin == null || pin.isEmpty) throw FormatException(mode == modeChunkedPass ? 'Passphrase needed' : 'PIN needed');
    progress?.call('Unlocking the backup…', 0);
    key = await argonKey(pin, salt, memory: memory, passes: passes);
  }
  zipOut ??= await _unique(await workDir(), 'open_${DateTime.now().millisecondsSinceEpoch}.zip');
  await ensureSpace(zipOut.parent.path, plain + (16 << 20));
  final dest = await zipOut.open(mode: FileMode.write);
  final src = await sealed.open();
  var okOpen = false;
  try {
    await src.setPosition(chunkedHeader);
    var off = 0, index = 0;
    while (off < plain) {
      final n = min(chunk, plain - off);
      final nonce = Uint8List(12);
      if (await src.readInto(nonce) != 12) throw const FormatException('Damaged file');
      final ct = Uint8List(n + 16);
      if (await src.readInto(ct) != ct.length) throw const FormatException('Damaged file');
      final expect = Uint8List(12)..setRange(0, 8, salt.sublist(0, 8));
      ByteData.sublistView(expect).setUint32(8, index);
      if (!sec.ctEq(nonce, expect)) throw FormatException(mode == modeChunkedPass ? 'Wrong passphrase or damaged file' : (mode == modeChunkedPin ? 'Wrong PIN or damaged file' : 'Damaged file'));
      try {
        final p = await sec.gcmOpen(key, nonce, ct, aad: _aad(mode, salt, index, n));
        if (p.length != n) throw const FormatException('Damaged file');
        await dest.writeFrom(p);
      } catch (e) {
        if (e is FormatException) rethrow;
        throw FormatException(mode == modeChunkedPass ? 'Wrong passphrase or damaged file' : (mode == modeChunkedPin ? 'Wrong PIN or damaged file' : 'Damaged file'));
      }
      off += n;
      index++;
      progress?.call('Checking the backup…', off / (plain == 0 ? 1 : plain));
    }
    okOpen = true;
  } finally {
    await src.close();
    await dest.close();
    if (!okOpen) { try { await zipOut.delete(); } catch (_) {} }
  }
  return (zip: zipOut, base: 0, owned: true);
}

/// Open a .blackbook file for preview/restore. Media is read from the zip on demand.
Future<Bundle> openBundleFile(File sealed, {String? pin, Uint8List? sessionKey, void Function(String, double?)? progress}) async {
  final opened = await openSealedToZip(sealed, pin: pin, sessionKey: sessionKey, progress: progress);
  ZipStreamReader? zip;
  try {
    return await _openZipBundle(opened, zip = await ZipStreamReader.open(opened.zip, base: opened.base));
  } catch (_) {
    try { await zip?.close(); } catch (_) {}
    if (opened.owned) { try { await opened.zip.delete(); } catch (_) {} }
    rethrow;
  }
}

Future<Bundle> _openZipBundle(({File zip, int base, bool owned}) opened, ZipStreamReader zip) async {
  final unpacked = zip.entries.fold<int>(0, (a, e) => a + e.size);
  if (unpacked > maxUnpackedBytes) {
    await zip.close();
    throw const FormatException('This file unpacks to more than the import limit');
  }
  if (!zip.contains('bundle.json')) {
    await zip.close();
    throw const FormatException('Not a Black Book file');
  }
  final json = jsonDecode(utf8.decode(await zip.read('bundle.json'))) as Map<String, dynamic>;
  if (json['format'] != 'fixit') {
    await zip.close();
    throw const FormatException('Not a Black Book file');
  }
  final refs = [
    for (final e in zip.entries)
      if (e.name != 'bundle.json')
        MediaRef(name: e.name, kind: 'file', ext: e.name.contains('.') ? e.name.split('.').last : 'bin', size: e.size),
  ];
  final b = Bundle(json, {}, const {}, const {}, refs);
  b.packedMediaBytes = zip.mediaBytes;
  b.packedMediaCount = zip.mediaCount;
  b.hasMediaFn = zip.contains;
  b.readMediaFn = (name) => zip.read(name);
  b.extractMediaFn = (name, dest) => zip.extract(name, File(dest));
  b.stageMediaFn = (name, ext, {bool vault = false, bool document = false}) async {
    if (vault) {
      final bytes = await zip.read(name);
      return ShareIO.write(await ShareIO.sealVault(bytes), 'enc');
    }
    final tmp = File('${(await workDir()).path}/x_${DateTime.now().microsecondsSinceEpoch}.$ext');
    await zip.extract(name, tmp);
    try {
      if (document) return await DocStore.i.stageFile(ext, tmp.path);
      return await ShareIO.writeFile(tmp.path, ext);
    } finally {
      try { await tmp.delete(); } catch (_) {}
    }
  };
  var closed = false;
  b.closeFn = () async {
    if (closed) return; // v2.38.6: closing twice is harmless
    closed = true;
    try { await zip.close(); } catch (_) {}
    if (opened.owned) {
      try { await opened.zip.delete(); } catch (_) {}
    }
  };
  return b;
}

/// Stream-pack [t] and seal it to [dest]. Returns the sealed file and a JSON-only preview bundle.
Future<({File file, Bundle preview, int size})> packAndSeal(ShareTarget t, {ShareOpts? opts, String from = 'Black Book', String? pin, bool strong = false, Uint8List? sessionKey, File? dest, void Function(String, double?)? progress}) async {
  final plan = await planBundle(t, opts: opts, from: from, loadBytes: false);
  if (pin == null && plan.vault.isNotEmpty) {
    // Same rule as sealBundle: vault logins never go into an unprotected file.
    final stripped = withoutVault(plan);
    return packAndSealFromPlan(stripped, pin: pin, strong: strong, sessionKey: sessionKey, dest: dest, progress: progress);
  }
  return packAndSealFromPlan(plan, pin: pin, strong: strong, sessionKey: sessionKey, dest: dest, progress: progress);
}

Future<({File file, Bundle preview, int size})> packAndSealFromPlan(Bundle plan, {String? pin, bool strong = false, Uint8List? sessionKey, File? dest, void Function(String, double?)? progress}) async {
  final dir = await workDir();
  // The temporary zip and the finished file exist side by side while sealing.
  await ensureSpace(dir.path, 2 * (plan.mediaBytes + (4 << 20)) + (16 << 20));
  final zip = await _unique(dir, 'z_${DateTime.now().millisecondsSinceEpoch}.zip');
  final out = dest ?? await _unique(dir, 's_${DateTime.now().millisecondsSinceEpoch}.blackbook');
  dest = out;
  var sealedOk = false;
  try {
    progress?.call('Packing machines, jobs, parts, photos, videos, voice notes and documents…', 0);
    await writeBundleZip(plan, zip, progress: progress);
    progress?.call(pin == null ? 'Writing the backup…' : 'Encrypting the backup…', 0);
    await sealZipFile(zip, out, pin: pin, sessionKey: sessionKey, strong: strong, progress: progress);
    sealedOk = true;
  } finally {
    try { await zip.delete(); } catch (_) {}
    if (!sealedOk) { try { await out.delete(); } catch (_) {} }
  }
  final preview = Bundle(plan.json, {}, plan.stats, plan.items, plan.refs)
    ..packedMediaBytes = plan.mediaBytes
    ..packedMediaCount = plan.mediaCount;
  return (file: dest, preview: preview, size: await dest.length());
}

/// Open [sealed] and check it carries the same item counts and media size as [preview].
Future<Map<String, int>?> verifyBackupFile(Bundle preview, File sealed, String? pin, {void Function(String, double?)? progress}) async {
  try {
    await ensureSpace(sealed.parent.path, await sealed.length() + (16 << 20));
    final back = await openBundleFile(sealed, pin: pin, progress: progress);
    try {
      final want = previewOf(pin == null ? withoutVault(preview) : preview).counts;
      final got = previewOf(back).counts;
      final same = want.length == got.length && want.entries.every((e) => got[e.key] == e.value) && back.mediaCount == preview.mediaCount && back.mediaBytes == preview.mediaBytes;
      return same ? got : null;
    } finally {
      await back.close();
    }
  } on BackupCancelled {
    rethrow;
  } on LowSpace {
    rethrow;
  } on FileSystemException {
    rethrow; // a disk problem (for example no space), not a bad backup
  } catch (_) {
    return null;
  }
}

/// Copy [src] to [dest] in chunks (same volume prefers rename).
Future<void> copyFileStreamed(File src, File dest) async {
  if (src.path == dest.path) return;
  try {
    await src.rename(dest.path);
    return;
  } catch (_) {}
  final out = await dest.open(mode: FileMode.write);
  final inp = await src.open();
  try {
    final buf = Uint8List(sealChunkSize);
    while (true) {
      final n = await inp.readInto(buf);
      if (n <= 0) break;
      await out.writeFrom(buf, 0, n);
    }
  } finally {
    await inp.close();
    await out.close();
  }
}

/// v2.38.6: the one-line reason shown under an import failure.
String importFailureReason(Object e) {
  if (e is ImportRecoveryError) return importFailureReason(e.cause);
  if (e is LowSpace) return 'Not enough free space: needs about ${humanBytes(e.need)}, ${humanBytes(e.free)} free.';
  final s = '$e'.replaceAll('\n', ' ');
  final low = s.toLowerCase();
  if (low.contains('no space') || low.contains('enospc')) return 'The phone ran out of storage space.';
  if (e is OutOfMemoryError || low.contains('out of memory')) return 'The phone ran out of memory.';
  final t = s.replaceFirst(RegExp(r'^(FormatException|StateError|Exception|FileSystemException): ?'), '');
  return t.length > 140 ? '${t.substring(0, 140)}…' : t;
}

/// v2.38.6: [applyBundle] with a free-space check first, the import steps and any error (type, message, short stack) written to the
/// app debug log, and a temp-file sweep held off while it runs. [onPhase] reports where it is up to.
Future<ImportResult> applyBundleSafely(Bundle b, {Map<String, Dup> decisions = const {}, Map<String, String> machineMap = const {}, String? groupParent, String? assetGroup, bool replace = false, void Function(String phase, double? fraction)? onPhase}) async {
  final prevProgress = importProgress, prevLog = importLog;
  importLog = (l) => AppLog.add('import', l);
  importProgress = (p, f) { AppLog.add('import', 'step: $p'); onPhase?.call(p, f); };
  tempBusy++;
  importPhase = 'start';
  AppLog.add('import', 'begin kind=${b.kind} scope=${b.scope} replace=$replace jobs=${b.jobs.length} machines=${b.assetsJ.length} parts=${b.parts.length} docs=${b.docs.length} attachments=${b.mediaCount} (${humanBytes(b.mediaBytes)}) vault=${b.vault.length}');
  try {
    onPhase?.call('Checking free space', null);
    try {
      final d = await getApplicationDocumentsDirectory();
      final free = await freeSpaceAt(d.path);
      AppLog.add('import', 'free space ${free < 0 ? 'unknown' : humanBytes(free)} for ${humanBytes(b.mediaBytes)} of attachments');
      await ensureSpace(d.path, b.mediaBytes + (64 << 20));
    } on LowSpace { rethrow; } catch (_) {}
    final r = await applyBundle(b, decisions: decisions, machineMap: machineMap, groupParent: groupParent, assetGroup: assetGroup, replace: replace);
    AppLog.add('import', 'done ${r.counts.entries.map((e) => '${e.key}=${e.value}').join(' ')}');
    await AppLog.persist();
    return r;
  } catch (e, st) {
    await AppLog.error('import', e, st, where: importPhase.isEmpty ? 'start' : importPhase);
    rethrow;
  } finally {
    tempBusy--;
    importProgress = prevProgress;
    importLog = prevLog;
  }
}
