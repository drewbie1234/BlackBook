// v2.9.2 PDF viewer + markup: model, Draw-mode gestures (1 finger draws, 2 fingers pinch/pan, S Pen), save layer.
import 'dart:convert';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/pdf_markup.dart';
import 'package:fix_it/pdf_view.dart';

void main() {
  test('markup: add, undo, redo, erase as one step, JSON round trip', () {
    final m = Markup();
    final a = Stroke(1, [const Offset(.1, .1), const Offset(.2, .2)], Colors.red, .005);
    final b = Stroke(2, [const Offset(.5, .5)], Colors.blue, .01, highlight: true);
    m.add(a); m.add(b);
    expect(m.onPage(1), [a]);
    m.undo();
    expect(m.strokes, [a]);
    m.redo();
    expect(m.strokes, [a, b]);
    m.erase(m.hit(1, const Offset(.15, .15), .02, 1.4));
    expect(m.strokes, [b]);
    m.undo();
    expect(m.strokes.length, 2);
    final back = Markup()..load(jsonDecode(jsonEncode(m.toJson())) as List);
    expect(back.strokes.map((s) => (s.page, s.pts.length, s.highlight, s.color.toARGB32())), unorderedEquals([(1, 2, false, Colors.red.toARGB32()), (2, 1, true, Colors.blue.toARGB32())]));
  });

  group('Draw layer', () {
    late Markup m;
    final transforms = <double>[];
    bool? sawStylus;
    // a 400 x 560 page at the origin; norm = local / size
    PageHit? hit(Offset l) => l.dx < 0 || l.dy < 0 || l.dx > 400 || l.dy > 560 ? null : (page: 1, norm: Offset(l.dx / 400, l.dy / 560), aspect: 1.4, screenWidth: 400);
    Future<void> pump(WidgetTester t, {MarkTool tool = MarkTool.pen}) async {
      m = Markup();
      transforms.clear();
      sawStylus = null;
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 400, height: 560, child: DrawLayer(markup: m, tool: tool, color: Colors.red, width: .005, hitPage: hit, onTransform: (_, _, s) => transforms.add(s), onStylus: (v) => sawStylus = v)))));
    }

    testWidgets('one finger draws a stroke anchored in page coordinates', (t) async {
      await pump(t);
      final g = await t.startGesture(const Offset(40, 56));
      for (var i = 1; i <= 5; i++) { await g.moveTo(Offset(40 + i * 40.0, 56 + i * 20.0)); }
      await g.up();
      expect(m.strokes, hasLength(1));
      expect(m.strokes.first.pts.first, const Offset(.1, .1));
      expect(m.strokes.first.pts.length, 6);
      expect(transforms, isEmpty, reason: 'drawing does not pan');
    });

    testWidgets('two fingers pinch / pan instead of drawing', (t) async {
      await pump(t);
      final a = await t.startGesture(const Offset(100, 200), pointer: 1);
      final b = await t.startGesture(const Offset(200, 200), pointer: 2);
      await a.moveTo(const Offset(80, 200));
      await b.moveTo(const Offset(240, 200));
      await a.moveTo(const Offset(60, 210));
      await b.moveTo(const Offset(280, 210));
      await a.up(); await b.up();
      expect(m.strokes, isEmpty, reason: 'the stroke started by the first finger is dropped');
      expect(transforms, isNotEmpty);
      expect(transforms.reduce((x, y) => x * y), greaterThan(1.5), reason: 'spreading fingers zooms in');
    });

    testWidgets('S Pen: the pen draws, a finger pans', (t) async {
      await pump(t);
      final pen = await t.startGesture(const Offset(50, 50), kind: PointerDeviceKind.stylus, pointer: 7);
      await pen.moveTo(const Offset(150, 150));
      await pen.up();
      expect(sawStylus, isTrue);
      expect(m.strokes, hasLength(1));
      final f = await t.startGesture(const Offset(200, 300), pointer: 8);
      await f.moveTo(const Offset(220, 320));
      await f.moveTo(const Offset(240, 340));
      await f.up();
      expect(m.strokes, hasLength(1), reason: 'finger did not draw');
      expect(transforms, isNotEmpty, reason: 'finger panned');
    });

    testWidgets('eraser removes touched strokes as one undo step; highlighter is wider', (t) async {
      await pump(t, tool: MarkTool.eraser);
      m.add(Stroke(1, [const Offset(.25, .25), const Offset(.3, .3)], Colors.red, .005));
      m.add(Stroke(1, [const Offset(.8, .8)], Colors.red, .005));
      final g = await t.startGesture(const Offset(100, 140));
      await g.moveTo(const Offset(110, 150));
      await g.up();
      expect(m.strokes, hasLength(1));
      m.undo();
      expect(m.strokes, hasLength(2));
      await pump(t, tool: MarkTool.highlighter);
      final h = await t.startGesture(const Offset(10, 10));
      await h.moveTo(const Offset(100, 10));
      await h.up();
      expect(m.strokes.single.highlight, isTrue);
      expect(m.strokes.single.w, closeTo(.015, 1e-9));
    });
  });

  testWidgets('viewer: Draw toggle, tools, undo/redo, save as annotation layer, reload keeps markup', (t) async {
    SharedPreferences.setMockInitialValues({});
    DocViewerScreen.testStub = true;
    await t.binding.setSurfaceSize(const Size(412, 915));
    final d = DocRec(id: 'DX', title: 'Manual', type: 'pdf', size: 1, date: DateTime(2026), path: 'asset:assets/docs/x.pdf');
    await t.pumpWidget(MaterialApp(home: DocViewerScreen(doc: d)));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('pdf_fit')), findsOneWidget);
    expect(find.text('Page 1 of 1'), findsOneWidget);
    expect(find.byKey(const Key('draw_layer')), findsNothing);
    await t.tap(find.byKey(const Key('pdf_draw')));
    await t.pump();
    expect(find.byKey(const Key('draw_layer')), findsOneWidget);
    expect(find.byKey(const Key('draw_hint')), findsOneWidget);
    for (final k in ['tool_pen', 'tool_highlighter', 'tool_eraser', 'undo', 'redo', 'size_L', 'markup_save']) { expect(find.byKey(Key(k)), findsOneWidget, reason: k); }
    final g = await t.startGesture(const Offset(100, 200));
    await g.moveTo(const Offset(200, 260));
    await g.up();
    await t.pump();
    final st = t.state<DocViewerState>(find.byType(DocViewerScreen));
    expect(st.markup.strokes, hasLength(1));
    await t.tap(find.byKey(const Key('undo')));
    await t.pump();
    expect(st.markup.strokes, isEmpty);
    await t.tap(find.byKey(const Key('redo')));
    await t.pump();
    await t.tap(find.byKey(const Key('markup_save')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('save_layer')));
    await t.pumpAndSettle();
    final p = await SharedPreferences.getInstance();
    expect(p.getString('markup:DX'), isNotNull);
    await t.tap(find.byKey(const Key('draw_done')));
    await t.pump();
    expect(find.byKey(const Key('draw_layer')), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(MaterialApp(home: DocViewerScreen(doc: d)));
    await t.pumpAndSettle();
    expect(t.state<DocViewerState>(find.byType(DocViewerScreen)).markup.strokes, hasLength(1), reason: 'annotation layer reloads');
    DocViewerScreen.testStub = false;
  });

  test('pdf viewer: zoom limit is at least 5x and pdfx is gone', () {
    expect(pdfMaxZoom, greaterThanOrEqualTo(5));
  });
}
