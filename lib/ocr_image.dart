import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Orientation-corrected preview (max 1600 px) plus the full-resolution size.
class Prepared {
  final Uint8List preview;
  final int width, height;
  const Prepared(this.preview, this.width, this.height);
}

Prepared _prepare(Uint8List bytes) {
  final src = img.decodeImage(bytes);
  if (src == null) throw const FormatException('Could not read this photo');
  final o = img.bakeOrientation(src);
  final long = o.width > o.height ? o.width : o.height;
  final p = long > 1600 ? img.copyResize(o, width: o.width >= o.height ? 1600 : null, height: o.height > o.width ? 1600 : null, interpolation: img.Interpolation.average) : o;
  return Prepared(Uint8List.fromList(img.encodeJpg(p, quality: 85)), o.width, o.height);
}

Future<Prepared> preparePhoto(Uint8List bytes) => compute(_prepare, bytes);

/// Crop job: [bytes] original file, rect in oriented full-res pixels (l, t, r, b).
Uint8List _crop((Uint8List, List<double>) a) {
  final (bytes, r) = a;
  final o = img.bakeOrientation(img.decodeImage(bytes)!);
  final x = r[0].floor().clamp(0, o.width - 1), y = r[1].floor().clamp(0, o.height - 1);
  final w = (r[2].ceil() - x).clamp(1, o.width - x), h = (r[3].ceil() - y).clamp(1, o.height - y);
  var c = img.copyCrop(o, x: x, y: y, width: w, height: h);
  // Upscale small crops so the long side is at least 1000 px.
  final long = c.width > c.height ? c.width : c.height;
  if (long < 1000) {
    final f = 1000 / long;
    c = img.copyResize(c, width: (c.width * f).round(), height: (c.height * f).round(), interpolation: img.Interpolation.cubic);
  }
  c = img.grayscale(c);
  c = img.adjustColor(c, contrast: 1.35);
  // Quiet margin helps the recogniser with text touching the edge.
  final pad = img.Image(width: c.width + 40, height: c.height + 40);
  img.fill(pad, color: img.ColorRgb8(255, 255, 255));
  img.compositeImage(pad, c, dstX: 20, dstY: 20);
  return Uint8List.fromList(img.encodeJpg(pad, quality: 95));
}

Future<Uint8List> cropForOcr(Uint8List bytes, List<double> rect) => compute(_crop, (bytes, rect));
