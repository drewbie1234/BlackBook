// v2.9.2 PDF markup: strokes anchored to pages (page-normalised coordinates, so they stay put at any zoom),
// pen / highlighter / eraser, colours and sizes, undo/redo, JSON annotation layer, and the Draw-mode pointer layer.
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

enum MarkTool { pen, highlighter, eraser }

/// One stroke. [pts] are 0..1 of the page width/height; [w] is the line width as a fraction of the page width.
class Stroke {
  final int page;
  final List<Offset> pts;
  final Color color;
  final double w;
  final bool highlight;
  Stroke(this.page, this.pts, this.color, this.w, {this.highlight = false});
  Map<String, dynamic> toJson() => {'p': page, 'c': color.toARGB32(), 'w': w, 'h': highlight, 'xy': [for (final o in pts) ...[_r(o.dx), _r(o.dy)]]};
  static double _r(double v) => (v * 10000).roundToDouble() / 10000;
  factory Stroke.fromJson(Map j) {
    final xy = (j['xy'] as List).cast<num>();
    return Stroke(j['p'] as int, [for (var i = 0; i + 1 < xy.length; i += 2) Offset(xy[i].toDouble(), xy[i + 1].toDouble())], Color(j['c'] as int), (j['w'] as num).toDouble(), highlight: j['h'] == true);
  }
}

/// All markup for one document, with undo/redo of adds and erases.
class Markup extends ChangeNotifier {
  final strokes = <Stroke>[];
  final _undo = <(bool add, List<Stroke> s)>[], _redo = <(bool add, List<Stroke> s)>[];
  bool dirty = false;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  Iterable<Stroke> onPage(int p) => strokes.where((s) => s.page == p);

  void add(Stroke s) { strokes.add(s); _undo.add((true, [s])); _redo.clear(); _changed(); }
  void erase(List<Stroke> l) {
    if (l.isEmpty) return;
    strokes.removeWhere(l.contains);
    _undo.add((false, l));
    _redo.clear();
    _changed();
  }
  void undo() { if (_undo.isEmpty) return; final a = _undo.removeLast(); _apply(a, invert: true); _redo.add(a); _changed(); }
  void redo() { if (_redo.isEmpty) return; final a = _redo.removeLast(); _apply(a, invert: false); _undo.add(a); _changed(); }
  void _apply((bool, List<Stroke>) a, {required bool invert}) {
    final add = a.$1 != invert;
    if (add) { strokes.addAll(a.$2); } else { strokes.removeWhere(a.$2.contains); }
  }
  void clearAll() => erase([...strokes]);
  /// Live eraser preview: hide strokes now, [restore] them (cancel) or [erase] them (commit) when the finger lifts.
  void hideTemp(List<Stroke> l) { strokes.removeWhere(l.contains); notifyListeners(); }
  void restore(List<Stroke> l) { strokes.addAll(l); notifyListeners(); }
  void _changed() { dirty = true; notifyListeners(); }

  /// Strokes on [page] passing within [r] (page-width fraction; y is scaled by [aspect] = height/width).
  List<Stroke> hit(int page, Offset p, double r, double aspect) {
    // work in page-width units so x and y are scaled alike
    Offset u(Offset o) => Offset(o.dx, o.dy * aspect);
    double segDist(Offset a, Offset b, Offset x) {
      final ab = b - a, t = ab.distanceSquared == 0 ? 0.0 : (((x - a).dx * ab.dx + (x - a).dy * ab.dy) / ab.distanceSquared).clamp(0.0, 1.0);
      return (a + ab * t - x).distance;
    }
    final x = u(p);
    return [
      for (final s in onPage(page))
        if (s.pts.length == 1 ? (u(s.pts.first) - x).distance <= r + s.w / 2 : [for (var i = 0; i + 1 < s.pts.length; i++) segDist(u(s.pts[i]), u(s.pts[i + 1]), x)].reduce(math.min) <= r + s.w / 2) s
    ];
  }

