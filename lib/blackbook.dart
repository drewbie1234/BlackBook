// Black Book mark, drawn by code (v2.13 reference-tab mark; since v2.14 the app's own mark: concept 4).
// Same geometry (64-unit grid) as branding/blackbook/make.py, which renders the SVG/PNG concepts and contact sheet.
// Swap the mark app-wide by changing [blackBookConcept] (1 = banded notebook, 2 = BB cipher, 3 = watchful page,
// 4 = watchful book: 1 + 3, the default since v2.14).
import 'dart:math' as math;
import 'package:flutter/material.dart';

const blackBookConcept = 4;
/// v2.14: the whole app is called Black Book; the reference tab is 'Reference' (nav 'Ref') so they don't clash.
const appName = 'Black Book';
const referenceTitle = 'Reference';
const referenceNav = 'Ref';
const bbAmber = Color(0xFFFFB300);
const _lit = Color(0xFF2E2E2E), _pressed = Color(0xFF0B0B0B);

Path _cog(double cx, double cy, double ro, double ri, [int n = 8]) {
  final s = 2 * math.pi / n, p = Path();
  var first = true;
  for (var i = 0; i < n; i++) {
    final a = i * s - math.pi / 2;
    for (final (da, r) in [(-0.30, ri), (-0.17, ro), (0.17, ro), (0.30, ri)]) {
      final o = Offset(cx + r * math.cos(a + da * s * 2), cy + r * math.sin(a + da * s * 2));
      first ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
      first = false;
    }
  }
  return p..close();
}

Path _circle(double cx, double cy, double r) => Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));
Path _rect(double x, double y, double w, double h, [double r = 0]) => Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)));
Path _eo(List<Path> ps) { final p = Path()..fillType = PathFillType.evenOdd; for (final q in ps) { p.addPath(q, Offset.zero); } return p; }
Path _keyhole(double cx, double cy, double r, double w0, double w1, double h) => _circle(cx, cy, r)
  ..addPolygon([Offset(cx - w0, cy + r * .4), Offset(cx + w0, cy + r * .4), Offset(cx + w1, cy + h), Offset(cx - w1, cy + h)], true);

Path _bb() {
  final p = Path()..moveTo(32, 17)..lineTo(32, 47);
  void bowl(double y0, double y1, double w, double r, bool right) {
    final d = right ? 1.0 : -1.0;
    p..moveTo(32, y0)..lineTo(32 + d * w, y0)..arcToPoint(Offset(32 + d * w, y1), radius: Radius.circular(r), clockwise: right)..lineTo(32, y1);
  }
  bowl(17, 30, 5, 6.5, true); bowl(30, 47, 6, 8.5, true); bowl(17, 30, 5, 6.5, false); bowl(30, 47, 6, 8.5, false);
  return p;
}

Path _almond(double x0, double x1, double cy, double ctl) { final m = (x0 + x1) / 2; return Path()..moveTo(x0, cy)..quadraticBezierTo(m, ctl, x1, cy)..quadraticBezierTo(m, 2 * cy - ctl, x0, cy)..close(); }
Path _eye() => Path()..moveTo(10, 29)..quadraticBezierTo(32, 11, 54, 29)..quadraticBezierTo(32, 47, 10, 29)..close();
Path _book() => Path()
  ..moveTo(13, 50)..quadraticBezierTo(22.5, 45, 32, 49.5)..quadraticBezierTo(41.5, 45, 51, 50)
  ..moveTo(13, 54.5)..quadraticBezierTo(22.5, 49.5, 32, 54)..quadraticBezierTo(41.5, 49.5, 51, 54.5);

Paint _stroke(Color c, double w) => Paint()..color = c..style = PaintingStyle.stroke..strokeWidth = w..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
Paint _leather(Rect r) => Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF232323), Color(0xFF141414), Color(0xFF0A0A0A)], stops: [0, .55, 1]).createShader(r);
Paint _sheen(Rect r) => Paint()..shader = RadialGradient(center: const Alignment(-.4, -.6), radius: .9, colors: [Colors.white.withValues(alpha: .07), Colors.white.withValues(alpha: 0)]).createShader(r);

