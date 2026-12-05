// Web: the JSON document lives in shared_preferences (localStorage); photos stay inline as base64.
import 'dart:typed_data';
import 'package:shared_preferences/shared_preferences.dart';

const bool storeHasFiles = false;
Future<String?> readDb() async => (await SharedPreferences.getInstance()).getString('fixit_db');
Future<void> writeDb(String json) async {
  if (!await (await SharedPreferences.getInstance()).setString('fixit_db', json)) {
    throw StateError('Could not save the database');
  }
}
Future<String> saveMedia(Uint8List bytes, String ext) async => throw UnsupportedError('web');
Future<int> mediaBytes() async => 0;
void resetDbKeyCache() {}
Future<void> keepDbCopy(String name, String json) async => (await SharedPreferences.getInstance()).setString('fixit_db_$name', json);
