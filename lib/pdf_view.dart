// v2.9.2 PDF viewer (pdfrx / pdfium): continuous vertical scroll, smooth pinch-zoom to 8x with pages re-rendered at the
// current zoom (text stays sharp), double-tap zoom-to-spot / reset, fit-width / fit-page, page indicator with jump,
// text search, and markup (Draw mode) saved as an annotation layer or as a flattened copy. The original is never changed.
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart' as pp;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'docs.dart';
import 'docs_io.dart' if (dart.library.js_interop) 'docs_io_web.dart' as io;
import 'ds.dart';
import 'main.dart' show bar;
import 'pdf_markup.dart';

const pdfMaxZoom = 8.0;
const penColours = [Color(0xFFE53935), Color(0xFF1E88E5), Color(0xFF43A047), Color(0xFFFB8C00), Color(0xFF212121), Color(0xFFFFEB3B)];
const penSizes = {'S': 0.0025, 'M': 0.005, 'L': 0.01};

class DocViewerScreen extends StatefulWidget {
  /// Test seam: the test VM has no pdfium, so tests show a one-page stand-in instead of the renderer.
  static bool testStub = false;
  final DocRec doc;
  final int page;
  const DocViewerScreen({super.key, required this.doc, this.page = 1});
  @override
  State<DocViewerScreen> createState() => DocViewerState();
}

class DocViewerState extends State<DocViewerScreen> {
  final ctl = PdfViewerController();
  PdfTextSearcher? searcher; // needs an attached controller: created once the viewer is ready
  final markup = Markup();
  final live = ValueNotifier<Stroke?>(null);
  final q = TextEditingController();
  bool draw = false, fitPage = false, searching = false, stylus = false, ready = false;
  MarkTool tool = MarkTool.pen;
  Color colour = penColours.first;
  String size = 'M';
  late int page = widget.page;
  int count = 0;
  String get _key => 'markup:${widget.doc.id}';

  @override
  void initState() {
    super.initState();
    _loadLayer();
    if (DocViewerScreen.testStub) { count = 1; ready = true; }
  }

  void _refresh() { if (mounted) setState(() {}); }

  Future<void> _loadLayer() async {
    final s = (await SharedPreferences.getInstance()).getString(_key);
    if (s != null) { try { markup.load(jsonDecode(s) as List); } catch (_) {} }
  }

