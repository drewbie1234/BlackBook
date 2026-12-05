import 'dart:io';
import 'dart:typed_data';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Thrown while Google Play services is still fetching the text model (first run).
class OcrModelDownloading implements Exception {
  const OcrModelDownloading();
}

/// On-device ML Kit (Latin) on the cropped image only. Returns recognised lines.
Future<List<String>> runOcr(Uint8List jpg) async {
  if (jpg.length < 4 || jpg[0] != 0xFF || jpg[1] != 0xD8) throw StateError('Cropped image is not a JPEG');
  final f = File('${Directory.systemTemp.path}/fixit_ocr_${DateTime.now().microsecondsSinceEpoch}.jpg');
  await f.writeAsBytes(jpg, flush: true);
  if (!await f.exists() || await f.length() == 0) throw StateError('Cropped image file was not written');
  final r = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    final t = await r.processImage(InputImage.fromFilePath(f.path));
    return [for (final b in t.blocks) for (final l in b.lines) if (l.text.trim().isNotEmpty) l.text.trim()];
  } catch (e) {
    if (e.toString().toLowerCase().contains('download')) throw const OcrModelDownloading();
    rethrow;
  } finally {
    await r.close();
    f.delete().ignore();
  }
}
