import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/ocr_crop_math.dart';

void main() {
  const vp = Size(400, 800);
  const img = Size(4000, 3000); // landscape photo, letterboxed vertically: fitted 400×300 at y=250

  test('contain fit letterboxes a landscape photo', () {
    expect(containRect(vp, img), const Rect.fromLTWH(0, 250, 400, 300));
  });

  test('identity transform maps view box to full-res pixels', () {
    final r = viewToImage(const Rect.fromLTRB(100, 300, 300, 400), Matrix4.identity(), vp, img);
    expect(r, const Rect.fromLTRB(1000, 500, 3000, 1500));
  });

  test('pinch zoom 2x with pan maps through the inverse transform', () {
    // scene -> view: scale 2 then translate (-200, -500). View (0,0) is scene (100,250) = image (1000,0).
    final m = Matrix4.identity()..translateByDouble(-200, -500, 0, 1)..scaleByDouble(2, 2, 1, 1);
    final r = viewToImage(const Rect.fromLTRB(0, 0, 200, 100), m, vp, img);
    expect(r.left, closeTo(1000, 1e-6));
    expect(r.top, closeTo(0, 1e-6));
    expect(r.right, closeTo(2000, 1e-6));
    expect(r.bottom, closeTo(500, 1e-6));
  });

  test('box over the letterbox bars is clamped to the image', () {
    final r = viewToImage(const Rect.fromLTRB(-50, 100, 450, 700), Matrix4.identity(), vp, img);
    expect(r, const Rect.fromLTRB(0, 0, 4000, 3000));
  });

  test('portrait (EXIF-baked) image pillarboxes horizontally', () {
    const p = Size(3000, 4000); // fitted 400×533.3 at y=133.3
    final f = containRect(vp, p);
    final r = viewToImage(Rect.fromLTWH(0, f.top, 400, f.height / 2), Matrix4.identity(), vp, p);
    expect(r.width, closeTo(3000, 1e-6));
    expect(r.height, closeTo(2000, 1e-6));
  });
}
