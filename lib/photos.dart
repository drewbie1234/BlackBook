// Black Book photos: thumbnails, full-screen viewer (pinch-zoom, pan, swipe) and markup editor.
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'media_export.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';
import 'app_camera.dart' show takeOnePhoto;
import 'crew_drop.dart' show sendToCrew, photoPayload;
import 'data.dart';
import 'ds.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

/// The one shared photo tile (v2.9 standard tap behaviour, app-wide):
/// * single tap – the photo enlarges in place within its container (whole photo, not cropped); single tap again shrinks it;
/// * double tap – full-screen viewer (zoom, markup, swipe); double tap in the viewer closes it.
class PhotoThumb extends StatefulWidget {
  final List<Photo> photos;
  final int index;
  final double size;
  final VoidCallback? onChanged;
  final String? badge;
  final void Function(Photo original, Photo copy)? onSaved;
  /// Vault media: the viewer warns before exporting.
  final bool sensitive;
  const PhotoThumb(this.photos, this.index, {super.key, this.size = 72, this.onChanged, this.badge, this.onSaved, this.sensitive = false});
  @override
  State<PhotoThumb> createState() => _PhotoThumbState();
}

class _PhotoThumbState extends State<PhotoThumb> {
  bool expanded = false;
  @override
  Widget build(BuildContext c) {
    final p = widget.photos[widget.index];
    return Padding(
        padding: const EdgeInsets.all(3),
        child: LayoutBuilder(builder: (_, box) {
          final fill = !widget.size.isFinite; // already as big as its container: tap toggles crop / whole photo
          final w = fill ? double.infinity : expanded ? (box.maxWidth.isFinite ? box.maxWidth : 360.0).clamp(widget.size, 520.0) : widget.size;
          final h = fill ? double.infinity : expanded ? w * 0.75 : widget.size;
          return GestureDetector(
              key: Key('thumb_${widget.index}'),
              onTap: () => setState(() => expanded = !expanded),
              onDoubleTap: () { setState(() => expanded = false); openViewer(c, widget.photos, widget.index, onChanged: widget.onChanged, onSaved: widget.onSaved, sensitive: widget.sensitive); },
              child: ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.s),
                  child: AnimatedContainer(
                      key: Key(expanded ? 'thumb_expanded_${widget.index}' : 'thumb_small_${widget.index}'),
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOut,
                      width: w,
                      height: h,
                      color: expanded ? Colors.black : null,
                      child: Stack(fit: StackFit.expand, children: [
                        Image(image: expanded ? p.cover : p.thumb, fit: expanded ? BoxFit.contain : BoxFit.cover, errorBuilder: (_, _, _) => const ColoredBox(color: Colors.blueGrey, child: Icon(Icons.image))),
                        if (widget.badge != null && !expanded)
                          Positioned(right: 3, bottom: 3, child: Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1), decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(6)), child: Text(widget.badge!, style: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.bold)))),
                        if (expanded) const Positioned(right: 6, top: 6, child: Icon(Icons.close_fullscreen, size: 18, color: Colors.white70)),
                      ]))));
        }));
  }
}

/// A row of thumbnails. Used on job steps and hub sections.
Future<void> openViewer(BuildContext c, List<Photo> photos, int index, {VoidCallback? onChanged, void Function(Photo, Photo)? onSaved, bool sensitive = false}) =>
    Navigator.of(c, rootNavigator: true).push(MaterialPageRoute(builder: (_) => PhotoViewer(photos: photos, index: index, onChanged: onChanged, onSaved: onSaved, sensitive: sensitive)));

class PhotoViewer extends StatefulWidget {
  final List<Photo> photos;
  final int index;
  final VoidCallback? onChanged;
  /// Called after a marked-up copy is saved, when [photos] is a derived list (e.g. all photos of a job).
  final void Function(Photo original, Photo copy)? onSaved;
  /// Vault media: export asks first (the gallery copy isn't encrypted).
  final bool sensitive;
  const PhotoViewer({super.key, required this.photos, this.index = 0, this.onChanged, this.onSaved, this.sensitive = false});
  @override
  State<PhotoViewer> createState() => _ViewerState();
}

