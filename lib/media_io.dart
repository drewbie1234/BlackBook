import 'dart:io';
import 'dart:typed_data';
Future<Uint8List?> readFile(String p) async => File(p).readAsBytes();
Future<void> deleteFile(String p) async { try { await File(p).delete(); } catch (_) {} }
