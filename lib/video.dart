// _say() checks context.mounted itself, so the async-gap lint is a false positive in this file.
// ignore_for_file: use_build_context_synchronously
// v2.0 – Real video: record (max duration) or pick from the gallery via the shared Camera/Gallery chooser,
// copy into app storage (master), optional compression, thumbnail + duration + size, vault encryption,
// in-app player (play/pause, scrub, full screen, mute), share and export to the 'Black Book' album.
import 'package:chewie/chewie.dart' hide VideoQuality;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:get_thumbnail_video/index.dart';
import 'package:get_thumbnail_video/video_thumbnail.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_compress/video_compress.dart';
import 'package:video_player/video_player.dart';
import 'dart:io' show File;
import 'crew_drop.dart' show sendToCrew, CrewPayload;
import 'file_share.dart' show PathSource;
import 'data.dart';
import 'app_camera.dart' show openAppCamera;
import 'ds.dart';
import 'media_export.dart' show saveToGallery, galleryAlbum;
import 'vault.dart' show VaultStore;
import 'video_io.dart' if (dart.library.js_interop) 'video_io_web.dart' as vio;

/// Settings: camera recording limit (seconds) and optional compression.
final videoMaxSeconds = ValueNotifier<int>(60);
final compressVideos = ValueNotifier<bool>(false);
const videoLimits = [15, 30, 60, 120, 300];


/// Shared chooser (same look as the photo chooser). Returns the stored clip, or null.
Future<VideoClip?> pickClip(BuildContext c, {bool sensitive = false}) async {
  final v = await showAppSheet<String>(
      context: c,
      title: 'Add a video',
      builder: (x) => ListView(shrinkWrap: true, children: [
            ListCard(key: const Key('video_camera'), icon: Icons.videocam, color: AppColors.accent, title: 'Camera', subtitle: 'Record up to ${videoMaxSeconds.value} s · avoid company part data', onTap: () => Navigator.pop(x, 'cam')),
            ListCard(key: const Key('video_gallery'), icon: Icons.video_library, color: AppColors.ref, title: 'Gallery', onTap: () => Navigator.pop(x, 'gal')),
            if (kIsWeb) ListCard(key: const Key('video_demo'), icon: Icons.movie, color: AppColors.warn, title: 'DEMO clip (web preview)', onTap: () => Navigator.pop(x, 'demo')),
            const SizedBox(height: Space.l),
          ]));
  if (v == null || !c.mounted) return null;
  if (v == 'demo') return demoClip();
  if (v == 'cam') {
    // v2.36.2: same in-app camera; user taps the video shutter
    final r = await openAppCamera(c, multi: true, allowMoveToJob: false, sensitive: sensitive, title: 'Record');
    if (r == null || r.clips.isEmpty) return null;
    return r.clips.first;
  }
  XFile? x;
  try {
    x = await ImagePicker().pickVideo(source: ImageSource.gallery, maxDuration: Duration(seconds: videoMaxSeconds.value));
  } catch (_) {
    snack(c, "Couldn't open the gallery");
    return null;
  }
  if (x == null || !c.mounted) return null;
  if (kIsWeb) return VideoClip(url: x.path, label: x.name, size: await x.length());
  return storeClip(c, x.path, recorded: false, sensitive: sensitive);
}

/// Copy (optionally compress) into app storage, make a thumbnail, read duration/size, encrypt for the vault.
Future<VideoClip?> storeClip(BuildContext c, String src, {bool recorded = false, bool sensitive = false}) async {
  final busy = _Busy.show(c, compressVideos.value ? 'Compressing and saving video…' : 'Saving video…');
  try {
    var path = src;
    if (compressVideos.value) {
      final info = await VideoCompress.compressVideo(src, quality: VideoQuality.MediumQuality, deleteOrigin: false, includeAudio: true);
      if (info?.path != null) path = info!.path!;
    }
    final master = await vio.copyIn(path, 'mp4');
    Uint8List? thumb;
    try {
      thumb = await VideoThumbnail.thumbnailData(video: master, imageFormat: ImageFormat.JPEG, maxWidth: 320, quality: 70);
    } catch (_) {}
    var ms = 0;
    try {
      ms = ((await VideoCompress.getMediaInfo(master)).duration ?? 0).round();
    } catch (_) {}
    if (recorded && saveToGallery.value && !sensitive) {
      try { await Gal.putVideo(master, album: galleryAlbum); } catch (_) {}
    }
    final size = await vio.sizeOf(master);
    if (sensitive) {
      final sealed = await VaultStore.i.sealBlob(await vio.readBytes(master));
      final encPath = await vio.writeBytes(sealed, 'enc');
      await vio.remove(master);
      return VideoClip(path: encPath, thumb: thumb, ms: ms, size: size, enc: true, label: recorded ? 'Recording' : 'Video');
    }
    return VideoClip(path: master, thumb: thumb, ms: ms, size: size, label: recorded ? 'Recording' : 'Video');
  } catch (e) {
    snack(c, 'Couldn\'t save the video');
    return null;
  } finally {
    busy();
  }
}

