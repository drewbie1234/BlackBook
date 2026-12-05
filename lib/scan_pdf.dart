// v1.8 – Create PDF from images: shared Camera/Gallery chooser (multi), page list with reorder/remove,
// rotate, edge crop and a 'document' enhance (greyscale + contrast), then an A4 PDF saved to the library.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'app_camera.dart' show openAppCamera, CamShot;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'docs.dart';
import 'ds.dart';
import 'main.dart' show bar;

class ScanPage {
  final Uint8List src;
  int quarter = 0; // clockwise quarter turns
  bool enhance = true;
  List<double> crop = [0, 0, 0, 0]; // left, top, right, bottom trim (0–0.45)
  Uint8List? preview;
  ScanPage(this.src);
}

/// Pure page processing (runs in an isolate): orientation, crop, rotate, enhance, resize.
Uint8List processPage((Uint8List, int, bool, List<double>, int) a) {
  final (bytes, quarter, enhance, crop, maxSide) = a;
  var im = img.bakeOrientation(img.decodeImage(bytes)!);
  final l = (im.width * crop[0]).round(), t = (im.height * crop[1]).round();
  final w = (im.width * (1 - crop[0] - crop[2])).round().clamp(16, im.width - l), h = (im.height * (1 - crop[1] - crop[3])).round().clamp(16, im.height - t);
  im = img.copyCrop(im, x: l, y: t, width: w, height: h);
  if (quarter % 4 != 0) im = img.copyRotate(im, angle: 90 * (quarter % 4));
  if (enhance) {
    im = img.grayscale(im);
    im = img.adjustColor(im, contrast: 1.35, brightness: 1.05);
  }
  if (im.width > maxSide || im.height > maxSide) im = im.width >= im.height ? img.copyResize(im, width: maxSide) : img.copyResize(im, height: maxSide);
  return img.encodeJpg(im, quality: 82);
}

/// Builds an A4 PDF with each image fitted inside a 12 mm margin.
Future<Uint8List> buildPdf(List<Uint8List> pages, String title) async {
  final doc = pw.Document(title: title, creator: 'Black Book');
  for (final p in pages) {
    final im = pw.MemoryImage(p);
    doc.addPage(pw.Page(pageFormat: PdfPageFormat.a4, margin: const pw.EdgeInsets.all(12 * PdfPageFormat.mm), build: (_) => pw.Center(child: pw.Image(im, fit: pw.BoxFit.contain))));
  }
  return doc.save();
}

/// Shared chooser, multi-photo: Camera (several in a row) or Gallery (multi-select).
Future<List<Uint8List>> pickPhotos(BuildContext c, {String title = 'Add pages'}) async {
  final v = await showAppSheet<String>(
      context: c,
      title: title,
      builder: (x) => ListView(shrinkWrap: true, children: [
            ListCard(key: const Key('photo_camera'), icon: Icons.photo_camera, color: AppColors.accent, title: 'Camera', subtitle: 'Take several photos one after another', onTap: () => Navigator.pop(x, 'cam')),
            ListCard(key: const Key('photo_gallery'), icon: Icons.photo_library, color: AppColors.ref, title: 'Gallery', subtitle: 'Select several images', onTap: () => Navigator.pop(x, 'gal')),
            if (kIsWeb) ListCard(key: const Key('photo_demo'), icon: Icons.photo, color: AppColors.warn, title: 'DEMO pages (web preview)', onTap: () => Navigator.pop(x, 'demo')),
            const SizedBox(height: Space.l),
          ]));
  if (v == null || !c.mounted) return [];
  if (v == 'demo') return demoPages();
  final out = <Uint8List>[];
  try {
    if (v == 'gal') {
      for (final f in await ImagePicker().pickMultiImage(maxWidth: 2400, imageQuality: 85)) {
        out.add(await f.readAsBytes());
      }
    } else {
      // v2.36.1: in-app camera, one shot per page in the strip
      final r = await openAppCamera(c, multi: true, allowMoveToJob: false, title: 'Pages');
      for (final sh in r?.shots ?? const <CamShot>[]) {
        final b = sh.photo?.bytes;
        if (b != null) out.add(b);
      }
    }
  } catch (_) {
    if (kIsWeb) return demoPages();
    if (c.mounted) snack(c, 'Couldn\'t open the ${v == 'cam' ? 'camera' : 'gallery'}');
  }
  return out;
}

Future<List<Uint8List>> demoPages() async => [for (final n in ['control_panel', 'relay_rack', 'cnc_handwheel']) (await rootBundle.load('assets/demo/$n.jpg')).buffer.asUint8List()];

/// Opens the flow; returns the saved document (already in the library).
Future<DocRec?> createPdfFromImages(BuildContext c, {String? assetId, List<Uint8List>? initial}) async {
  final pages = initial ?? await pickPhotos(c);
  if (pages.isEmpty || !c.mounted) return null;
  return Navigator.push<DocRec>(c, MaterialPageRoute(builder: (_) => ScanPdfScreen(pages: pages, assetId: assetId)));
}

class ScanPdfScreen extends StatefulWidget {
  final List<Uint8List> pages;
  final String? assetId;
  const ScanPdfScreen({super.key, required this.pages, this.assetId});
  @override
  State<ScanPdfScreen> createState() => _ScanPdfState();
}

class _ScanPdfState extends State<ScanPdfScreen> {
  late final pages = [for (final b in widget.pages) ScanPage(b)];
  final title = TextEditingController(text: 'Scan ${DateTime.now().day.toString().padLeft(2, '0')}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().year}');
  bool busy = false;