  Future<void> saveLayer() async {
    await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(markup.toJson()));
    markup.dirty = false;
    if (mounted) snack(context, 'Markup saved as an annotation layer (the original PDF is unchanged)');
  }

  @override
  void dispose() {
    searcher?.removeListener(_refresh);
    searcher?.dispose();
    markup.dispose();
    live.dispose();
    q.dispose();
    super.dispose();
  }

  // ---------- geometry ----------
  Rect? _pageRect(int n) => DocViewerScreen.testStub ? const Rect.fromLTWH(0, 0, 400, 560) : (ready && n >= 1 && n <= ctl.layout.pageLayouts.length ? ctl.layout.pageLayouts[n - 1] : null);
  Matrix4 get _m => DocViewerScreen.testStub ? Matrix4.identity() : ctl.value;
  double get _zoom => _m.getMaxScaleOnAxis();

  PageHit? hitPage(Offset local) {
    final inv = Matrix4.tryInvert(_m);
    if (inv == null) return null;
    final d = MatrixUtils.transformPoint(inv, local);
    final n = DocViewerScreen.testStub ? 1 : ctl.layout.pageLayouts.indexWhere((r) => r.contains(d)) + 1;
    final r = _pageRect(n);
    if (r == null || !r.contains(d)) return null;
    return (page: n, norm: Offset((d.dx - r.left) / r.width, (d.dy - r.top) / r.height), aspect: r.height / r.width, screenWidth: r.width * _zoom);
  }

  void transform(Offset from, Offset to, double scale) {
    if (DocViewerScreen.testStub || !ready) return;
    final z = _zoom;
    final s = (z * scale).clamp(ctl.minScale, pdfMaxZoom) / z;
    ctl.value = Matrix4.translationValues(to.dx, to.dy, 0) * Matrix4.diagonal3Values(s, s, 1) * Matrix4.translationValues(-from.dx, -from.dy, 0) * ctl.value;
  }

  double _fitWidthZoom() {
    final r = _pageRect(page) ?? _pageRect(1);
    if (r == null || !ready || DocViewerScreen.testStub) return 1;
    return ctl.viewSize.width / (r.width + 16);
  }

  Future<void> fit({bool? toPage}) async {
    if (DocViewerScreen.testStub || !ready) { setState(() => fitPage = toPage ?? fitPage); return; }
    if (toPage != null) setState(() => fitPage = toPage);
    final r = _pageRect(page)!, v = ctl.viewSize;
    final zw = v.width / (r.width + 16), zp = (v.height / (r.height + 16)).clamp(0, zw).toDouble();
    final z = fitPage ? zp : zw;
    final tx = v.width / 2 - r.center.dx * z;
    final ty = fitPage ? v.height / 2 - r.center.dy * z : -(r.top - 8) * z;
    await ctl.goTo(Matrix4.translationValues(tx, ty, 0) * Matrix4.diagonal3Values(z, z, 1));
  }

  bool _onTap(BuildContext c, PdfViewerController _, PdfViewerGeneralTapHandlerDetails d) {
    if (d.type != PdfViewerGeneralTapType.doubleTap || draw) return false;
    final fz = _fitWidthZoom();
    if (_zoom > fz * 1.15) { fit(); } else { ctl.setZoom(d.documentPosition, fz * 2.5); }
    return true;
  }

  Future<void> goTo() async {
    final t = TextEditingController(text: '$page');
    final v = await showPanelDialog<int>(
        context: context,
        builder: (x) => PanelDialog(title: Text('Go to page (1–$count)'), content: TextField(key: const Key('goto_page'), controller: t, autofocus: true, keyboardType: TextInputType.number), actions: [
              TextButton(onPressed: () => Navigator.pop(x), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(x, int.tryParse(t.text)), child: const Text('Go')),
            ]));
    if (v == null || v < 1 || v > count) return;
    setState(() => page = v);
    if (!DocViewerScreen.testStub) await ctl.goToPage(pageNumber: v);
  }

  // ---------- save as a flattened copy ----------
  Future<void> saveCopy() async {
    if (DocViewerScreen.testStub || !ready) return;
    final c = context;
    snack(c, 'Saving a marked-up copy…');
    try {
      final out = pw.Document();
      for (final pg in ctl.document.pages) {
        const k = 2.0; // 144 dpi
        final w = (pg.width * k).round(), h = (pg.height * k).round();
        final im = await pg.render(fullWidth: w.toDouble(), fullHeight: h.toDouble(), width: w, height: h, backgroundColor: 0xFFFFFFFF);
        if (im == null) continue;
        final base = await im.createImage();
        im.dispose();
        final flat = await flattenPage(base, markup.onPage(pg.pageNumber));
        final png = (await flat.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
        base.dispose();
        flat.dispose();
        out.addPage(pw.Page(pageFormat: pp.PdfPageFormat(pg.width, pg.height), margin: pw.EdgeInsets.zero, build: (_) => pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.fill)));
      }
      final d = await DocStore.i.addBytes('${widget.doc.title} (marked up)', 'pdf', await out.save(), tags: [...widget.doc.tags, 'markup']);
      for (final a in widget.doc.assets) { d.assets.add(a); }
      await DocStore.i.save();
      if (c.mounted) snack(c, 'Saved a copy: "${d.title}" (the original is unchanged)');
    } catch (e) {
      if (c.mounted) snack(c, 'Couldn\'t save the copy');
    }
  }

  Future<void> saveMenu() async {
    final v = await showAppSheet<String>(
        context: context,
        title: 'Save markup',
        builder: (x) => Column(mainAxisSize: MainAxisSize.min, children: [
              ListCard(key: const Key('save_layer'), icon: Icons.layers, color: AppColors.accent, title: 'Save as annotation layer', subtitle: 'Shown over the original whenever you open it. Original unchanged.', onTap: () => Navigator.pop(x, 'layer')),
              ListCard(key: const Key('save_copy'), icon: Icons.picture_as_pdf, color: AppColors.danger, title: 'Save as a copy', subtitle: 'New PDF "(marked up)" in Documents with the markup drawn in', onTap: () => Navigator.pop(x, 'copy')),
            ]));
    if (v == 'layer') await saveLayer();
    if (v == 'copy') await saveCopy();
  }

  Future<bool> _leave() async {
    if (!markup.dirty) return true;
    final v = await showAppSheet<String>(
        context: context,
        title: 'Unsaved markup',
        builder: (x) => Column(mainAxisSize: MainAxisSize.min, children: [
              ListCard(key: const Key('leave_save'), icon: Icons.layers, color: AppColors.accent, title: 'Save as annotation layer', onTap: () => Navigator.pop(x, 'save')),
              ListCard(key: const Key('leave_discard'), icon: Icons.delete_outline, color: AppColors.danger, title: 'Discard changes', onTap: () => Navigator.pop(x, 'discard')),
            ]));
    if (v == 'save') await saveLayer();
    return v != null;
  }

  // ---------- UI ----------
  Widget _viewer() {
    final p = widget.doc.path;
    final params = PdfViewerParams(
        sizeDelegateProvider: const PdfViewerSizeDelegateProviderLegacy(maxScale: pdfMaxZoom),
        margin: 8,
        backgroundColor: Colors.black26,
        panEnabled: !draw,
        scaleEnabled: !draw,
        pagePaintCallbacks: [(cv, r, pg) => searcher?.pageTextMatchPaintCallback(cv, r, pg)],
        onGeneralTap: _onTap,
        onViewerReady: (doc, c) => setState(() { ready = true; count = doc.pages.length; searcher ??= PdfTextSearcher(ctl)..addListener(_refresh); }),
        onPageChanged: (n) { if (n != null) setState(() => page = n); },
        pageOverlaysBuilder: (_, rect, pg) => [
              Positioned.fill(child: IgnorePointer(child: ValueListenableBuilder<Stroke?>(valueListenable: live, builder: (_, s, _) => CustomPaint(painter: MarkupPainter(markup, pg.pageNumber, live: s))))),
            ]);
    if (p.startsWith('asset:')) return PdfViewer.asset(p.substring(6), controller: ctl, params: params, initialPageNumber: widget.page);
    if (p.startsWith('web:')) return PdfViewer.data(io.webDocBytesFor(p.substring(4)), sourceName: widget.doc.id, controller: ctl, params: params, initialPageNumber: widget.page);
    return PdfViewer.file(p, controller: ctl, params: params, initialPageNumber: widget.page);
  }

  Widget _stub() => Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
          key: const Key('pdf_stub'),
          width: 400, height: 560,
          child: ColoredBox(color: Colors.white, child: ValueListenableBuilder<Stroke?>(valueListenable: live, builder: (_, s, _) => CustomPaint(painter: MarkupPainter(markup, 1, live: s))))));

  @override
  Widget build(BuildContext c) {
    final d = widget.doc;
    return PopScope(
        canPop: !markup.dirty,
        onPopInvokedWithResult: (did, _) async { if (!did && await _leave() && c.mounted) { markup.dirty = false; Navigator.pop(c); } },
        child: Scaffold(
            appBar: searching ? _searchBar(c) : bar(d.title, actions: [
                  IconButton(key: const Key('pdf_search'), tooltip: 'Search', icon: const Icon(Icons.search), onPressed: () => setState(() => searching = true)),
                  docMenu(c, d, onDeleted: () => Navigator.pop(c)),
                ]),
            body: Stack(children: [
              Positioned.fill(child: DocViewerScreen.testStub ? _stub() : _viewer()),
              if (draw)
                Positioned.fill(
                    child: DrawLayer(
                        markup: markup, tool: tool, color: colour, width: penSizes[size]!,
                        hitPage: hitPage, onTransform: transform,
                        onLive: (s) => live.value = s == null ? null : Stroke(s.page, [...s.pts], s.color, s.w, highlight: s.highlight),
                        onStylus: (v) => setState(() => stylus = v))),
              if (draw) Positioned(top: 8, left: 0, right: 0, child: Center(child: AppChip(stylus ? 'Draw mode · S Pen draws, fingers pan & zoom' : 'Draw mode · 1 finger draws, 2 fingers pan & zoom', key: const Key('draw_hint'), icon: Icons.draw, color: AppColors.accent))),
            ]),
            bottomNavigationBar: SafeArea(child: draw ? _drawBar(c) : _navBar(c))));
  }

  PreferredSizeWidget _searchBar(BuildContext c) => AppBar(
          leading: IconButton(tooltip: 'Close search', icon: const Icon(Icons.close), onPressed: () { searcher?.resetTextSearch(); q.clear(); setState(() => searching = false); }),
          title: TextField(key: const Key('pdf_search_field'), controller: q, autofocus: true, textInputAction: TextInputAction.search, decoration: const InputDecoration(hintText: 'Search this PDF', border: InputBorder.none),
              onSubmitted: (v) { if (v.trim().isNotEmpty) searcher?.startTextSearch(v.trim(), caseInsensitive: true); }),
          actions: [
            if (searcher?.matches.isNotEmpty ?? false) Center(child: Text('${(searcher!.currentIndex ?? 0) + 1}/${searcher!.matches.length}')),
            IconButton(tooltip: 'Previous match', icon: const Icon(Icons.keyboard_arrow_up), onPressed: searcher?.matches.isEmpty ?? true ? null : searcher!.goToPrevMatch),
            IconButton(tooltip: 'Next match', icon: const Icon(Icons.keyboard_arrow_down), onPressed: searcher?.matches.isEmpty ?? true ? null : searcher!.goToNextMatch),
          ]);

  Widget _navBar(BuildContext c) => Padding(
      padding: const EdgeInsets.fromLTRB(Space.m, Space.xs, Space.m, Space.s),
      child: Row(children: [
        IconButton.filledTonal(key: const Key('pdf_fit'), tooltip: fitPage ? 'Fit width' : 'Fit page', iconSize: 26, onPressed: () => fit(toPage: !fitPage), icon: Icon(fitPage ? Icons.fit_screen : Icons.width_full)),
        Expanded(child: TertiaryButton(count == 0 ? 'Loading…' : 'Page $page of $count', key: const Key('pdf_goto'), icon: Icons.find_in_page, onPressed: count == 0 ? null : goTo)),
        FilledButton.tonalIcon(key: const Key('pdf_draw'), onPressed: () => setState(() => draw = true), icon: const Icon(Icons.draw), label: const Text('Draw')),
      ]));

  Widget _drawBar(BuildContext c) {
    final scheme = Theme.of(c).colorScheme;
    Widget toolBtn(MarkTool t, IconData i, String tip) => IconButton(
        key: Key('tool_${t.name}'), tooltip: tip, isSelected: tool == t, iconSize: 26,
        style: IconButton.styleFrom(backgroundColor: tool == t ? scheme.primaryContainer : null), onPressed: () => setState(() => tool = t), icon: Icon(i));
    return Padding(
        padding: const EdgeInsets.fromLTRB(Space.s, Space.xs, Space.s, Space.s),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final k in penColours)
                  GestureDetector(
                      key: Key('colour_${k.toARGB32().toRadixString(16)}'),
                      onTap: () => setState(() { colour = k; if (tool == MarkTool.eraser) tool = MarkTool.pen; }),
                      child: Container(margin: const EdgeInsets.all(5), width: 30, height: 30, decoration: BoxDecoration(color: k, shape: BoxShape.circle, border: Border.all(color: colour == k ? scheme.onSurface : Colors.white24, width: colour == k ? 3 : 1)))),
                const SizedBox(width: Space.s),
                for (final e in penSizes.keys)
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: ChoiceChip(key: Key('size_$e'), label: Text(e), selected: size == e, onSelected: (_) => setState(() => size = e))),
              ])),
          Row(children: [
            toolBtn(MarkTool.pen, Icons.edit, 'Pen'),
            toolBtn(MarkTool.highlighter, Icons.highlight, 'Highlighter'),
            toolBtn(MarkTool.eraser, Icons.auto_fix_normal, 'Eraser'),
            const Spacer(),
            ListenableBuilder(
                listenable: markup,
                builder: (_, _) => Row(children: [
                      IconButton(key: const Key('undo'), tooltip: 'Undo', onPressed: markup.canUndo ? markup.undo : null, icon: const Icon(Icons.undo)),
                      IconButton(key: const Key('redo'), tooltip: 'Redo', onPressed: markup.canRedo ? markup.redo : null, icon: const Icon(Icons.redo)),
                      IconButton(key: const Key('markup_save'), tooltip: 'Save markup', onPressed: markup.strokes.isEmpty && !markup.dirty ? null : saveMenu, icon: const Icon(Icons.save)),
                    ])),
            FilledButton(key: const Key('draw_done'), onPressed: () => setState(() => draw = false), child: const Text('Done')),
          ]),
        ]));
  }
}
