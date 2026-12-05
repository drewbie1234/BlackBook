import 'package:flutter/rendering.dart';

/// Where an image of [image] size sits inside [viewport] with BoxFit.contain.
Rect containRect(Size viewport, Size image) {
  final s = (viewport.width / image.width) < (viewport.height / image.height) ? viewport.width / image.width : viewport.height / image.height;
  final w = image.width * s, h = image.height * s;
  return Rect.fromLTWH((viewport.width - w) / 2, (viewport.height - h) / 2, w, h);
}

/// Maps a crop box drawn in viewport coordinates to full-resolution image pixels.
///
/// [transform] is the InteractiveViewer matrix (scene -> viewport). The image is laid
/// out in the scene with BoxFit.contain inside [viewport]. [image] is the size of the
/// orientation-corrected full-resolution image. The result is clamped to the image.
Rect viewToImage(Rect view, Matrix4 transform, Size viewport, Size image) {
  final inv = Matrix4.inverted(transform);
  final a = MatrixUtils.transformPoint(inv, view.topLeft), b = MatrixUtils.transformPoint(inv, view.bottomRight);
  final fit = containRect(viewport, image);
  final k = image.width / fit.width;
  Offset px(Offset p) => Offset(((p.dx - fit.left) * k).clamp(0, image.width), ((p.dy - fit.top) * k).clamp(0, image.height));
  return Rect.fromPoints(px(a), px(b));
}