  List<Map<String, dynamic>> toJson() => [for (final s in strokes) s.toJson()];
  void load(List l) { strokes..clear()..addAll([for (final j in l) Stroke.fromJson(j as Map)]); _undo.clear(); _redo.clear(); dirty = false; notifyListeners(); }
}

/// Paints the strokes of one page into a box of the page's size (any zoom).
class MarkupPainter extends CustomPainter {
  final Markup m;
  final int page;
  final Stroke? live;
  MarkupPainter(this.m, this.page, {this.live}) : super(repaint: m);
  @override
  void paint(Canvas c, Size size) {
    for (final s in [...m.onPage(page), if (live != null && live!.page == page) live!]) { paintStroke(c, s, size); }
  }
  @override
  bool shouldRepaint(MarkupPainter o) => o.live != live || o.page != page || o.m != m;
}

void paintStroke(Canvas c, Stroke s, Size size) {
  final paint = Paint()
    ..color = s.highlight ? s.color.withValues(alpha: 0.35) : s.color
    ..strokeWidth = math.max(0.6, s.w * size.width)
    ..style = PaintingStyle.stroke
    ..strokeCap = s.highlight ? StrokeCap.square : StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..blendMode = s.highlight ? BlendMode.multiply : BlendMode.srcOver;
  final p = [for (final o in s.pts) Offset(o.dx * size.width, o.dy * size.height)];
  if (p.length == 1) { c.drawCircle(p.first, paint.strokeWidth / 2, paint..style = PaintingStyle.fill); return; }
  final path = Path()..moveTo(p.first.dx, p.first.dy);
  for (var i = 1; i < p.length - 1; i++) {
    final mid = Offset((p[i].dx + p[i + 1].dx) / 2, (p[i].dy + p[i + 1].dy) / 2);
    path.quadraticBezierTo(p[i].dx, p[i].dy, mid.dx, mid.dy);
  }
  path.lineTo(p.last.dx, p.last.dy);
  c.drawPath(path, paint);
}

/// Where a viewer-local point lands: page number, page-normalised point, page aspect (h/w) and on-screen page width.
typedef PageHit = ({int page, Offset norm, double aspect, double screenWidth});

/// Draw-mode pointer layer, placed over the viewer.
/// * One finger (or the S Pen) draws / erases. Once a stylus has been seen, only the stylus draws and one finger pans.
/// * Two fingers always pinch-zoom and pan (reported through [onTransform]); a stroke started by the first finger is dropped.
class DrawLayer extends StatefulWidget {
  final Markup markup;
  final MarkTool tool;
  final Color color;
  final double width; // page-width fraction
  final PageHit? Function(Offset local) hitPage;
  /// Pinch / pan: move the content so [from] goes to [to], scaled by [scale] around it.
  final void Function(Offset from, Offset to, double scale) onTransform;
  final ValueChanged<Stroke?>? onLive;
  final ValueChanged<bool>? onStylus;
  const DrawLayer({super.key, required this.markup, required this.tool, required this.color, required this.width, required this.hitPage, required this.onTransform, this.onLive, this.onStylus});
  @override
  State<DrawLayer> createState() => DrawLayerState();
}

class DrawLayerState extends State<DrawLayer> {
  final _down = <int, Offset>{};
  final _kind = <int, PointerDeviceKind>{};
  int? _drawPtr;
  Stroke? _live;
  final _erased = <Stroke>[];
  bool stylus = false;
  Offset? _lastFocal;
  double? _lastSpan;

  bool _drawer(PointerDeviceKind k) => stylus ? k == PointerDeviceKind.stylus || k == PointerDeviceKind.invertedStylus : true;
  List<int> get _fingers => [for (final e in _down.keys) if (!(stylus && _drawer(_kind[e]!))) e];

  void _setLive(Stroke? s) { _live = s; widget.onLive?.call(s); }

