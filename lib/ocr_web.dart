import 'dart:typed_data';

class OcrModelDownloading implements Exception {
  const OcrModelDownloading();
}

/// Never called on web: ocr.dart uses the DEMO mock when kIsWeb.
Future<List<String>> runOcr(Uint8List png) => throw UnsupportedError('OCR runs on the phone only');
