// Strict ZIP writer shared by Office exports and .blackbook bundles (v2.9).
import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart' show Deflate, getCrc32;

/// Strict ZIP writer: CRC and sizes in the local headers (no data descriptors), deflate, UTF-8 names.
/// (The archive package's encoder sets the data-descriptor flag inconsistently, which LibreOffice/Word reject.)
Uint8List zipStrict(Map<String, List<int>> files) {
  final out = BytesBuilder(), cd = BytesBuilder();
  void u16(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF]);
  void u32(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  final now = DateTime.now();
  final dosT = (now.hour << 11) | (now.minute << 5) | (now.second ~/ 2), dosD = ((now.year - 1980) << 9) | (now.month << 5) | now.day;
  var n = 0;
  for (final e in files.entries) {
    final name = utf8.encode(e.key), data = Uint8List.fromList(e.value);
    final comp = Uint8List.fromList(Deflate(data).getBytes());
    final crc = getCrc32(data), off = out.length;
    void header(BytesBuilder b, bool central) {
      u32(b, central ? 0x02014b50 : 0x04034b50);
      if (central) u16(b, 20);
      u16(b, 20); u16(b, 0x0800); u16(b, 8); u16(b, dosT); u16(b, dosD);
      u32(b, crc); u32(b, comp.length); u32(b, data.length); u16(b, name.length); u16(b, 0);
      if (central) { u16(b, 0); u16(b, 0); u16(b, 0); u32(b, 0); u32(b, off); }
      b.add(name);
    }
    header(out, false);
    out.add(comp);
    header(cd, true);
    n++;
  }
  final cdOff = out.length, cdBytes = cd.takeBytes();
  out.add(cdBytes);
  u32(out, 0x06054b50); u16(out, 0); u16(out, 0); u16(out, n); u16(out, n); u32(out, cdBytes.length); u32(out, cdOff); u16(out, 0);
  return out.takeBytes();
}