/// Blind deboss: a lit lower lip, then the pressed-in shape.
void _deboss(Canvas c, Path p, {double dy = .7, Color lit = _lit, Color base = _pressed, double? stroke}) {
  c.save(); c.translate(0, dy);
  c.drawPath(p, stroke == null ? (Paint()..color = lit) : _stroke(lit, stroke));
  c.restore();
  c.drawPath(p, stroke == null ? (Paint()..color = base) : _stroke(base, stroke));
}

/// One-colour mark (nav icon, small use). [concept] defaults to [blackBookConcept].
void paintBlackBookMono(Canvas c, Color col, {int concept = blackBookConcept, bool small = false}) {
  final fill = Paint()..color = col;
  switch (concept) {
    case 4 when small: // optical version for <= 32 dp: one band cut, bigger eye, thicker ring
      c.drawPath(_eo([_rect(13, 5, 38, 54, 4.5), _rect(18.4, 5, 2.2, 54), _rect(44.6, 5, 2.2, 54), _almond(21.4, 43.6, 30, 13), _almond(25.2, 39.8, 30, 19.6), _circle(32.5, 30, 3.7), _circle(32.5, 30, 1.7)]), fill);
    case 4:
      c.drawPath(_eo([_rect(13, 5, 38, 54, 4.5), _rect(18.6, 5, 1.8, 54), _rect(40.8, 5, 1.7, 54), _rect(46.2, 5, 1.7, 54), _almond(20.9, 40.3, 30, 15.5), _almond(23.4, 37.8, 30, 20.5), _circle(30.6, 30, 3.3), _circle(30.6, 30, 1.4)]), fill);
    case 2:
      c.drawCircle(const Offset(32, 32), 27.5, _stroke(col, 3));
      c.save(); c.translate(32, 32); c.scale(.82); c.translate(-32, -32); c.drawPath(_bb(), _stroke(col, 4.2)); c.restore();
    case 3:
      c.drawPath(_eye(), _stroke(col, 3.4));
      c.drawPath(_eo([_cog(32, 29, 8.6, 6.8, 10), _circle(32, 29, 3)]), fill);
      c.drawPath(_book(), _stroke(col, 3));
    default:
      c.drawPath(_eo([_rect(13, 5, 38, 54, 4.5), _rect(18.6, 5, 1.8, 54), _rect(40.8, 5, 1.7, 54), _rect(46.2, 5, 1.7, 54), _cog(30.6, 30, 9.4, 7.5), _circle(30.6, 30, 3.6)]), fill);
  }
}

