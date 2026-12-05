// v2.0.1 – Save exports to the phone: quick save into Downloads/Black Book (MediaStore on Android 10+),
// "Save as…" (system dialog, user picks the folder), or Share. One helper for every export.
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'ds.dart';

const _ch = MethodChannel('fixit/downloads'); // channel name is internal (kept from Fix-it)

/// Download folders read for backups: the current one (v2.14), then the Fettle (v2.12–2.13) and Fix-it ones.
const downloadsFolders = ['Black Book', 'Fettle', 'Fix-it'];

String safeName(String s) => s.replaceAll(RegExp(r'[^\w\- ]'), '').trim().replaceAll(RegExp(r'\s+'), '_');
String datedName(String base, String ext) {
  final d = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${safeName(base).isEmpty ? 'blackbook' : safeName(base)}-${d.year}${two(d.month)}${two(d.day)}-${two(d.hour)}${two(d.minute)}.$ext';
}

/// Saves into the public Downloads/Black Book folder. Returns the visible path.
Future<String> saveToDownloads(Uint8List bytes, String name, String mime) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) throw UnsupportedError('Downloads save is Android-only');
  // Android 9 and older need the storage permission; 10+ uses MediaStore (no permission).
  final s = await Permission.storage.status;
  if (!s.isGranted) await Permission.storage.request();
  return (await _ch.invokeMethod<String>('save', {'name': name, 'mime': mime, 'bytes': bytes, 'sub': 'Black Book'}))!;
}

Future<void> openDownloads() async {
  try { await _ch.invokeMethod('open'); } catch (_) {}
}

/// System "Save as…" dialog. Returns a readable location, or null if cancelled.
Future<String?> saveAs(Uint8List bytes, String name, String mime) async {
  final u = await FilePicker.saveFile(fileName: name, bytes: bytes, mimeType: mime, dialogTitle: 'Save $name');
  if (u == null) return null;
  return u.scheme == 'content' ? Uri.decodeComponent(u.pathSegments.isEmpty ? name : u.pathSegments.last).split(RegExp(r'[:/]')).last : u.toFilePath();
}

Future<void> shareBytes(Uint8List bytes, String name, String mime, {String? text}) =>
    SharePlus.instance.share(ShareParams(files: [XFile.fromData(bytes, name: name, mimeType: mime)], fileNameOverrides: [name], text: text));

void _savedSnack(BuildContext c, String where, Uint8List bytes, String name, String mime, {bool downloads = true}) {
  final m = ScaffoldMessenger.of(c);
  m.showSnackBar(SnackBar(
      duration: const Duration(seconds: 8),
      content: Text('Saved to $where'),
      action: downloads ? const SnackBarAction(label: 'Open folder', onPressed: openDownloads) : SnackBarAction(label: 'Share', onPressed: () => shareBytes(bytes, name, mime))));
}

/// Quick save to Downloads with a snackbar (Open folder). Falls back to Save as… if it fails.
Future<void> quickSave(BuildContext c, Uint8List bytes, String name, String mime) async {
  try {
    final p = await saveToDownloads(bytes, name, mime);
    if (c.mounted) _savedSnack(c, p, bytes, name, mime);
  } catch (_) {
    if (c.mounted) await saveAsWithSnack(c, bytes, name, mime);
  }
}

Future<void> saveAsWithSnack(BuildContext c, Uint8List bytes, String name, String mime) async {
  try {
    final p = await saveAs(bytes, name, mime);
    if (p != null && c.mounted) _savedSnack(c, kIsWeb ? 'your downloads ($name)' : p, bytes, name, mime, downloads: false);
  } catch (_) {
    if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('Couldn\'t save the file')));
  }
}

/// The standard export chooser: Save to phone (Downloads/Black Book) · Save as… · Share.
Future<void> exportBytes(BuildContext c, Uint8List bytes, String name, String mime, {String title = 'Export', String? shareText}) async {
  final k = await showAppSheet<String>(
      context: c,
      title: title,
      builder: (x) => ListView(shrinkWrap: true, children: [
            ListCard(key: const Key('save_downloads'), icon: Icons.download, color: AppColors.parts, title: 'Save to phone', subtitle: 'Downloads/Black Book/$name', onTap: () => Navigator.pop(x, 'dl')),
            ListCard(key: const Key('save_as'), icon: Icons.save_as, color: AppColors.ref, title: 'Save as…', subtitle: 'Choose the folder', onTap: () => Navigator.pop(x, 'as')),
            ListCard(key: const Key('save_share'), icon: Icons.share, color: AppColors.me, title: 'Share', subtitle: 'Email, messages, Drive…', onTap: () => Navigator.pop(x, 'share')),
            const SizedBox(height: Space.l),
          ]));
  if (k == null || !c.mounted) return;
  switch (k) {
    case 'dl': await quickSave(c, bytes, name, mime);
    case 'as': await saveAsWithSnack(c, bytes, name, mime);
    default: try { await shareBytes(bytes, name, mime, text: shareText); } catch (_) {}
  }
}


/// A .blackbook file found in the public Downloads/Black Book folder.
class FoundFile {
  final String id, name, path;
  final int size;
  final DateTime modified;
  FoundFile(this.id, this.name, this.path, this.size, this.modified);
}

