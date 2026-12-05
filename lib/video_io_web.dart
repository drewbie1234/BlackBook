import 'dart:typed_data';
Future<String> copyIn(String src, String ext) async => src;
Future<Uint8List> readBytes(String p) async => Uint8List(0);
Future<String> writeBytes(Uint8List b, String ext) async => throw UnsupportedError('web');
Future<String> writeTemp(Uint8List b, String ext) async => throw UnsupportedError('web');
Future<int> sizeOf(String p) async => 0;
Future<void> remove(String p) async {}
Never fileOf(String p) => throw UnsupportedError('web');
Future<void> writeTempAt(String path, Uint8List b) async {}

Future<String> writeFromFile(String src, String ext) async => src;