  void _onDown(PointerDownEvent e) {
    if ((e.kind == PointerDeviceKind.stylus || e.kind == PointerDeviceKind.invertedStylus) && !stylus) { stylus = true; widget.onStylus?.call(true); }
    _down[e.pointer] = e.localPosition;
    _kind[e.pointer] = e.kind;
    final touches = _down.length;
    if (_drawPtr == null && _drawer(e.kind) && (stylus || touches == 1)) {
      _drawPtr = e.pointer;
      _start(e.localPosition, eraser: widget.tool == MarkTool.eraser || e.kind == PointerDeviceKind.invertedStylus);
    } else if (!stylus && touches >= 2 && _drawPtr != null) {
      _cancel(); // second finger: this is a pinch / pan, not a stroke
    }
    _resetGesture();
  }

  void _start(Offset local, {required bool eraser}) {
    final h = widget.hitPage(local);
    if (h == null) return;
    if (eraser) { _eraseAt(local); return; }
    final hl = widget.tool == MarkTool.highlighter;
    _setLive(Stroke(h.page, [h.norm], widget.color, hl ? widget.width * 3 : widget.width, highlight: hl));
  }

  void _eraseAt(Offset local) {
    final h = widget.hitPage(local);
    if (h == null) return;
    final r = 14 / h.screenWidth; // ~14 px on screen at any zoom
    final hit = widget.markup.hit(h.page, h.norm, r, h.aspect).where((s) => !_erased.contains(s)).toList();
    if (hit.isEmpty) return;
    _erased.addAll(hit);
    widget.markup.hideTemp(hit); // shown immediately; recorded as one undo step on lift
  }

  void _cancel() {
    if (_erased.isNotEmpty) { widget.markup.restore([..._erased]); _erased.clear(); }
    _setLive(null);
    _drawPtr = null;
  }

  void _resetGesture() { _lastFocal = null; _lastSpan = null; }

  void _onMove(PointerMoveEvent e) {
    if (!_down.containsKey(e.pointer)) return;
    _down[e.pointer] = e.localPosition;
    if (e.pointer == _drawPtr) {
      final l = _live;
      if (l != null) {
        final h = widget.hitPage(e.localPosition);
        if (h != null && h.page == l.page) { l.pts.add(h.norm); _setLive(l); setState(() {}); }
      } else if (widget.tool == MarkTool.eraser || _kind[e.pointer] == PointerDeviceKind.invertedStylus) {
        _eraseAt(e.localPosition);
      }
      return;
    }
    final f = _fingers;
    if (f.isEmpty || (!stylus && _drawPtr != null)) return;
    final pts = [for (final k in f) _down[k]!];
    final focal = pts.reduce((a, b) => a + b) / pts.length.toDouble();
    final span = pts.length < 2 ? null : (pts[0] - pts[1]).distance;
    if (_lastFocal != null) {
      final s = span != null && _lastSpan != null && _lastSpan! > 0 ? span / _lastSpan! : 1.0;
      widget.onTransform(_lastFocal!, focal, s);
    }
    _lastFocal = focal;
    _lastSpan = span;
  }

  void _onUp(PointerEvent e) {
    final was = _drawPtr == e.pointer;
    _down.remove(e.pointer);
    _kind.remove(e.pointer);
    if (was) {
      final l = _live;
      if (l != null && e is PointerUpEvent) widget.markup.add(l);
      if (_erased.isNotEmpty) {
        final l2 = [..._erased];
        _erased.clear();
        widget.markup.strokes.addAll(l2); // put back, then erase as one undoable step
        widget.markup.erase(l2);
      }
      if (e is PointerCancelEvent) _cancel();
      _setLive(null);
      _drawPtr = null;
    }
    _resetGesture();
  }

  @override
  Widget build(BuildContext c) => Listener(
      key: const Key('draw_layer'),
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: _onUp,
      child: const SizedBox.expand());
}

/// Flattens one rendered page image plus its strokes into a PNG-ready image.
Future<ui.Image> flattenPage(ui.Image page, Iterable<Stroke> strokes) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  final size = Size(page.width.toDouble(), page.height.toDouble());
  c.drawImage(page, Offset.zero, Paint());
  for (final s in strokes) { paintStroke(c, s, size); }
  return rec.endRecording().toImage(page.width, page.height);
}
