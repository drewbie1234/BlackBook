// Native file I/O for the document library (Android/iOS/desktop).
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

const bool docsMock = false;

Future<String> saveDocBytes(String id, String name, List<int> bytes) async {
  final root = await getApplicationDocumentsDirectory();
  final dir = Directory('${root.path}/docs');
  if (!await dir.exists()) await dir.create(recursive: true);
  final safe = name.replaceAll(RegExp(r'[^\w\-. ]'), '_');
  final f = File('${dir.path}/${id}_$safe');
  await f.writeAsBytes(bytes, flush: true);
  return f.path;
}

Future<String> saveDocFile(String id, String name, String src) async {
  final root = await getApplicationDocumentsDirectory();
  final dir = Directory('${root.path}/docs');
  if (!await dir.exists()) await dir.create(recursive: true);
  final safe = name.replaceAll(RegExp(r'[^\w\-. ]'), '_');
  final f = File('${dir.path}/${id}_$safe');
  await File(src).copy(f.path);
  return f.path;
}

Future<int> docSize(String path) async {
  if (path.startsWith('asset:')) return 0;
  final f = File(path);
  return await f.exists() ? await f.length() : 0;
}

Future<void> deleteDocFile(String path) async {
  if (path.startsWith('asset:')) return;
  final f = File(path);
  if (await f.exists()) await f.delete();
}

Future<bool> docFileExists(String path) async => path.startsWith('asset:') || await File(path).exists();

/// A real file path for sharing / opening in another app (bundled demo docs are copied to temp).
Future<String> materialiseDoc(String path, String name) async {
  if (!path.startsWith('asset:')) return path;
  final data = await rootBundle.load(path.substring(6));
  final t = await getTemporaryDirectory();
  final f = File('${t.path}/$name');
  await f.writeAsBytes(data.buffer.asUint8List(), flush: true);
  return f.path;
}

Uint8List webDocBytesFor(String id) => throw UnsupportedError('web only');
Future<Uint8List> readDocBytes(String path) async => File(path).readAsBytes();