class _ViewerState extends State<PhotoViewer> {
  late int i = widget.index;
  late final pc = PageController(initialPage: widget.index);
  @override
  Widget build(BuildContext c) {
    final p = widget.photos;
    return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
            backgroundColor: Colors.black, foregroundColor: Colors.white,
            leading: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(c)),
            title: Text('${i + 1} / ${p.length}${p[i].label.isEmpty ? '' : '  ·  ${p[i].label}'}', style: const TextStyle(fontSize: 16)),
            actions: [
              IconButton(key: const Key('viewer_share'), tooltip: 'Share', icon: const Icon(Icons.share), onPressed: () => sharePhotos(c, [p[i]])),
              if (!widget.sensitive) IconButton(key: const Key('viewer_crew'), tooltip: 'Send to team', icon: const Icon(Icons.group_add), onPressed: () => sendToCrew(c, photoPayload(p[i]))),
              IconButton(key: const Key('viewer_export'), tooltip: 'Export to gallery', icon: const Icon(Icons.save_alt), onPressed: () => exportToGallery(c, [p[i]], sensitive: widget.sensitive)),
              FilledButton.tonalIcon(
                  key: const Key('edit_photo'),
                  onPressed: () async {
                    final out = await Navigator.push<Photo>(c, MaterialPageRoute(builder: (_) => MarkupEditor(photo: p[i])));
                    if (out == null) return;
                    final orig = p[i];
                    setState(() => p.insert(i + 1, out));
                    widget.onSaved?.call(orig, out);
                    widget.onChanged?.call();
                    pc.jumpToPage(i + 1);
                  },
                  icon: const Icon(Icons.edit),
                  label: const Text('Edit')),
              const SizedBox(width: 8),
            ]),
        body: PageView.builder(
            controller: pc,
            itemCount: p.length,
            onPageChanged: (v) => setState(() => i = v),
            itemBuilder: (_, k) => GestureDetector(key: Key('viewer_page_$k'), onDoubleTap: () => Navigator.pop(c), child: InteractiveViewer(minScale: 1, maxScale: 6, child: Center(child: Image(image: p[k].image, fit: BoxFit.contain))))),
        bottomNavigationBar: p.length < 2
            ? null
            : SafeArea(
                child: SizedBox(
                    height: 72,
                    child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.all(6), children: [
                      for (var k = 0; k < p.length; k++)
                        GestureDetector(
                            onTap: () => pc.animateToPage(k, duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
                            child: Container(
                                margin: const EdgeInsets.symmetric(horizontal: 3),
                                decoration: BoxDecoration(border: Border.all(color: k == i ? AppColors.accent : Colors.transparent, width: 3), borderRadius: BorderRadius.circular(6)),
                                child: Image(image: p[k].thumb, width: 56, height: 56, fit: BoxFit.cover))),
                    ]))));
  }
}

// ---------------- Markup editor ----------------
enum Tool { pen, arrow, circle, rect, text }

class Mark {
  final Tool tool;
  final Color color;
  final double width;
  final List<Offset> pts;
  String text;
  Mark(this.tool, this.color, this.width, this.pts, {this.text = ''});
}

class MarkupEditor extends StatefulWidget {
  final Photo photo;
  final bool demoMarks;
  const MarkupEditor({super.key, required this.photo, this.demoMarks = false});
  @override
  State<MarkupEditor> createState() => _MarkupState();
}

class _MarkupState extends State<MarkupEditor> {
  final marks = <Mark>[], redo = <Mark>[];
  final boundary = GlobalKey();
  Tool tool = Tool.pen;
  Color color = Colors.redAccent;
  double width = 6;
  double ratio = 4 / 3;
  bool saving = false;
  static const colours = [Colors.redAccent, AppColors.accent, Colors.lightGreenAccent, Colors.lightBlueAccent, Colors.white, Colors.black];
  static const widths = [3.0, 6.0, 12.0];

