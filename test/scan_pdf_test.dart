import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:fix_it/scan_pdf.dart';

void main() {
  final src = Uint8List.fromList(img.encodeJpg(img.Image(width: 400, height: 200)));
  test('page processing crops, rotates and resizes', () {
    final out = img.decodeImage(processPage((src, 1, true, [0.25, 0, 0.25, 0], 1800)))!;
    expect([out.width, out.height], [200, 200]);
    final r = img.decodeImage(processPage((src, 1, false, [0, 0, 0, 0], 100)))!;
    expect([r.width, r.height], [50, 100]);
  });
  test('builds a multi-page PDF', () async {
    final pdf = await buildPdf([src, src], 'Test');
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
    expect(RegExp(r'/Type\s*/Page\b').allMatches(String.fromCharCodes(pdf)).length, 2);
  });
}
