// Streaming ZIP writer/reader for .blackbook packs. Media such as jpg/mp4 is stored
// uncompressed (STORE). CRC and sizes are written in the local headers so older
// readers (archive's ZipDecoder) still open the file. ZIP64 is not used: a file or
// archive at or over 4 GB is refused with a clear error.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart' show Deflate, Inflate, getCrc32;

const zip4g = 0xFFFFFFFF;
const zipBombRatio = 100;
const zipBombMin = 8 << 20;

/// Already-compressed or media types we store as-is (no second deflate pass).
bool storeMediaName(String name) {
  final e = name.split('.').last.toLowerCase();
  return const {
    'jpg', 'jpeg', 'png', 'gif', 'webp', 'heic', 'heif',
    'mp4', 'm4a', 'm4v', 'mov', 'aac', 'mp3', 'wav',
    'pdf', 'zip', '7z', 'rar', 'enc', 'bin',
  }.contains(e);
}

class ZipIndexEntry {
  final String name;
  final int headerOffset, dataOffset, crc, size, compSize, method;
  const ZipIndexEntry({required this.name, required this.headerOffset, required this.dataOffset, required this.crc, required this.size, required this.compSize, required this.method});
}

void _u16(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF]);
void _u32(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
int _ru16(Uint8List b, int i) => b[i] | (b[i + 1] << 8);
int _ru32(Uint8List b, int i) => b[i] | (b[i + 1] << 8) | (b[i + 2] << 16) | (b[i + 3] << 24);

List<int> _dosNow() {
  final now = DateTime.now();
  final dosT = (now.hour << 11) | (now.minute << 5) | (now.second ~/ 2);
  final dosD = ((now.year - 1980) << 9) | (now.month << 5) | now.day;
  return [dosT, dosD];
}

class ZipStreamWriter {
  final RandomAccessFile _f;
  final _entries = <ZipIndexEntry>[];
  ZipStreamWriter._(this._f);

  static Future<ZipStreamWriter> open(File file) async {
    if (await file.exists()) await file.delete();
    await file.create(recursive: true);
    return ZipStreamWriter._(await file.open(mode: FileMode.write));
  }

  int get length => _entries.fold<int>(0, (a, e) => a + e.size);

  Future<void> addBytes(String name, List<int> data, {bool? store}) async {
    if (data.length > zip4g) throw const FormatException('A file in the backup is too large (over 4 GB)');
    final useStore = store ?? storeMediaName(name);
    final raw = data is Uint8List ? data : Uint8List.fromList(data);
    final crc = getCrc32(raw);
    final comp = useStore ? raw : Uint8List.fromList(Deflate(raw).getBytes());
    await _writeComplete(name, crc: crc, size: raw.length, comp: comp, method: useStore ? 0 : 8);
  }

  Future<void> addFile(String name, File src, {bool? store}) async {
    final size = await src.length();
    final raf = await src.open();
    try {
      await addReader(name, size, (off, len) async {
        await raf.setPosition(off);
        return raf.read(len);
      }, store: store);
    } finally {
      await raf.close();
    }
  }

  /// [read] returns up to [len] bytes at [off] from the source.
  Future<void> addReader(String name, int size, Future<Uint8List> Function(int off, int len) read, {bool? store}) async {
    if (size > zip4g) throw const FormatException('A file in the backup is too large (over 4 GB)');
    final useStore = store ?? storeMediaName(name);
    if (!useStore) {
      if (size > 8 << 20) {
        await addReader(name, size, read, store: true);
        return;
      }
      final buf = Uint8List(size);
      var o = 0;
      while (o < size) {
        final c = await read(o, size - o);
        if (c.isEmpty) throw FormatException('Could not read $name');
        buf.setRange(o, o + c.length, c);
        o += c.length;
      }
      await addBytes(name, buf, store: false);
      return;
    }
    final nameB = utf8.encode(name);
    final headerOff = await _f.position();
    await _f.writeFrom(_localHeader(nameB, method: 0, crc: 0, size: size, comp: size));
    final dataOff = await _f.position();
    var crc = 0, n = 0;
    const step = 1 << 20;
    while (n < size) {
      final c = await read(n, size - n < step ? size - n : step);
      if (c.isEmpty) throw FormatException('Could not read $name');
      crc = getCrc32(c, crc);
      await _f.writeFrom(c);
      n += c.length;
    }
    if (n != size) throw FormatException('File size changed while packing ($name)');
    final end = await _f.position();
    if (end > zip4g) throw const FormatException('The backup is too large (over 4 GB)');
    await _f.setPosition(headerOff);
    await _f.writeFrom(_localHeader(nameB, method: 0, crc: crc, size: size, comp: size));
    await _f.setPosition(end);
    _entries.add(ZipIndexEntry(name: name, headerOffset: headerOff, dataOffset: dataOff, crc: crc, size: size, compSize: size, method: 0));
  }

  Future<void> _writeComplete(String name, {required int crc, required int size, required Uint8List comp, required int method}) async {
    final nameB = utf8.encode(name);
    final headerOff = await _f.position();
    await _f.writeFrom(_localHeader(nameB, method: method, crc: crc, size: size, comp: comp.length));
    final dataOff = await _f.position();
    await _f.writeFrom(comp);
    if (await _f.position() > zip4g) throw const FormatException('The backup is too large (over 4 GB)');
    _entries.add(ZipIndexEntry(name: name, headerOffset: headerOff, dataOffset: dataOff, crc: crc, size: size, compSize: comp.length, method: method));
  }

  Uint8List _localHeader(List<int> name, {required int method, required int crc, required int size, required int comp}) {
    final dos = _dosNow();
    final b = BytesBuilder(copy: false);
    _u32(b, 0x04034b50);
    _u16(b, 20);
    _u16(b, 0x0800);
    _u16(b, method);
    _u16(b, dos[0]);
    _u16(b, dos[1]);
    _u32(b, crc);
    _u32(b, comp);
    _u32(b, size);
    _u16(b, name.length);
    _u16(b, 0);
    b.add(name);
    return b.takeBytes();
  }

  Future<int> close() async {
    final cdOff = await _f.position();
    final cd = BytesBuilder(copy: false);
    final dos = _dosNow();
    for (final e in _entries) {
      final name = utf8.encode(e.name);
      _u32(cd, 0x02014b50);
      _u16(cd, 20);
      _u16(cd, 20);
      _u16(cd, 0x0800);
      _u16(cd, e.method);
      _u16(cd, dos[0]);
      _u16(cd, dos[1]);
      _u32(cd, e.crc);
      _u32(cd, e.compSize);
      _u32(cd, e.size);
      _u16(cd, name.length);
      _u16(cd, 0);
      _u16(cd, 0);
      _u16(cd, 0);
      _u16(cd, 0);
      _u32(cd, 0);
      _u32(cd, e.headerOffset);
      cd.add(name);
    }
    final cdBytes = cd.takeBytes();
    await _f.writeFrom(cdBytes);
    final eocd = BytesBuilder(copy: false);
    _u32(eocd, 0x06054b50);
    _u16(eocd, 0);
    _u16(eocd, 0);
    _u16(eocd, _entries.length);
    _u16(eocd, _entries.length);
    _u32(eocd, cdBytes.length);
    _u32(eocd, cdOff);
    _u16(eocd, 0);
    await _f.writeFrom(eocd.takeBytes());
    final len = await _f.position();
    await _f.close();
    return len;
  }
}

class ZipStreamReader {
  final RandomAccessFile _f;
  final int base;
  final List<ZipIndexEntry> entries;
  ZipStreamReader._(this._f, this.base, this.entries);

  static Future<ZipStreamReader> open(File file, {int base = 0}) async {
    final f = await file.open();
    try {
      final len = await f.length();
      if (len - base < 22) throw const FormatException('Not a Black Book file');
      // EOCD is at the end (we never write a comment).
      await f.setPosition(len - 22);
      final tail = Uint8List(22);
      await f.readInto(tail);
      if (_ru32(tail, 0) != 0x06054b50) throw const FormatException('Not a Black Book file');
      final n = _ru16(tail, 10), cdLen = _ru32(tail, 12), cdOff = _ru32(tail, 16);
      if (n == 0xFFFF || cdLen == zip4g || cdOff == zip4g) throw const FormatException('This backup is too large for this version of Black Book');
      await f.setPosition(base + cdOff);
      final cd = Uint8List(cdLen);
      await f.readInto(cd);
      final entries = <ZipIndexEntry>[];
      var i = 0;
      for (var k = 0; k < n; k++) {
        if (i + 46 > cd.length || _ru32(cd, i) != 0x02014b50) throw const FormatException('Damaged backup');
        final method = _ru16(cd, i + 10), crc = _ru32(cd, i + 16), comp = _ru32(cd, i + 20), size = _ru32(cd, i + 24);
        final nameLen = _ru16(cd, i + 28), extra = _ru16(cd, i + 30), comment = _ru16(cd, i + 32), off = _ru32(cd, i + 42);
        i += 46;
        final name = utf8.decode(cd.sublist(i, i + nameLen));
        i += nameLen + extra + comment;
        _checkEntry(name, size: size, comp: comp, method: method);
        entries.add(ZipIndexEntry(name: name, headerOffset: off, dataOffset: off + 30 + nameLen, crc: crc, size: size, compSize: comp, method: method));
      }
      // dataOffset assumes no extra in the local header; we confirm on read.
      return ZipStreamReader._(f, base, entries);
    } catch (e) {
      await f.close();
      rethrow;
    }
  }

  static void _checkEntry(String name, {required int size, required int comp, required int method}) {
    if (size > zip4g || comp > zip4g) throw const FormatException('A file in the backup is too large');
    if (method == 8 && size > zipBombMin && comp > 0 && size ~/ comp > zipBombRatio) {
      throw const FormatException('This file unpacks to more than the import limit');
    }
  }

  bool contains(String name) => entries.any((e) => e.name == name);
  ZipIndexEntry? entry(String name) => entries.where((e) => e.name == name).firstOrNull;
  int get mediaBytes => entries.where((e) => e.name != 'bundle.json').fold(0, (a, e) => a + e.size);
  int get mediaCount => entries.where((e) => e.name != 'bundle.json').length;

  Future<int> _dataOff(ZipIndexEntry e) async {
    await _f.setPosition(base + e.headerOffset);
    final h = Uint8List(30);
    await _f.readInto(h);
    if (_ru32(h, 0) != 0x04034b50) throw const FormatException('Damaged backup');
    return e.headerOffset + 30 + _ru16(h, 26) + _ru16(h, 28);
  }

  Future<Uint8List> read(String name) async {
    final e = entry(name);
    if (e == null) throw FormatException('Missing $name');
    if (e.size > 64 << 20 && e.method == 8) {
      // large deflate still needs a buffer; cap to unpacked limit at the call site
    }
    final off = await _dataOff(e);
    await _f.setPosition(base + off);
    final comp = Uint8List(e.compSize);
    await _f.readInto(comp);
    if (e.method == 0) return comp;
    if (e.method != 8) throw FormatException('Unsupported compression in $name');
    final out = Inflate(comp).getBytes();
    if (out.length != e.size) throw const FormatException('Damaged backup');
    return Uint8List.fromList(out);
  }

  Future<void> extract(String name, File dest) async {
    final e = entry(name);
    if (e == null) throw FormatException('Missing $name');
    if (await dest.exists()) await dest.delete();
    await dest.create(recursive: true);
    final out = await dest.open(mode: FileMode.write);
    try {
      if (e.method == 8) {
        final b = await read(name);
        await out.writeFrom(b);
        return;
      }
      final off = await _dataOff(e);
      await _f.setPosition(base + off);
      var left = e.compSize;
      final buf = Uint8List(1 << 20);
      while (left > 0) {
        final n = await _f.readInto(buf, 0, left < buf.length ? left : buf.length);
        if (n <= 0) throw const FormatException('Damaged backup');
        await out.writeFrom(buf, 0, n);
        left -= n;
      }
    } finally {
      await out.close();
    }
  }

  Future<void> close() => _f.close();
}