class _Busy {
  static VoidCallback show(BuildContext c, String msg) {
    final nav = Navigator.of(c, rootNavigator: true);
    var open = true;
    showPanelDialog(context: c, barrierDismissible: false, useRootNavigator: true, builder: (_) => PopScope(canPop: false, child: PanelDialog(content: Row(children: [const CircularProgressIndicator(), const SizedBox(width: Space.l), Expanded(child: Text(msg))])))).then((_) => open = false);
    return () { if (open) nav.pop(); };
  }
}

/// A playable plain file for a clip (decrypts vault clips to a temp file). Returns (path, isTemp).
Future<(String, bool)?> playableFile(VideoClip k) async {
  if (k.path == null) return null;
  if (!k.enc) return (k.path!, false);
  final plain = await VaultStore.i.openBlob(await vio.readBytes(k.path!));
  return (await vio.writeTemp(plain, 'mp4'), true);
}

Future<void> shareClips(BuildContext c, List<VideoClip> ks) async {
  final files = <XFile>[], temps = <String>[];
  for (final k in ks) {
    if (k.asset != null) { snack(c, 'DEMO clip: nothing to share'); continue; }
    final f = await playableFile(k);
    if (f == null) continue;
    files.add(XFile(f.$1, mimeType: 'video/mp4'));
    if (f.$2) temps.add(f.$1);
  }
  if (files.isEmpty) return;
  try {
    await SharePlus.instance.share(ShareParams(files: files, text: 'From Black Book'));
  } catch (_) {
    snack(c, 'Couldn\'t open the share sheet');
  } finally {
    for (final t in temps) { vio.remove(t); }
  }
}

Future<void> exportClips(BuildContext c, List<VideoClip> ks, {bool sensitive = false}) async {
  if (kIsWeb) return snack(c, 'Web preview: gallery export works on the phone');
  if (sensitive || ks.any((k) => k.enc)) {
    final ok = await showPanelDialog<bool>(context: c, builder: (d) => PanelDialog(title: const Text('Export vault video?'), content: const Text('Vault videos are stored encrypted. The gallery copy is NOT encrypted.'), actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Export anyway'))]));
    if (ok != true) return;
  }
  var n = 0;
  try {
    if (!await Gal.hasAccess(toAlbum: true) && !await Gal.requestAccess(toAlbum: true)) return snack(c, 'Gallery permission denied');
    for (final k in ks) {
      final f = await playableFile(k);
      if (f == null) continue;
      await Gal.putVideo(f.$1, album: galleryAlbum);
      if (f.$2) await vio.remove(f.$1);
      n++;
    }
    snack(c, 'Saved $n video${n == 1 ? '' : 's'} to the $galleryAlbum album');
  } catch (_) {
    snack(c, 'Couldn\'t save to the gallery');
  }
}

Future<void> deleteClipFile(VideoClip k) async { if (k.path != null) await vio.remove(k.path!); }

String fmtBytes(int b) => b >= 1048576 ? '${(b / 1048576).toStringAsFixed(1)} MB' : '${(b / 1024).toStringAsFixed(0)} KB';

/// Thumbnail tile with a play icon and duration badge.
/// Video tile. v2.9 standard tap behaviour: single tap plays inline in place (tap the × to shrink back),
/// double tap opens the full-screen player. [onTap] overrides the single tap (pickers).
class ClipThumb extends StatefulWidget {
  final VideoClip clip;
  final double size;
  final VoidCallback? onTap, onLongPress;
  final bool sensitive;
  const ClipThumb(this.clip, {super.key, this.size = 72, this.onTap, this.onLongPress, this.sensitive = false});
  @override
  State<ClipThumb> createState() => _ClipThumbState();
}

class _ClipThumbState extends State<ClipThumb> {
  bool inline = false;
  @override
  Widget build(BuildContext c) {
    final clip = widget.clip, size = widget.size;
    if (inline) {
      return LayoutBuilder(builder: (_, box) {
        final w = (box.maxWidth.isFinite ? box.maxWidth : 360.0).clamp(size, 520.0);
        return ClipRRect(
            key: const Key('clip_inline'),
            borderRadius: BorderRadius.circular(Radii.m),
            child: Container(
                width: w, color: Colors.black,
                child: Stack(children: [
                  InlineClipPlayer(clip, allowFullScreen: true),
                  Positioned(right: 4, top: 4, child: IconButton.filledTonal(key: const Key('clip_inline_close'), tooltip: 'Shrink', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close_fullscreen, size: 18), onPressed: () => setState(() => inline = false))),
                ])));
      });
    }
    final img = clip.thumbImage;
    return GestureDetector(
        key: const Key('clip_thumb'),
        onTap: widget.onTap ?? () => setState(() => inline = true),
        onDoubleTap: widget.onTap != null ? null : () => playClip(c, clip, sensitive: widget.sensitive),
        onLongPress: widget.onLongPress,
        child: ClipRRect(
            borderRadius: BorderRadius.circular(Radii.m),
            child: SizedBox(
                width: size,
                height: size,
                child: Stack(fit: StackFit.expand, children: [
                  img == null ? const ColoredBox(color: Colors.black54, child: Icon(Icons.movie, color: Colors.white54)) : Image(image: img, fit: BoxFit.cover),
                  const Center(child: Icon(Icons.play_circle_fill, color: Colors.white, size: 30, shadows: [Shadow(blurRadius: 8)])),
                  if (clip.ms > 0) Positioned(right: 4, bottom: 4, child: _badge(clip.duration)),
                  if (clip.enc) const Positioned(left: 4, top: 4, child: Icon(Icons.lock, size: 14, color: Colors.white)),
                ]))));
  }
}

Widget _badge(String t) => Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1), decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(4)), child: Text(t, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)));
Widget durationBadge(String t) => _badge(t);