  @override
  void initState() {
    super.initState();
    if (widget.demoMarks) {
      marks.addAll([
        Mark(Tool.circle, Colors.redAccent, 6, [const Offset(130, 160), const Offset(250, 260)]),
        Mark(Tool.arrow, AppColors.accent, 6, [const Offset(40, 60), const Offset(125, 150)]),
        Mark(Tool.rect, Colors.lightGreenAccent, 3, [const Offset(20, 230), const Offset(110, 300)]),
        Mark(Tool.text, Colors.white, 6, [const Offset(30, 40)], text: 'Check this guide'),
        Mark(Tool.pen, Colors.lightBlueAccent, 6, [for (var k = 0; k < 30; k++) Offset(280 + k * 3.0, 80 + 20 * math.sin(k / 4))]),
      ]);
    }
    widget.photo.image.resolve(const ImageConfiguration()).addListener(ImageStreamListener((info, _) {
      if (mounted) setState(() => ratio = info.image.width / info.image.height);
    }));
  }

  Future<void> _save() async {
    setState(() => saving = true);
    final ro = boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await ro.toImage(pixelRatio: 2);
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    if (!mounted) return;
    final base = widget.photo.label.replaceAll(RegExp(r' · marked up v\d+$'), '');
    final v = RegExp(r'v(\d+)$').firstMatch(widget.photo.label)?.group(1);
    Navigator.pop(context, Photo(bytes: bd!.buffer.asUint8List(), label: '$base · marked up v${(int.tryParse(v ?? '1') ?? 1) + 1}'));
  }

  Future<void> _text(Offset at) async {
    final t = TextEditingController();
    final s = await showPanelDialog<String>(
        context: context,
        builder: (d) => PanelDialog(title: const Text('Label'), content: TextField(controller: t, autofocus: true), actions: [
              TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(d, t.text), child: const Text('Add')),
            ]));
    if (s == null || s.trim().isEmpty) return;
    setState(() {
      marks.add(Mark(Tool.text, color, width, [at], text: s.trim()));
      redo.clear();
    });
  }

  Widget _toolBtn(Tool t, IconData i, String tip) => IconButton(
      key: Key('tool_${t.name}'),
      tooltip: tip,
      isSelected: tool == t,
      style: IconButton.styleFrom(minimumSize: const Size(48, 48), backgroundColor: tool == t ? AppColors.accent : null, foregroundColor: tool == t ? Colors.black : Colors.white),
      onPressed: () => setState(() => tool = t),
      icon: Icon(i));

  @override
  Widget build(BuildContext c) => Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
          backgroundColor: Colors.black, foregroundColor: Colors.white,
          title: const Text('Mark up'),
          actions: [
            IconButton(tooltip: 'Undo', onPressed: marks.isEmpty ? null : () => setState(() => redo.add(marks.removeLast())), icon: const Icon(Icons.undo)),
            IconButton(tooltip: 'Redo', onPressed: redo.isEmpty ? null : () => setState(() => marks.add(redo.removeLast())), icon: const Icon(Icons.redo)),
            Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilledButton.icon(key: const Key('save_markup'), onPressed: saving ? null : _save, icon: const Icon(Icons.save), label: const Text('Save copy'))),
          ]),
      body: Column(children: [
        Expanded(
            child: Center(
                child: AspectRatio(
                    aspectRatio: ratio,
                    child: GestureDetector(
                        onTapUp: tool == Tool.text ? (d) => _text(d.localPosition) : null,
                        onPanStart: tool == Tool.text ? null : (d) => setState(() { marks.add(Mark(tool, color, width, [d.localPosition, d.localPosition])); redo.clear(); }),
                        onPanUpdate: tool == Tool.text ? null : (d) => setState(() => tool == Tool.pen ? marks.last.pts.add(d.localPosition) : marks.last.pts[1] = d.localPosition),
                        child: RepaintBoundary(
                            key: boundary,
                            child: Stack(fit: StackFit.expand, children: [
                              Image(image: widget.photo.image, fit: BoxFit.fill),
                              CustomPaint(painter: MarkPainter(marks)),
                            ])))))),
        Container(
            color: const Color(0xFF1A1A1A),
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
            child: SafeArea(
                top: false,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    _toolBtn(Tool.pen, Icons.edit, 'Pen'),
                    _toolBtn(Tool.arrow, Icons.north_east, 'Arrow'),
                    _toolBtn(Tool.circle, Icons.circle_outlined, 'Circle'),
                    _toolBtn(Tool.rect, Icons.crop_square, 'Rectangle'),
                    _toolBtn(Tool.text, Icons.text_fields, 'Text'),
                  ]),
                  Row(children: [
                    for (final col in colours)
                      GestureDetector(
                          onTap: () => setState(() => color = col),
                          child: Container(
                              width: 36, height: 36, margin: const EdgeInsets.all(3),
                              decoration: BoxDecoration(color: col, shape: BoxShape.circle, border: Border.all(color: col == color ? Colors.white : Colors.white24, width: col == color ? 4 : 1)))),
                    const Spacer(),
                    for (final w in widths)
                      InkWell(
                          onTap: () => setState(() => width = w),
                          child: Container(
                              width: 40, height: 44, alignment: Alignment.center,
                              decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: w == width ? AppColors.accent : Colors.transparent, width: 2)),
                              child: Container(width: 24, height: w, color: Colors.white))),
                  ]),
                ]))),
      ]));
}