  @override
  void initState() {
    super.initState();
    for (final p in pages) {
      _refresh(p);
    }
  }

  Future<void> _refresh(ScanPage p) async {
    final b = await compute(processPage, (p.src, p.quarter, p.enhance, p.crop, 700));
    if (mounted) setState(() => p.preview = b);
  }

  Future<void> _crop(ScanPage p) async {
    final v = [...p.crop];
    final ok = await showAppSheet<bool>(
        context: context,
        title: 'Crop edges',
        builder: (x) => StatefulBuilder(
            builder: (x, set) => Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                      height: 200,
                      child: LayoutBuilder(
                          builder: (_, k) => Stack(fit: StackFit.expand, children: [
                                Image.memory(p.src, fit: BoxFit.fill),
                                Positioned(left: k.maxWidth * v[0], top: 200 * v[1], right: k.maxWidth * v[2], bottom: 200 * v[3], child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: AppColors.accent, width: 3)))),
                              ]))),
                  for (final (i, n) in [(0, 'Left'), (1, 'Top'), (2, 'Right'), (3, 'Bottom')])
                    Row(children: [SizedBox(width: 64, child: Text(n)), Expanded(child: Slider(value: v[i], max: 0.45, onChanged: (d) => set(() => v[i] = d)))]),
                  PrimaryButton('Apply crop', icon: Icons.crop, onPressed: () => Navigator.pop(x, true)),
                ]))));
    if (ok == true) {
      p.crop = v;
      _refresh(p);
    }
  }

  Future<void> _create() async {
    if (pages.isEmpty || title.text.trim().isEmpty) return;
    setState(() => busy = true);
    try {
      final out = [for (final p in pages) await compute(processPage, (p.src, p.quarter, p.enhance, p.crop, 1800))];
      final bytes = await buildPdf(out, title.text.trim());
      final d = await DocStore.i.addBytes(title.text.trim(), 'pdf', bytes, assetId: widget.assetId, tags: ['scan']);
      if (!mounted) return;
      Navigator.pop(context, d);
      await openDoc(context, d.title);
    } catch (e) {
      if (mounted) snack(context, 'Couldn\'t create the PDF');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: bar('Create PDF'),
      bottomNavigationBar: SafeArea(
          child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.m),
              child: Row(children: [
                Expanded(child: SecondaryButton('Add pages', key: const Key('scan_add'), icon: Icons.add_a_photo, onPressed: busy ? null : () async {
                  final more = await pickPhotos(c);
                  setState(() => pages.addAll(more.map(ScanPage.new)));
                  for (final p in pages.where((p) => p.preview == null)) {
                    _refresh(p);
                  }
                })),
                const SizedBox(width: Space.s),
                Expanded(child: PrimaryButton(busy ? 'Creating…' : 'Create PDF', key: const Key('scan_create'), icon: Icons.picture_as_pdf, onPressed: busy || pages.isEmpty ? null : _create)),
              ]))),
      body: ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
        HeroHeader(eyebrow: 'Document library · A4 PDF', title: 'Create PDF from images', subtitle: 'Drag to reorder. Rotate, crop or enhance each page.', icon: Icons.document_scanner, color: AppColors.ref, stats: [HeroStat('pages', value: pages.length), HeroStat('enhanced', value: pages.where((p) => p.enhance).length)]),
        Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s), child: TextField(key: const Key('scan_title'), controller: title, decoration: const InputDecoration(labelText: 'Title *', prefixIcon: Icon(Icons.title)))),
        if (pages.isEmpty) const EmptyState('No pages. Tap Add pages.', icon: Icons.document_scanner),
        ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            onReorderItem: (o, n) => setState(() => pages.insert(n, pages.removeAt(o))),
            children: [
              for (var i = 0; i < pages.length; i++)
                Card(
                    key: ObjectKey(pages[i]),
                    margin: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 5),
                    child: Padding(
                        padding: const EdgeInsets.all(Space.s),
                        child: Row(children: [
                          ClipRRect(
                              borderRadius: BorderRadius.circular(Radii.m),
                              child: SizedBox(width: 72, height: 96, child: pages[i].preview == null ? const Center(child: CircularProgressIndicator(strokeWidth: 2)) : Image.memory(pages[i].preview!, fit: BoxFit.cover, gaplessPlayback: true))),
                          const SizedBox(width: Space.m),
                          Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('Page ${i + 1}', style: const TextStyle(fontWeight: FontWeight.w800)),
                            const SizedBox(height: 4),
                            Wrap(spacing: 0, children: [
                              IconButton(tooltip: 'Rotate', icon: const Icon(Icons.rotate_right, size: 20), onPressed: () { pages[i].quarter++; _refresh(pages[i]); }),
                              IconButton(tooltip: 'Crop', icon: const Icon(Icons.crop, size: 20), onPressed: () => _crop(pages[i])),
                              IconButton(tooltip: 'Document enhance', isSelected: pages[i].enhance, icon: const Icon(Icons.auto_fix_off, size: 20), selectedIcon: const Icon(Icons.auto_fix_high, size: 20, color: AppColors.accent), onPressed: () { pages[i].enhance = !pages[i].enhance; _refresh(pages[i]); }),
                              IconButton(tooltip: 'Remove page', icon: const Icon(Icons.delete_outline, size: 20, color: AppColors.danger), onPressed: () => setState(() => pages.removeAt(i))),
                            ]),
                          ])),
                          const Icon(Icons.drag_handle),
                        ]))),
            ]),
      ]));
}