/// Lists .blackbook and older .fixit files in Downloads/Black Book and the old Downloads/Fix-it (MediaStore on Android 10+). Empty elsewhere or on error.
Future<List<FoundFile>> listDownloadsFixit() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return [];
  try {
    final out = <FoundFile>[];
    for (final sub in downloadsFolders) { // new Downloads/Black Book first, then the old Downloads/Fix-it
      final l = await _ch.invokeListMethod<Map>('list', {'sub': sub}) ?? [];
      out.addAll([for (final m in l) FoundFile('${m['id']}', '${m['name']}', '${m['path']}', (m['size'] as num?)?.toInt() ?? 0, DateTime.fromMillisecondsSinceEpoch((m['modified'] as num?)?.toInt() ?? 0))]);
    }
    out.sort((a, b) => b.modified.compareTo(a.modified));
    return out;
  } catch (_) {
    return [];
  }
}

Future<Uint8List?> readFound(FoundFile f) async {
  try { return await _ch.invokeMethod<Uint8List>('read', {'id': f.id}); } catch (_) { return null; }
}


/// v2.38: stream a file already on disk into Downloads/Black Book (no whole-file MethodChannel).
Future<String> saveToDownloadsFile(String path, String name, String mime) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) throw UnsupportedError('Downloads save is Android-only');
  final st = await Permission.storage.status;
  if (!st.isGranted) await Permission.storage.request();
  return (await _ch.invokeMethod<String>('savePath', {'name': name, 'mime': mime, 'path': path, 'sub': 'Black Book'}))!;
}

Future<String?> saveAsFile(String path, String name, String mime) async {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return _ch.invokeMethod<String>('saveAsPath', {'name': name, 'mime': mime, 'path': path});
  }
  if (kIsWeb) throw UnsupportedError('Save as… from a file path is not available on web');
  final dir = await FilePicker.getDirectoryPath(dialogTitle: 'Save $name');
  if (dir == null) return null;
  final dest = '$dir${dir.endsWith('/') ? '' : '/'}$name';
  await File(path).copy(dest);
  return dest;
}

Future<ShareResult> shareFile(String path, String name, String mime, {String? text}) =>
    SharePlus.instance.share(ShareParams(files: [XFile(path, name: name, mimeType: mime)], fileNameOverrides: [name], text: text));

void _savedSnackFile(BuildContext c, String where, String path, String name, String mime, {bool downloads = true}) {
  final m = ScaffoldMessenger.of(c);
  m.showSnackBar(SnackBar(
      duration: const Duration(seconds: 8),
      content: Text('Saved to $where'),
      action: downloads ? const SnackBarAction(label: 'Open folder', onPressed: openDownloads) : SnackBarAction(label: 'Share', onPressed: () => shareFile(path, name, mime))));
}

Future<void> quickSaveFile(BuildContext c, String path, String name, String mime) async {
  try {
    final p = await saveToDownloadsFile(path, name, mime);
    if (c.mounted) _savedSnackFile(c, p, path, name, mime);
  } catch (e) {
    if (c.mounted) {
      final msg = '$e'.toLowerCase();
      if (msg.contains('space') || msg.contains('enospc')) {
        ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('Not enough space on this phone to save the backup.')));
        return;
      }
      await saveAsFileWithSnack(c, path, name, mime);
    }
  }
}

Future<void> saveAsFileWithSnack(BuildContext c, String path, String name, String mime) async {
  try {
    final p = await saveAsFile(path, name, mime);
    if (p != null && c.mounted) _savedSnackFile(c, kIsWeb ? 'your downloads ($name)' : p, path, name, mime, downloads: false);
  } catch (e) {
    if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('Couldn\'t save the file${'$e'.isEmpty ? '' : ': $e'}')));
  }
}

Future<void> exportFile(BuildContext c, String path, String name, String mime, {String title = 'Export', String? shareText}) async {
  final k = await showAppSheet<String>(
      context: c,
      title: title,
      builder: (x) => ListView(shrinkWrap: true, children: [
            ListCard(key: const Key('save_downloads'), icon: Icons.download, color: AppColors.parts, title: 'Save to phone', subtitle: 'Downloads/Black Book/$name', onTap: () => Navigator.pop(x, 'dl')),
            ListCard(key: const Key('save_as'), icon: Icons.save_as, color: AppColors.ref, title: 'Save as…', subtitle: 'Choose the folder', onTap: () => Navigator.pop(x, 'as')),
            ListCard(key: const Key('save_share'), icon: Icons.share, color: AppColors.me, title: 'Share', subtitle: 'Email, messages, Drive…', onTap: () => Navigator.pop(x, 'share')),
            const SizedBox(height: Space.l),
          ]));
  if (k == null || !c.mounted) return;
  switch (k) {
    case 'dl': await quickSaveFile(c, path, name, mime);
    case 'as': await saveAsFileWithSnack(c, path, name, mime);
    default: try { await shareFile(path, name, mime, text: shareText); } catch (_) {}
  }
}


Future<String?> readFoundInto(FoundFile f, String dest) async {
  try { return await _ch.invokeMethod<String>('readToPath', {'id': f.id, 'dest': dest}); } catch (_) { return null; }
}