class MarkPainter extends CustomPainter {
  final List<Mark> marks;
  MarkPainter(this.marks);
  @override
  void paint(Canvas c, Size z) {
    for (final m in marks) {
      final p = Paint()..color = m.color..strokeWidth = m.width..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round..style = PaintingStyle.stroke;
      final a = m.pts.first, b = m.pts.last;
      switch (m.tool) {
        case Tool.pen:
          final path = Path()..moveTo(a.dx, a.dy);
          for (final q in m.pts.skip(1)) {
            path.lineTo(q.dx, q.dy);
          }
          c.drawPath(path, p);
        case Tool.arrow:
          c.drawLine(a, b, p);
          final ang = math.atan2(b.dy - a.dy, b.dx - a.dx);
          final h = 14 + m.width * 2;
          for (final s in [-0.5, 0.5]) {
            c.drawLine(b, b - Offset(math.cos(ang + s), math.sin(ang + s)) * h, p);
          }
        case Tool.circle:
          c.drawOval(Rect.fromPoints(a, b), p);
        case Tool.rect:
          c.drawRect(Rect.fromPoints(a, b), p);
        case Tool.text:
          final tp = TextPainter(
              text: TextSpan(text: m.text, style: TextStyle(color: m.color, fontSize: 14 + m.width * 1.5, fontWeight: FontWeight.w800, shadows: const [Shadow(blurRadius: 3, color: Colors.black)])),
              textDirection: TextDirection.ltr)
            ..layout();
          tp.paint(c, a - Offset(0, tp.height / 2));
      }
    }
  }
  @override
  bool shouldRepaint(_) => true;
}

// ---------------- Camera (quick capture) ----------------
/// Takes a photo (phone camera; DEMO photo on web/emulator), then offers markup.
/// Returns the saved [Photo], or null.
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});
  @override
  State<CameraScreen> createState() => _CamState();
}