/// Full-colour mark.
void paintBlackBook(Canvas c, {int concept = blackBookConcept}) {
  switch (concept) {
    case 2:
      final r = Rect.fromCircle(center: const Offset(32, 32), radius: 29.5);
      c.drawOval(r, _leather(r)); c.drawOval(r, _sheen(r));
      c.drawCircle(const Offset(32, 32), 26.4, _stroke(bbAmber.withValues(alpha: .9), .7));
      _deboss(c, _bb(), base: const Color(0xFF090909), stroke: 3);
      c.drawCircle(const Offset(32, 30), 1.35, Paint()..color = bbAmber);
    case 3:
      const r = Rect.fromLTWH(2, 2, 60, 60); final rr = RRect.fromRectAndRadius(r, const Radius.circular(15));
      c.drawRRect(rr, _leather(r)); c.drawRRect(rr, _sheen(r));
      _deboss(c, _eye(), base: const Color(0xFF090909), stroke: 2);
      final cg = _cog(32, 29, 8.2, 6.6, 10);
      c.drawPath(cg, Paint()..color = const Color(0xFF181818)); c.drawPath(cg, _stroke(bbAmber, .7)..strokeCap = StrokeCap.butt);
      c.drawPath(_keyhole(32, 28.2, 1.5, .7, 1.2, 4.1), Paint()..color = const Color(0xFF050505));
      _deboss(c, _book(), dy: .6, base: const Color(0xFF090909), stroke: 1.6);
    default:
      final eye = concept == 4;
      c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(15, 6.5, 37.5, 51), const Radius.circular(3.5)), Paint()..color = const Color(0xFF3B3832));
      final r = const Rect.fromLTWH(13, 5, 38, 54), rr = RRect.fromRectAndRadius(r, const Radius.circular(4.5));
      c.drawRRect(rr, _leather(r)); c.drawRRect(rr, _sheen(r));
      c.drawPath(Path()..moveTo(13, 9.5)..arcToPoint(const Offset(17.5, 5), radius: const Radius.circular(4.5))..lineTo(19, 5)..lineTo(19, 59)..lineTo(17.5, 59)..arcToPoint(const Offset(13, 54.5), radius: const Radius.circular(4.5))..close(), Paint()..color = Colors.black.withValues(alpha: .45));
      c.drawLine(const Offset(19.4, 5.6), const Offset(19.4, 58.4), Paint()..color = Colors.black.withValues(alpha: .7)..strokeWidth = .8);
      c.drawLine(const Offset(20.1, 5.6), const Offset(20.1, 58.4), Paint()..color = const Color(0xFF2F2F2F)..strokeWidth = .45);
      if (eye) {
        _deboss(c, _almond(20.5, 41.5, 30, 19), base: const Color(0xFF090909), stroke: 1.5);
        final cg = _cog(31, 30, 4.4, 3.55, 10);
        c.drawPath(cg, Paint()..color = const Color(0xFF0D0D0D));
        c.drawPath(cg, _stroke(bbAmber.withValues(alpha: .6), .45)..strokeCap = StrokeCap.butt);
        c.drawPath(_keyhole(31, 29.4, 1.0, .45, .8, 2.6), Paint()..color = bbAmber.withValues(alpha: .8));
      } else {
        _deboss(c, _eo([_cog(31, 30, 8.6, 6.9), _circle(31, 30, 3.3)]));
        c.drawPath(_keyhole(31, 29.2, 1.25, .55, .95, 3.4), Paint()..color = bbAmber.withValues(alpha: .85));
      }
      c.drawRect(const Rect.fromLTWH(42.3, 3.6, .8, 56.8), Paint()..color = Colors.black.withValues(alpha: .55));
      c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(43, 3.4, 2.4, 57.2), const Radius.circular(1.1)), Paint()
        ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF8A5D00), bbAmber, Color(0xFFE9A200), Color(0xFF8A5D00)], stops: [0, .07, .93, 1]).createShader(const Rect.fromLTWH(43, 3.4, 2.4, 57.2)));
  }
}

class _MarkPainter extends CustomPainter {
  final Color? mono;
  final int concept;
  final bool small;
  _MarkPainter(this.mono, this.concept, {this.small = false});
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 64, s.height / 64);
    mono == null ? paintBlackBook(c, concept: concept) : paintBlackBookMono(c, mono!, concept: concept, small: small);
  }
  @override
  bool shouldRepaint(_MarkPainter o) => o.mono != mono || o.concept != concept || o.small != small;
}

/// Monochrome Black Book icon. Takes size and colour from the surrounding IconTheme (so the nav bar's selected/unselected colours apply).
class BlackBookIcon extends StatelessWidget {
  final double? size;
  final Color? color;
  final int concept;
  const BlackBookIcon({super.key, this.size, this.color, this.concept = blackBookConcept});
  @override
  Widget build(BuildContext c) {
    final t = IconTheme.of(c), s = size ?? t.size ?? 24;
    return ExcludeSemantics(child: SizedBox.square(dimension: s, child: CustomPaint(painter: _MarkPainter(color ?? t.color ?? Colors.white, concept, small: s <= 32))));
  }
}

