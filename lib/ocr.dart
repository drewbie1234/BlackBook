import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'app_camera.dart' show takeOnePhoto;
import 'ds.dart';
import 'main.dart' show bar;
import 'ocr_crop_math.dart';
import 'ocr_image.dart';
import 'ocr_native.dart' if (dart.library.js_interop) 'ocr_web.dart';

/// Sample label, offered on web only (DEMO).
const demoLabel = 'assets/demo/label_demo.jpg';

/// Web only: DEMO text standing in for on-device OCR. kIsWeb is the only way here.
const _webDemoLines = ['DEMO BEARINGS LTD', 'Deep groove ball bearing', 'Part No: 6204-2RS', 'RS 123-4567 Qty 1', 'Loc: Stores A1-03'];

const _hints = {
  'partNo': 'part number', 'location': 'location', 'description': 'description', 'serial': 'serial number', 'model': 'model', 'text': 'text',
};

/// Small scan icon for the end of a text field. Fills [t] with the chosen text.
Widget scanButton(BuildContext c, TextEditingController t, {String kind = 'text', VoidCallback? onFilled}) => IconButton(
    key: Key('scan_$kind'),
    tooltip: 'Scan ${_hints[kind] ?? 'text'} with the camera',
    visualDensity: VisualDensity.compact,
    icon: Icon(Icons.document_scanner_outlined, size: 22, color: Theme.of(c).colorScheme.primary),
    onPressed: () async {
      final v = await scanText(c, kind: kind);
      if (v == null) return;
      t.text = v;
      t.selection = TextSelection.collapsed(offset: v.length);
      onFilled?.call();
    });

/// Photo (camera or gallery) -> crop -> on-device OCR -> pick/edit. Returns the text.
Future<String?> scanText(BuildContext c, {String kind = 'text'}) async {
  final src = await showAppSheet<String>(
      context: c,
      title: 'Scan ${_hints[kind] ?? 'text'}',
      builder: (_) => ListView(shrinkWrap: true, children: [
            ListCard(icon: Icons.photo_camera, color: AppColors.accent, title: 'Take a photo', subtitle: 'Get close and keep the label flat and sharp', onTap: () => Navigator.pop(c, 'cam')),
            ListCard(icon: Icons.photo_library, color: AppColors.ref, title: 'Choose from gallery', onTap: () => Navigator.pop(c, 'gal')),
            if (kIsWeb) ListCard(icon: Icons.label, color: AppColors.warn, title: 'DEMO label (web preview)', subtitle: 'Sample image for trying the flow', onTap: () => Navigator.pop(c, 'demo')),
            const SizedBox(height: Space.s),
          ]));
  if (src == null || !c.mounted) return null;
  Uint8List? bytes;
  if (src == 'demo') {
    bytes = (await rootBundle.load(demoLabel)).buffer.asUint8List();
  } else if (src == 'cam') {
    final p = await takeOnePhoto(c); // v2.36.1: in-app camera
    if (p == null) return null;
    bytes = p.bytes ?? (p.asset != null ? (await rootBundle.load(p.asset!)).buffer.asUint8List() : null);
    if (bytes == null) return null;
  } else {
    try {
      final x = await ImagePicker().pickImage(source: src == 'cam' ? ImageSource.camera : ImageSource.gallery, requestFullMetadata: false);
      if (x == null) return null;
      bytes = await x.readAsBytes();
    } catch (e) {
      if (c.mounted) snack(c, 'Couldn\'t open the ${src == 'cam' ? 'camera' : 'gallery'}: $e');
      return null;
    }
  }
  if (!c.mounted) return null;
  return Navigator.push<String>(c, MaterialPageRoute(fullscreenDialog: true, builder: (_) => CropScreen(bytes: bytes, kind: kind)));
}

/// Ranks recognised lines into likely candidates for a field kind.
List<String> candidates(List<String> lines, String kind) {
  final label = RegExp(r'^\s*(part\s*(no|number)\.?|p/?n|loc(ation)?|bin|rs(\s*stock)?(\s*no)?|serial(\s*no)?|s/?n|model|desc(ription)?)\s*[:#.]?\s*', caseSensitive: false);
  final primary = <String>[], rest = <String>[];
  void add(List<String> to, String s) {
    s = s.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (s.length >= 2 && !primary.contains(s) && !rest.contains(s)) to.add(s);
  }
  for (final l in lines) {
    final m = label.firstMatch(l);
    final key = m?.group(1)?.toLowerCase() ?? '';
    final value = m == null ? l : l.substring(m.end);
    final codes = RegExp(r'[A-Za-z0-9][A-Za-z0-9./\-]*\d[A-Za-z0-9./\-]*').allMatches(value).map((x) => x.group(0)!).where((x) => x.length >= 3);
    switch (kind) {
      case 'partNo' || 'serial' || 'model':
        if (key.startsWith('p') || key.startsWith('s') || key.startsWith('model')) { for (final x in codes) { add(primary, x); } }
        for (final x in codes) { add(rest, x); }
      case 'location':
        if (key.startsWith('loc') || key == 'bin' || RegExp(r'stores|shelf|rack|bay|drawer|bin|cabinet', caseSensitive: false).hasMatch(value)) add(primary, value);
      case 'description':
        if (codes.isEmpty || value.split(' ').length >= 3) add(primary, value);
      default:
        add(primary, value);
    }
    add(rest, value);
  }
  if (kind == 'description') primary.sort((a, b) => b.length.compareTo(a.length));
  return [...primary, ...rest].take(10).toList();
}


