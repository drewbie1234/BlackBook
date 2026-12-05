// Native video file helpers.
import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';

int _mediaSeq = 0;

Future<String> mediaPath(String ext) async {
  final d = Directory('${(await getApplicationDocumentsDirectory()).path}/media');
  if (!await d.exists()) await d.create(recursive: true);
  return '${d.path}/${DateTime.now().microsecondsSinceEpoch}${(_mediaSeq++ % 1000).toString().padLeft(3, '0')}.$ext';
}

Future<String> copyIn(String src, String ext) async {
  final dst = await mediaPath(ext);
  await File(src).copy(dst);
  return dst;
}

Future<Uint8List> readBytes(String p) => File(p).readAsBytes();
Future<String> writeBytes(Uint8List b, String ext) async {
  final dst = await mediaPath(ext);
  await File(dst).writeAsBytes(b, flush: true);
  return dst;
}

Future<String> writeTemp(Uint8List b, String ext) async {
  final f = File('${(await getTemporaryDirectory()).path}/fixit_play_${DateTime.now().microsecondsSinceEpoch}.$ext');
  await f.writeAsBytes(b, flush: true);
  return f.path;
}

Future<int> sizeOf(String p) async => File(p).length();
Future<void> remove(String p) async { try { await File(p).delete(); } catch (_) {} }
File fileOf(String p) => File(p);
Future<void> writeTempAt(String path, Uint8List b) async => File(path).writeAsBytes(b, flush: true);

Future<String> writeFromFile(String src, String ext) async {
  final dst = await mediaPath(ext);
  await File(src).copy(dst);
  return dst;
}