/// Full-colour Black Book mark.
class BlackBookMark extends StatelessWidget {
  final double size;
  final int concept;
  const BlackBookMark({super.key, this.size = 64, this.concept = blackBookConcept});
  @override
  Widget build(BuildContext c) => Semantics(label: 'Black Book', image: true, child: SizedBox.square(dimension: size, child: CustomPaint(painter: _MarkPainter(null, concept))));
}

/// Hero backdrop: matte black cover with fine grain, a large blind-debossed mark and a thin amber elastic band.
class BlackBookBackdrop extends StatelessWidget {
  final int concept;
  const BlackBookBackdrop({super.key, this.concept = blackBookConcept});
  @override
  Widget build(BuildContext c) => IgnorePointer(child: CustomPaint(painter: _BackdropPainter(concept)));
}

class _BackdropPainter extends CustomPainter {
  final int concept;
  _BackdropPainter(this.concept);
  @override
  void paint(Canvas c, Size s) {
    final r = Offset.zero & s;
    c.drawRect(r, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1F1F1F), Color(0xFF121212), Color(0xFF0A0A0A)], stops: [0, .5, 1]).createShader(r));
    // grain: deterministic speckle, barely there
    final rnd = math.Random(13), g1 = Paint()..color = Colors.white.withValues(alpha: .025), g2 = Paint()..color = Colors.black.withValues(alpha: .18);
    for (var i = 0; i < (s.width * s.height / 90).clamp(0, 6000).toInt(); i++) {
      c.drawRect(Rect.fromLTWH(rnd.nextDouble() * s.width, rnd.nextDouble() * s.height, 1, 1), i.isEven ? g1 : g2);
    }
    c.drawRect(r, Paint()..shader = RadialGradient(center: const Alignment(-.7, -.9), radius: 1.1, colors: [Colors.white.withValues(alpha: .06), Colors.transparent]).createShader(r));
    // large blind deboss of the mark's emblem, low contrast, at the right
    final m = s.height * .9;
    c.save();
    c.translate(s.width - m * .78, s.height * .05);
    c.scale(m / 64);
    final emblem = switch (concept) {
      2 => null,
      3 => null,
      4 => null,
      _ => _eo([_cog(32, 32, 20, 16, 8), _circle(32, 32, 7.5)]),
    };
    if (emblem != null) {
      _deboss(c, emblem, dy: .35, lit: const Color(0xFF232323), base: const Color(0xFF0C0C0C));
      c.drawPath(_keyhole(32, 30.4, 2.6, 1.1, 2.0, 7), Paint()..color = bbAmber.withValues(alpha: .35));
    } else if (concept == 4) {
      _deboss(c, _almond(6, 58, 32, 6), dy: .35, lit: const Color(0xFF232323), base: const Color(0xFF0C0C0C), stroke: 2.2);
      final cg = _cog(32, 32, 10.5, 8.5, 10);
      _deboss(c, cg, dy: .3, lit: const Color(0xFF202020), base: const Color(0xFF0E0E0E));
      c.drawPath(cg, _stroke(bbAmber.withValues(alpha: .22), .5)..strokeCap = StrokeCap.butt);
      c.drawPath(_keyhole(32, 31, 2.2, 1, 1.7, 6), Paint()..color = bbAmber.withValues(alpha: .3));
    } else if (concept == 2) {
      _deboss(c, _bb(), dy: .35, lit: const Color(0xFF232323), base: const Color(0xFF0C0C0C), stroke: 3);
    } else {
      _deboss(c, _eye(), dy: .35, lit: const Color(0xFF232323), base: const Color(0xFF0C0C0C), stroke: 2);
    }
    c.restore();
    // elastic band
    final bx = s.width - 26.0;
    c.drawRect(Rect.fromLTWH(bx - 1.5, 0, 1.5, s.height), Paint()..color = Colors.black.withValues(alpha: .5));
    c.drawRect(Rect.fromLTWH(bx, 0, 4, s.height), Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF8A5D00), bbAmber, Color(0xFFE9A200), Color(0xFF8A5D00)], stops: [0, .1, .9, 1]).createShader(Rect.fromLTWH(bx, 0, 4, s.height)));
  }
  @override
  bool shouldRepaint(_BackdropPainter o) => o.concept != concept;
}