/// Full-screen crop: resize the box by its corners, pinch/pan the photo underneath to aim.
class CropScreen extends StatefulWidget {
  final Uint8List? bytes;
  final String? asset;
  final String kind;
  const CropScreen({super.key, this.bytes, this.asset, this.kind = 'text'});
  @override
  State<CropScreen> createState() => _CropState();
}

class _CropState extends State<CropScreen> {
  Uint8List? bytes;
  Prepared? prep;
  Object? error;
  final tc = TransformationController();
  Rect? box;
  Size? vp;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      bytes = widget.bytes ?? (await rootBundle.load(widget.asset!)).buffer.asUint8List();
      final p = await preparePhoto(bytes!);
      if (mounted) setState(() => prep = p);
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  void _initBox(Size v) {
    if (box != null && vp == v) return;
    vp = v;
    final f = containRect(v, Size(prep!.width.toDouble(), prep!.height.toDouble()));
    box = Rect.fromCenter(center: f.center, width: f.width * 0.8, height: (f.height * 0.25).clamp(64, f.height));
  }

  void _drag(int corner, Offset d) => setState(() {
        const min = 48.0;
        var b = box!;
        final v = vp!;
        double cl(double x, double lo, double hi) => x < lo ? lo : (x > hi ? hi : x);
        switch (corner) {
          case 0: b = Rect.fromLTRB(cl(b.left + d.dx, 0, b.right - min), cl(b.top + d.dy, 0, b.bottom - min), b.right, b.bottom);
          case 1: b = Rect.fromLTRB(b.left, cl(b.top + d.dy, 0, b.bottom - min), cl(b.right + d.dx, b.left + min, v.width), b.bottom);
          case 2: b = Rect.fromLTRB(cl(b.left + d.dx, 0, b.right - min), b.top, b.right, cl(b.bottom + d.dy, b.top + min, v.height));
          default: b = Rect.fromLTRB(b.left, b.top, cl(b.right + d.dx, b.left + min, v.width), cl(b.bottom + d.dy, b.top + min, v.height));
        }
        box = b;
      });

  Future<void> _confirm() async {
    final r = viewToImage(box!, tc.value, vp!, Size(prep!.width.toDouble(), prep!.height.toDouble()));
    if (r.width < 8 || r.height < 8) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The box is outside the photo – move it over the text')));
      return;
    }
    final v = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => OcrResultScreen(bytes: bytes!, rect: r, kind: widget.kind)));
    if (v != null && mounted) Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext c) {
    final hint = _hints[widget.kind] ?? 'text';
    return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: Text('Box the $hint'), actions: [
          if (prep != null) IconButton(tooltip: 'Reset zoom', icon: const Icon(Icons.zoom_out_map), onPressed: () => setState(() => tc.value = Matrix4.identity())),
        ]),
        body: Column(children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
              child: Row(children: [
                const Icon(Icons.crop, color: AppColors.accent, size: 20),
                const SizedBox(width: Space.s),
                Expanded(child: Text('Drag the corners round the $hint only. Pinch the photo to zoom in.', style: const TextStyle(color: Colors.white70))),
              ])),
          Expanded(
              child: error != null
                  ? Center(child: Padding(padding: const EdgeInsets.all(Space.l), child: Text('Couldn\'t open this photo.\n$error', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white))))
                  : prep == null
                      ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(), SizedBox(height: Space.m), Text('Preparing photo…', style: TextStyle(color: Colors.white70))]))
                      : LayoutBuilder(builder: (_, k) {
                          final v = Size(k.maxWidth, k.maxHeight);
                          _initBox(v);
                          final b = box!;
                          Widget handle(int i, Offset p) => Positioned(
                              left: p.dx - 24,
                              top: p.dy - 24,
                              child: GestureDetector(
                                  key: Key('crop_handle_$i'),
                                  behavior: HitTestBehavior.opaque,
                                  onPanUpdate: (d) => _drag(i, d.delta),
                                  child: const SizedBox(width: 48, height: 48, child: Center(child: _Knob()))));
                          return Stack(children: [
                            InteractiveViewer(
                                transformationController: tc,
                                minScale: 1,
                                maxScale: 8,
                                child: SizedBox(width: v.width, height: v.height, child: Image.memory(prep!.preview, fit: BoxFit.contain, gaplessPlayback: true))),
                            IgnorePointer(child: CustomPaint(size: v, painter: _BoxPainter(b))),
                            handle(0, b.topLeft), handle(1, b.topRight), handle(2, b.bottomLeft), handle(3, b.bottomRight),
                          ]);
                        })),
          SafeArea(
              top: false,
              child: Padding(
                  padding: const EdgeInsets.all(Space.m),
                  child: PrimaryButton('Read text', key: const Key('crop_confirm'), icon: Icons.document_scanner, onPressed: prep == null ? null : _confirm))),
        ]));
  }
}