Future<void> playClip(BuildContext c, VideoClip k, {bool sensitive = false}) => Navigator.of(c, rootNavigator: true).push(MaterialPageRoute(builder: (_) => VideoPlayerScreen(clip: k, sensitive: sensitive)));

class VideoPlayerScreen extends StatefulWidget {
  final VideoClip clip;
  final bool sensitive;
  const VideoPlayerScreen({super.key, required this.clip, this.sensitive = false});
  @override
  State<VideoPlayerScreen> createState() => _PlayerState();
}

class _PlayerState extends State<VideoPlayerScreen> {
  @override
  Widget build(BuildContext c) {
    final k = widget.clip;
    return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            leading: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(c)),
            title: Text([k.label, if (k.ms > 0) k.duration, if (k.size > 0) fmtBytes(k.size)].join('  ·  '), style: const TextStyle(fontSize: 16)),
            actions: [
              IconButton(key: const Key('video_share'), tooltip: 'Share', icon: const Icon(Icons.share), onPressed: () => shareClips(c, [k])),
              if (!widget.sensitive && !k.enc && k.path != null && !kIsWeb) IconButton(key: const Key('video_crew'), tooltip: 'Send to team', icon: const Icon(Icons.group_add), onPressed: () => sendToCrew(c, CrewPayload(kind: 'file', name: '${k.label}.mp4', src: PathSource(File(k.path!))))),
              IconButton(key: const Key('video_export'), tooltip: 'Export to gallery', icon: const Icon(Icons.save_alt), onPressed: () => exportClips(c, [k], sensitive: widget.sensitive)),
            ]),
        // v2.9: double tap closes the full-screen player (same as the photo viewer).
        body: SafeArea(child: GestureDetector(key: const Key('video_fullscreen'), onDoubleTap: () => Navigator.pop(c), child: Center(child: InlineClipPlayer(k)))));
  }
}

/// The shared video player (Chewie) – used full screen and inline in job steps, SOP steps and Information items.
class InlineClipPlayer extends StatefulWidget {
  final VideoClip clip;
  final bool autoPlay, allowFullScreen;
  const InlineClipPlayer(this.clip, {super.key, this.autoPlay = true, this.allowFullScreen = true});
  @override
  State<InlineClipPlayer> createState() => _InlineState();
}

class _InlineState extends State<InlineClipPlayer> {
  VideoPlayerController? vc;
  ChewieController? cc;
  String? temp, error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final k = widget.clip;
    try {
      if (k.asset != null) {
        vc = VideoPlayerController.asset(k.asset!);
      } else if (k.url != null) {
        vc = VideoPlayerController.networkUrl(Uri.parse(k.url!));
      } else {
        final f = await playableFile(k);
        if (f == null) throw 'missing';
        if (f.$2) temp = f.$1;
        vc = VideoPlayerController.file(vio.fileOf(f.$1));
      }
      await vc!.initialize();
      cc = ChewieController(videoPlayerController: vc!, autoPlay: widget.autoPlay, allowFullScreen: widget.allowFullScreen, allowMuting: true, allowPlaybackSpeedChanging: false, showControlsOnInitialize: true,
          materialProgressColors: ChewieProgressColors(playedColor: AppColors.accent, handleColor: AppColors.accent, bufferedColor: Colors.white38, backgroundColor: Colors.white12));
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) setState(() => error = 'Couldn\'t play this video');
    }
  }

  @override
  void dispose() {
    cc?.dispose();
    vc?.dispose();
    if (temp != null) vio.remove(temp!); // decrypted vault copy is deleted after playback
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => error != null
      ? AspectRatio(aspectRatio: 16 / 9, child: Center(child: Text(error!, style: const TextStyle(color: Colors.white))))
      : cc == null
          ? const AspectRatio(aspectRatio: 16 / 9, child: Center(child: CircularProgressIndicator()))
          : AspectRatio(aspectRatio: vc!.value.aspectRatio == 0 ? 16 / 9 : vc!.value.aspectRatio, child: Chewie(controller: cc!));
}
