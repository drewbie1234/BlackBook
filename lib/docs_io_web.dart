// Web: no file system. Imported files live in memory for this session only (labelled DEMO).
import 'dart:typed_data';

const bool docsMock = true;
final webDocBytes = <String, Uint8List>{};

Future<String> saveDocBytes(String id, String name, List<int> bytes) async {
  webDocBytes[id] = Uint8List.fromList(bytes);
  return 'web:$id';
}

Future<void> deleteDocFile(String path) async {
  if (path.startsWith('web:')) webDocBytes.remove(path.substring(4));
}

Future<bool> docFileExists(String path) async => path.startsWith('asset:') || webDocBytes.containsKey(path.substring(4));

Future<String> materialiseDoc(String path, String name) async => path;

Uint8List webDocBytesFor(String id) => webDocBytes[id] ?? Uint8List(0);
Future<Uint8List> readDocBytes(String path) async => Uint8List(0);

Future<String> saveDocFile(String id, String name, String src) async => saveDocBytes(id, name, []);
Future<int> docSize(String path) async => 0;