class _Knob extends StatelessWidget {
  const _Knob();
  @override
  Widget build(BuildContext c) => Container(width: 22, height: 22, decoration: BoxDecoration(color: AppColors.accent, shape: BoxShape.circle, border: Border.all(color: Colors.black, width: 2)));
}

class _BoxPainter extends CustomPainter {
  final Rect r;
  _BoxPainter(this.r);
  @override
  void paint(Canvas cv, Size s) {
    final dim = Path()..addRect(Offset.zero & s)..addRect(r)..fillType = PathFillType.evenOdd;
    cv.drawPath(dim, Paint()..color = Colors.black.withValues(alpha: 0.6));
    cv.drawRect(r, Paint()..style = PaintingStyle.stroke..strokeWidth = 2.5..color = AppColors.accent);
    final g = Paint()..color = Colors.white24..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      cv.drawLine(Offset(r.left + r.width * i / 3, r.top), Offset(r.left + r.width * i / 3, r.bottom), g);
      cv.drawLine(Offset(r.left, r.top + r.height * i / 3), Offset(r.right, r.top + r.height * i / 3), g);
    }
  }
  @override
  bool shouldRepaint(covariant _BoxPainter o) => o.r != r;
}

/// Crops the original, enhances it, runs on-device OCR on the crop only, then lets you pick/edit.
class OcrResultScreen extends StatefulWidget {
  final Uint8List? bytes;
  final String? asset;
  final Rect rect;
  final String kind;
  const OcrResultScreen({super.key, this.bytes, this.asset, required this.rect, this.kind = 'text'});
  @override
  State<OcrResultScreen> createState() => _ResultState();
}

enum _Phase { working, downloading, error, done }

