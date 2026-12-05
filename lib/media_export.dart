// v1.9 – Hybrid media: the app copy is the master; optional copy into a 'Black Book' gallery album, plus share.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'ds.dart' show snack;
import 'ds.dart' show showPanelDialog, PanelDialog;
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';
import 'data.dart';
import 'media_io.dart' if (dart.library.js_interop) 'media_io_web.dart' as mio;

/// Settings: also save new camera photos/videos to the phone gallery (default OFF). Never for vault media.
final saveToGallery = ValueNotifier<bool>(false);
const galleryAlbum = 'Black Book';

Future<Uint8List?> photoBytes(Photo p) async {
  if (p.bytes != null) return p.bytes;
  if (p.path != null) return mio.readFile(p.path!);
  if (p.asset != null && p.asset!.isNotEmpty) return (await rootBundle.load(p.asset!)).buffer.asUint8List();
  return null;
}

/// Copy into the 'Black Book' album. Returns an error message, or null on success.
Future<String?> putInGallery(Photo p) async {
  if (kIsWeb) return 'Web preview: gallery export works on the phone';
  try {
    final b = await photoBytes(p);
    if (b == null) return 'No image data';
    if (!await Gal.hasAccess(toAlbum: true) && !await Gal.requestAccess(toAlbum: true)) return 'Gallery permission denied';
    await Gal.putImageBytes(b, album: galleryAlbum, name: 'fixit_${DateTime.now().millisecondsSinceEpoch}');
    return null;
  } catch (e) {
    return 'Couldn\'t save to the gallery';
  }
}

Future<void> exportToGallery(BuildContext c, List<Photo> ps, {bool sensitive = false}) async {
  if (sensitive) {
    final ok = await showPanelDialog<bool>(
        context: c,
        builder: (d) => PanelDialog(
                title: const Text('Export vault photo?'),
                content: const Text('Vault photos are stored encrypted. A copy in the gallery is NOT encrypted and other apps can see it.'),
                actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Export anyway'))]));
    if (ok != true) return;
  }
  String? err;
  for (final p in ps) {
    err = await putInGallery(p) ?? err;
  }
  if (c.mounted) snack(c, err ?? 'Saved ${ps.length} to the $galleryAlbum album');
}

Future<void> sharePhotos(BuildContext c, List<Photo> ps) async {
  final files = <XFile>[];
  for (var i = 0; i < ps.length; i++) {
    final b = await photoBytes(ps[i]);
    if (b != null) files.add(XFile.fromData(b, mimeType: 'image/jpeg', name: 'fixit_${i + 1}.jpg'));
  }
  if (files.isEmpty) return;
  try {
    await SharePlus.instance.share(ShareParams(files: files, text: 'From Black Book'));
  } catch (_) {
    if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('Couldn\'t open the share sheet')));
  }
}

/// Called after a new camera capture (never for vault media).
Future<void> autoGallery(Photo p, {bool sensitive = false}) async {
  if (!saveToGallery.value || sensitive || kIsWeb) return;
  await putInGallery(p);
}