class _CamState extends State<CameraScreen> {
  bool reminder = true;
  Photo? shot;
  Future<void> shoot() async {
    Photo? p;
    try {
      p = await takeOnePhoto(context); // v2.36.1: in-app camera
      if (p == null) return;
    } catch (_) {}
    p ??= demo(demoPhotoNames[DateTime.now().second % demoPhotoNames.length], 'DEMO photo (no camera)');
    if (mounted) setState(() => shot = p);
  }
  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: AppBar(title: Text(shot == null ? 'Camera' : 'Photo')),
      body: Column(children: [
        if (reminder) const Banner2('Photos are fine. Avoid capturing company part information or data.', icon: Icons.info),
        Expanded(
            child: shot != null
                ? InteractiveViewer(child: Center(child: Image(image: shot!.image)))
                : Container(color: Colors.black, child: const Center(child: Icon(Icons.camera_alt, size: 96, color: Colors.white54)))),
        Padding(
            padding: const EdgeInsets.all(12),
            child: shot != null
                ? Row(children: [
                    Expanded(child: OutlinedButton.icon(onPressed: () async {
                      final out = await Navigator.push<Photo>(c, MaterialPageRoute(builder: (_) => MarkupEditor(photo: shot!)));
                      if (out != null) setState(() => shot = out);
                    }, icon: const Icon(Icons.edit), label: oneLine('Mark up'))),
                    const SizedBox(width: 8),
                    Expanded(child: FilledButton.icon(onPressed: () => Navigator.pop(c, shot), icon: const Icon(Icons.check), label: const Text('Save'))),
                  ])
                : FilledButton.icon(key: const Key('shutter'), onPressed: () { reminder = false; shoot(); }, icon: const Icon(Icons.camera), label: const Text('Take photo'))),
      ]));
}


/// THE photo chooser: Camera / Gallery (+ demo photos). Used everywhere a photo is added.
/// Returns null when cancelled; a Photo with label 'none' when [allowRemove] and removed.
Future<Photo?> pickPhoto(BuildContext c, {String title = 'Add a photo', bool allowRemove = false, bool demos = true, bool sensitive = false}) async {
  final v = await showAppSheet<Object>(
      context: c,
      title: title,
      builder: (_) => ListView(shrinkWrap: true, children: [
            ListCard(key: const Key('photo_camera'), icon: Icons.photo_camera, color: AppColors.accent, title: 'Camera', subtitle: 'Avoid capturing company part data', onTap: () => Navigator.pop(c, 'cam')),
            ListCard(key: const Key('photo_gallery'), icon: Icons.photo_library, color: AppColors.ref, title: 'Gallery', onTap: () => Navigator.pop(c, 'gal')),
            if (allowRemove) ListCard(icon: Icons.hide_image, color: AppColors.danger, title: 'Remove photo', onTap: () => Navigator.pop(c, 'none')),
            if (demos) ...[
              const SectionLabel('Demo photos', icon: Icons.photo),
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.l),
                  child: Wrap(spacing: Space.s, runSpacing: Space.s, children: [
                    for (final n in demoPhotoNames)
                      InkWell(key: Key('demo_$n'), onTap: () => Navigator.pop(c, n), child: ClipRRect(borderRadius: BorderRadius.circular(Radii.m), child: Image.asset('assets/demo/$n.jpg', width: 64, height: 64, fit: BoxFit.cover))),
                  ])),
            ],
            const SizedBox(height: Space.l),
          ]));
  if (v == null) return null;
  if (v == 'none') return Photo(asset: '', label: 'none');
  if (v == 'cam' && c.mounted) return takeOnePhoto(c, sensitive: sensitive); // v2.36.1: in-app camera
  if (v == 'cam' || v == 'gal') {
    try {
      final x = await ImagePicker().pickImage(source: v == 'cam' ? ImageSource.camera : ImageSource.gallery, imageQuality: 75, maxWidth: 2000);
      if (x == null) return null;
      final ph = Photo(bytes: await x.readAsBytes(), label: v == 'cam' ? 'Photo' : 'Gallery photo');
      if (v == 'cam') autoGallery(ph, sensitive: sensitive);
      return ph;
    } catch (e) {
      if (kIsWeb) return demo(demoPhotoNames.first, 'DEMO photo (web)');
      if (c.mounted) snack(c, 'Couldn\'t open the ${v == 'cam' ? 'camera' : 'gallery'}');
      return null;
    }
  }
  return demo(v as String);
}