/// Brand lockup in the app bar's title slot: the mark, a wordmark and a tiny tagline (no extra height).
/// v2.14 Home: "Black Book" / FOR MAINTENANCE ENGINEERS. v2.15 every tab: the tab's name / BLACK BOOK.
/// Scales down rather than overflowing at large text sizes.
class BrandLockup extends StatelessWidget {
  final double mark;
  final String title, tagline;
  const BrandLockup({super.key, this.mark = 34, this.title = appName, this.tagline = 'MAINTENANCE ENGINEERS'});
  bool get _home => title == appName;
  @override
  Widget build(BuildContext c) {
    final fg = Theme.of(c).colorScheme.onSurface;
    return Semantics(
        header: true,
        label: _home ? appName : '$title, $appName',
        excludeSemantics: true,
        // v2.18: fixed sizes on every tab (no scale-to-fit), so the mark, title and tagline never change size;
        // a long word fades at the edge instead.
        child: Row(key: _home ? const Key('brand_lockup') : Key('brand_lockup_$title'), mainAxisSize: MainAxisSize.min, children: [
          DecoratedBox(
              key: const Key('brand_mark'),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), boxShadow: [BoxShadow(color: bbAmber.withValues(alpha: .18), blurRadius: 14, spreadRadius: -2)]),
              child: BlackBookMark(size: mark)),
          const SizedBox(width: 10),
          // v2.31.5: the words shrink slightly only when they truly don't fit (e.g. a wide phone font), never cut off;
          // the mark stays the same size on every tab.
          Flexible(
              child: MediaQuery.withNoTextScaling(
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, key: _home ? const Key('brand_wordmark') : Key('brand_wordmark_$title'), maxLines: 1, softWrap: false, style: TextStyle(color: fg, fontSize: 21, fontWeight: FontWeight.w900, letterSpacing: -.3, height: 1.0)),
            const SizedBox(height: 3),
            Row(key: const Key('brand_tagline'), mainAxisSize: MainAxisSize.min, children: [
              Container(width: 12, height: 1.2, color: bbAmber.withValues(alpha: .8)),
              const SizedBox(width: 5),
              Text(tagline, maxLines: 1, softWrap: false, style: TextStyle(color: bbAmber.withValues(alpha: .9), fontSize: 8, fontWeight: FontWeight.w800, letterSpacing: 1.3, height: 1.0)),
            ]),
          ])))),
        ]));
  }
}

/// An app bar bottom (e.g. a TabBar) with the brand rule underneath.
class RuledBottom extends StatelessWidget implements PreferredSizeWidget {
  final PreferredSizeWidget child;
  const RuledBottom(this.child, {super.key});
  @override
  Size get preferredSize => Size.fromHeight(child.preferredSize.height + 1);
  @override
  Widget build(BuildContext c) => Column(mainAxisSize: MainAxisSize.min, children: [child, const BrandRule()]);
}

/// A 1 px amber hairline that fades out to the right; under every tab's app bar.
class BrandRule extends StatelessWidget implements PreferredSizeWidget {
  const BrandRule({super.key});
  @override
  Size get preferredSize => const Size.fromHeight(1);
  @override
  Widget build(BuildContext c) => Container(height: 1, decoration: BoxDecoration(gradient: LinearGradient(colors: [bbAmber.withValues(alpha: .55), bbAmber.withValues(alpha: .12), Colors.transparent], stops: const [0, .45, 1])));
}