class _ResultState extends State<OcrResultScreen> {
  _Phase phase = _Phase.working;
  Uint8List? crop;
  List<String> lines = [];
  String? err;
  int tries = 0;
  Timer? retry;
  final out = TextEditingController();

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    retry?.cancel();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() { if (phase != _Phase.downloading) phase = _Phase.working; err = null; });
    try {
      final b = widget.bytes ?? (await rootBundle.load(widget.asset!)).buffer.asUint8List();
      crop ??= await cropForOcr(b, [widget.rect.left, widget.rect.top, widget.rect.right, widget.rect.bottom]);
      final List<String> r;
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 500));
        r = _webDemoLines;
      } else {
        r = await runOcr(crop!);
      }
      if (!mounted) return;
      final cs = candidates(r, widget.kind);
      setState(() {
        lines = r;
        phase = _Phase.done;
        out.text = r.length == 1 ? r.first : (cs.isNotEmpty ? cs.first : '');
      });
    } on OcrModelDownloading {
      if (!mounted) return;
      setState(() => phase = _Phase.downloading);
      if (++tries < 30) retry = Timer(const Duration(seconds: 4), _run);
    } catch (e) {
      if (mounted) setState(() { phase = _Phase.error; err = '$e'; });
    }
  }

  @override
  Widget build(BuildContext c) {
    final hint = _hints[widget.kind] ?? 'text';
    final chips = <String>{...candidates(lines, widget.kind), ...lines}.toList();
    final scheme = Theme.of(c).colorScheme;
    return Scaffold(
        appBar: bar('Scanned $hint'),
        body: ListView(padding: const EdgeInsets.all(Space.l), children: [
          if (kIsWeb) const Padding(padding: EdgeInsets.only(bottom: Space.m), child: Banner2('DEMO – the web preview shows sample text. On the phone the box is read on-device.', icon: Icons.science)),
          if (crop != null)
            ClipRRect(borderRadius: BorderRadius.circular(Radii.m), child: Container(color: Colors.white, constraints: const BoxConstraints(maxHeight: 160), child: Image.memory(crop!, fit: BoxFit.contain))),
          const SizedBox(height: Space.m),
          switch (phase) {
            _Phase.working => const _Status(Icons.document_scanner, 'Reading the text…', spinner: true),
            _Phase.downloading => Column(children: [
                const _Status(Icons.cloud_download, 'Getting the text model from Google Play services. First time only – this can take a minute on Wi-Fi.', spinner: true),
                if (tries >= 30) SecondaryButton('Try again', icon: Icons.refresh, onPressed: () { tries = 0; _run(); }),
              ]),
            _Phase.error => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _Status(Icons.error_outline, friendlyOcrError(err ?? ''), color: AppColors.danger),
                Theme(
                    data: Theme.of(c).copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                        key: const Key('ocr_details'),
                        tilePadding: EdgeInsets.zero,
                        title: const Text('Show details', style: TextStyle(fontSize: 14)),
                        children: [SelectableText(err ?? '', style: TextStyle(fontSize: 11, fontFamily: 'monospace', color: scheme.outline))])),
                SecondaryButton('Try again', key: const Key('ocr_retry'), icon: Icons.refresh, onPressed: _run),
              ]),
            _Phase.done => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (lines.isEmpty) const _Status(Icons.search_off, 'No text found. Go back and box the text more tightly, or retake the photo closer.'),
                if (chips.length > 1) ...[
                  const SectionLabel('Tap to use', icon: Icons.touch_app),
                  Wrap(spacing: Space.s, runSpacing: Space.s, children: [
                    for (final x in chips)
                      ChoiceChip(key: Key('cand_$x'), label: Text(x, style: const TextStyle(fontWeight: FontWeight.w700)), selected: out.text == x, selectedColor: AppColors.accent.withValues(alpha: 0.35), onSelected: (_) => setState(() => out.text = x)),
                  ]),
                  const SizedBox(height: Space.m),
                ],
                TextField(key: const Key('ocr_text'), controller: out, minLines: 1, maxLines: 4, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: 'Recognised text (edit if needed)', prefixIcon: Icon(Icons.edit_note, color: scheme.primary))),
              ]),
          },
        ]),
        bottomNavigationBar: SafeArea(
            child: Padding(
                padding: const EdgeInsets.all(Space.m),
                child: Row(children: [
                  Expanded(child: SecondaryButton('Re-crop', icon: Icons.crop, onPressed: () => Navigator.pop(c))),
                  const SizedBox(width: Space.s),
                  Expanded(flex: 2, child: PrimaryButton('Use', key: const Key('ocr_use'), icon: Icons.check, onPressed: phase == _Phase.done && out.text.trim().isNotEmpty ? () => Navigator.pop(c, out.text.trim()) : null)),
                ]))));
  }
}

class _Status extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool spinner;
  final Color? color;
  const _Status(this.icon, this.text, {this.spinner = false, this.color});
  @override
  Widget build(BuildContext c) => Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.m),
      child: Row(children: [
        spinner ? const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)) : Icon(icon, size: 28, color: color ?? AppColors.accent),
        const SizedBox(width: Space.m),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 15))),
      ]));
}


/// Short, plain message for an OCR failure; the raw error goes under "Show details".
String friendlyOcrError(String e) {
  final l = e.toLowerCase();
  if (l.contains('network') || l.contains('unavailable') || l.contains('play services') || l.contains('gms')) {
    return 'The text reader needs Google Play services. Check it is up to date and you are online for the first scan, then try again.';
  }
  if (l.contains('jpeg') || l.contains('not written') || l.contains('format')) return 'The cropped photo couldn\'t be saved for reading. Try again, or retake the photo.';
  return 'The text reader couldn\'t read this crop. Try again, or box the text more tightly.';
}

/// Release smoke test (build with --dart-define=SMOKE=ocr): reads the demo label on-device
/// through the real crop + ML Kit path and logs the result to logcat.
Future<void> ocrSmoke() async {
  final b = (await rootBundle.load(demoLabel)).buffer.asUint8List();
  final crop = await cropForOcr(b, [100, 250, 640, 330]);
  for (var i = 0; i < 40; i++) {
    try {
      final r = await runOcr(crop);
      debugPrint('OCR_SMOKE_OK ${r.join(' | ')}');
      return;
    } on OcrModelDownloading {
      debugPrint('OCR_SMOKE_DOWNLOADING $i');
      await Future.delayed(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('OCR_SMOKE_FAIL $e');
      return;
    }
  }
  debugPrint('OCR_SMOKE_FAIL model never arrived');
}
