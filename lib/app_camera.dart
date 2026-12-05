// v2.36.2: Black Book's own camera. Two always-visible shutters (photo and video) — no mode toggle.
// Flash, zoom / ultra-wide / tele, tap to focus, Gallery, growing strip with names and notes,
// set title, Move to a new job. Falls back to the phone camera if ours can't start. Offline.
import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_thumbnail_video/video_thumbnail.dart';
import 'package:get_thumbnail_video/index.dart' as gt;
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'data.dart';
import 'ds.dart';
import 'jobs.dart' show JobScreen;
import 'media_export.dart' show autoGallery, saveToGallery, galleryAlbum;
import 'package:gal/gal.dart';
import 'store_io.dart' if (dart.library.js_interop) 'store_io_web.dart' as sio;
import 'video.dart' show storeClip, videoMaxSeconds;

/// One item from the camera: a photo or a video, with optional name and note.
class CamShot {
  Photo? photo;
  VideoClip? clip;
  String name, note;
  CamShot.photo(this.photo, {this.name = '', this.note = ''}) : clip = null;
  CamShot.video(this.clip, {this.name = '', this.note = ''}) : photo = null;
  bool get isVideo => clip != null;
  Photo get labelledPhoto => Photo(asset: photo!.asset, bytes: photo!.bytes, path: photo!.path, label: name.isNotEmpty ? name : (photo!.label));
  VideoClip get labelledClip => VideoClip(path: clip!.path, asset: clip!.asset, url: clip!.url, thumb: clip!.thumb, ms: clip!.ms, size: clip!.size, label: name.isNotEmpty ? name : clip!.label, enc: clip!.enc);
  ImageProvider get thumb => isVideo ? (clip!.thumbImage ?? const AssetImage('assets/demo/clip_thumb.jpg')) : photo!.thumb;
}

/// What the camera page hands back.
class CamResult {
  final List<CamShot> shots;
  final String collection;
  final Job? movedTo;
  const CamResult(this.shots, {this.collection = '', this.movedTo});
  List<Photo> get photos => [for (final s in shots) if (!s.isVideo) s.labelledPhoto];
  List<VideoClip> get clips => [for (final s in shots) if (s.isVideo) s.labelledClip];
}

/// Test seam: placeholder preview; photo shutter cycles these; video shutter adds a demo clip.
List<Photo>? cameraDemoShots;

Future<CamResult?> openAppCamera(BuildContext c, {bool multi = true, bool allowMoveToJob = true, bool sensitive = false, String title = 'Camera'}) =>
    Navigator.of(c, rootNavigator: true).push<CamResult>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => AppCameraScreen(multi: multi, allowMoveToJob: allowMoveToJob && multi, sensitive: sensitive, title: title)));

Future<Photo?> takeOnePhoto(BuildContext c, {bool sensitive = false}) async {
  final r = await openAppCamera(c, multi: false, allowMoveToJob: false, sensitive: sensitive);
  if (r == null) return null;
  for (final s in r.shots) { if (!s.isVideo) return s.labelledPhoto; }
  return null;
}

/// Makes a Not started job holding every photo and video from the strip.
Job jobFromShots(List<CamShot> shots, {String collection = ''}) {
  final title = collection.trim().isNotEmpty ? collection.trim() : 'Media ${dayText(DateTime.now())}';
  final lines = [
    for (var i = 0; i < shots.length; i++)
      if (shots[i].name.isNotEmpty || shots[i].note.isNotEmpty)
        '${i + 1}. ${[if (shots[i].isVideo) 'Video', if (shots[i].name.isNotEmpty) shots[i].name, if (shots[i].note.isNotEmpty) shots[i].note].join(': ')}',
  ];
  final step = JobStep(lines.isEmpty ? 'Photos and video' : lines.join('\n'),
      photos: [for (final s in shots) if (!s.isVideo) s.labelledPhoto],
      clips: [for (final s in shots) if (s.isVideo) s.labelledClip]);
  final j = Job(nextJobId(), '', title, '—', dayText(DateTime.now()), [step], status: 'new');
  jobs.insert(0, j);
  return j;
}

class AppCameraScreen extends StatefulWidget {
  final bool multi, allowMoveToJob, sensitive;
  final String title;
  const AppCameraScreen({super.key, this.multi = true, this.allowMoveToJob = true, this.sensitive = false, this.title = 'Camera'});
  @override
  State<AppCameraScreen> createState() => AppCameraState();
}

class AppCameraState extends State<AppCameraScreen> with WidgetsBindingObserver {
  CameraController? cam;
  List<CameraDescription> _cams = const [];
  List<CameraDescription> get _back => [for (final c in _cams) if (c.lensDirection == CameraLensDirection.back) c];
  int _camIx = 0;
  FlashMode flash = FlashMode.off;
  double zoom = 1, _minZoom = 1, _maxZoom = 1, _pinchStart = 1;
  Offset? _focus;
  bool _busy = false, _failed = false, _recording = false;
  DateTime? _recStarted;
  Timer? _recTick;
  final shots = <CamShot>[];
  String collection = '';
  bool get demo => cameraDemoShots != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!demo) _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recTick?.cancel();
    cam?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (demo || cam == null) return;
    if (state == AppLifecycleState.inactive) {
      if (_recording) { try { cam?.stopVideoRecording(); } catch (_) {} _recording = false; }
      cam?.dispose(); cam = null;
    }
    if (state == AppLifecycleState.resumed) _start();
  }

  Future<void> _start() async {
    try {
      if (_cams.isEmpty) _cams = await availableCameras();
      if (_cams.isEmpty) throw 'no camera';
      // Prefer the main wide back camera on first start
      if (cam == null && _back.isNotEmpty) {
        final wide = _back.indexWhere((c) => c.lensType == CameraLensType.wide);
        _camIx = _cams.indexOf(_back[wide >= 0 ? wide : 0]);
      }
      final ctl = CameraController(_cams[_camIx], ResolutionPreset.high, enableAudio: true, imageFormatGroup: ImageFormatGroup.jpeg);
      await ctl.initialize();
      _minZoom = await ctl.getMinZoomLevel();
      _maxZoom = (await ctl.getMaxZoomLevel()).clamp(1, 10).toDouble();
      try { await ctl.setFlashMode(flash); } catch (_) {}
      if (!mounted) { await ctl.dispose(); return; }
      setState(() { cam = ctl; zoom = _minZoom; _failed = false; });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _add(CamShot s) async {
    if (!widget.multi) { if (mounted) Navigator.pop(context, CamResult([s])); return; }
    HapticFeedback.lightImpact();
    setState(() => shots.add(s));
  }

  Future<void> shootPhoto() async {
    if (_busy || _recording) return;
    _busy = true;
    try {
      if (demo) {
        final l = cameraDemoShots!;
        await _add(CamShot.photo(l.isEmpty ? Photo(asset: 'assets/demo/${demoPhotoNames.first}.jpg', label: 'DEMO') : l[shots.where((s) => !s.isVideo).length % l.length]));
      } else if (cam != null && cam!.value.isInitialized) {
        final x = await cam!.takePicture();
        final ph = Photo(bytes: await x.readAsBytes(), label: 'Photo');
        autoGallery(ph, sensitive: widget.sensitive);
        await _add(CamShot.photo(ph));
      } else {
        await _fallbackPhoto();
      }
    } catch (_) {
      if (mounted) snack(context, "Couldn't take the photo. Try again.");
    } finally {
      _busy = false;
    }
  }

  Future<void> toggleVideo() async {
    if (_busy) return;
    if (_recording) { await _stopVideo(); return; }
    await _startVideo();
  }

  Future<void> _startVideo() async {
    if (demo) {
      await _add(CamShot.video(demoClip('DEMO recording')));
      return;
    }
    if (cam == null || !cam!.value.isInitialized) { await _fallbackVideo(); return; }
    final mic = await Permission.microphone.request();
    if (!mic.isGranted && mounted) {
      snack(context, 'Microphone permission is needed to record video with sound.');
      // still try — some devices record silent without it
    }
    _busy = true;
    try {
      await cam!.startVideoRecording();
      _recStarted = DateTime.now();
      _recTick = Timer.periodic(const Duration(seconds: 1), (_) { if (mounted) setState(() {}); });
      setState(() => _recording = true);
      // auto-stop at the user's limit
      Future.delayed(Duration(seconds: videoMaxSeconds.value), () { if (_recording && mounted) _stopVideo(); });
    } catch (_) {
      if (mounted) snack(context, "Couldn't start recording.");
    } finally {
      _busy = false;
    }
  }

  Future<void> _stopVideo() async {
    if (!_recording || cam == null) return;
    _busy = true;
    _recTick?.cancel();
    try {
      final x = await cam!.stopVideoRecording();
      setState(() => _recording = false);
      if (!mounted) return;
      VideoClip? clip;
      if (sio.storeHasFiles) {
        clip = await storeClip(context, x.path, recorded: true, sensitive: widget.sensitive);
      } else {
        final bytes = await x.readAsBytes();
        Uint8List? thumb;
        try { thumb = await VideoThumbnail.thumbnailData(video: x.path, imageFormat: gt.ImageFormat.JPEG, maxWidth: 320, quality: 70); } catch (_) {}
        final ms = _recStarted == null ? 0 : DateTime.now().difference(_recStarted!).inMilliseconds;
        final path = kIsWeb ? null : await sio.saveMedia(bytes, 'mp4');
        clip = VideoClip(path: path, thumb: thumb, ms: ms, size: bytes.length, label: 'Recording');
        if (saveToGallery.value && !widget.sensitive && path != null) { try { await Gal.putVideo(path, album: galleryAlbum); } catch (_) {} }
      }
      if (clip != null) await _add(CamShot.video(clip));
    } catch (_) {
      setState(() => _recording = false);
      if (mounted) snack(context, "Couldn't save the video.");
    } finally {
      _busy = false; _recStarted = null;
    }
  }

  Future<void> _fallbackPhoto() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 75, maxWidth: 2000);
      if (x == null) return;
      final ph = Photo(bytes: await x.readAsBytes(), label: 'Photo');
      autoGallery(ph, sensitive: widget.sensitive);
      await _add(CamShot.photo(ph));
    } catch (_) {
      if (kIsWeb) { await _add(CamShot.photo(Photo(asset: 'assets/demo/${demoPhotoNames.first}.jpg', label: 'DEMO'))); return; }
      if (mounted) snack(context, "Couldn't open the camera");
    }
  }

  Future<void> _fallbackVideo() async {
    try {
      final x = await ImagePicker().pickVideo(source: ImageSource.camera, maxDuration: Duration(seconds: videoMaxSeconds.value));
      if (x == null || !mounted) return;
      final clip = await storeClip(context, x.path, recorded: true, sensitive: widget.sensitive);
      if (clip != null) await _add(CamShot.video(clip));
    } catch (_) {
      if (kIsWeb) { await _add(CamShot.video(demoClip())); return; }
      if (mounted) snack(context, "Couldn't open the camera");
    }
  }

  Future<void> gallery() async {
    try {
      final xs = await ImagePicker().pickMultiImage(imageQuality: 75, maxWidth: 2000);
      for (final x in xs) { shots.add(CamShot.photo(Photo(bytes: await x.readAsBytes(), label: 'Gallery photo'))); }
      // also offer one video from gallery
      if (widget.multi) {
        try {
          final v = await ImagePicker().pickVideo(source: ImageSource.gallery, maxDuration: Duration(seconds: videoMaxSeconds.value));
          if (v != null && mounted) {
            final clip = await storeClip(context, v.path, sensitive: widget.sensitive);
            if (clip != null) shots.add(CamShot.video(clip));
          }
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {});
      if (!widget.multi && shots.isNotEmpty) Navigator.pop(context, CamResult(List.of(shots)));
    } catch (_) {
      if (mounted) snack(context, "Couldn't open the gallery");
    }
  }

  Future<void> _flash() async {
    final next = {FlashMode.off: FlashMode.auto, FlashMode.auto: FlashMode.always, FlashMode.always: FlashMode.torch, FlashMode.torch: FlashMode.off}[flash]!;
    try { await cam?.setFlashMode(next); } catch (_) {}
    setState(() => flash = next);
  }

  /// Flip front/back, or cycle ultra-wide → wide → tele on the back.
  Future<void> _flip() async {
    if (_cams.length < 2) return;
    if (_recording) return;
    final cur = _cams[_camIx];
    if (cur.lensDirection == CameraLensDirection.back && _back.length > 1) {
      final i = _back.indexOf(cur);
      final next = _back[(i + 1) % _back.length];
      _camIx = _cams.indexOf(next);
    } else {
      final want = cur.lensDirection == CameraLensDirection.back ? CameraLensDirection.front : CameraLensDirection.back;
      final i = _cams.indexWhere((c) => c.lensDirection == want);
      if (i >= 0) _camIx = i;
    }
    final old = cam;
    setState(() => cam = null);
    await old?.dispose();
    await _start();
  }

  String get _lensLabel {
    if (_cams.isEmpty) return '';
    final t = _cams[_camIx].lensType;
    return switch (t) { CameraLensType.ultraWide => '0.5×', CameraLensType.telephoto => '2×', CameraLensType.wide => '1×', _ => '' };
  }

  Future<void> _setZoom(double z) async {
    final v = z.clamp(_minZoom, _maxZoom).toDouble();
    try { await cam?.setZoomLevel(v); } catch (_) {}
    setState(() => zoom = v);
  }

  Future<void> _tapFocus(TapUpDetails d, BoxConstraints k) async {
    final p = Offset(d.localPosition.dx / k.maxWidth, d.localPosition.dy / k.maxHeight);
    setState(() => _focus = d.localPosition);
    try { await cam?.setFocusPoint(p); await cam?.setExposurePoint(p); } catch (_) {}
    Future.delayed(const Duration(milliseconds: 900), () { if (mounted) setState(() => _focus = null); });
  }

  Future<void> editShot(int i) async {
    final s = shots[i];
    final name = TextEditingController(text: s.name), note = TextEditingController(text: s.note);
    final r = await showPanel<String>(
        context: context,
        title: s.isVideo ? 'Video ${i + 1}' : 'Photo ${i + 1}',
        builder: (x) => Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m),
            child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
              ClipRRect(borderRadius: BorderRadius.circular(Radii.m), child: Image(image: s.thumb, height: 120, fit: BoxFit.cover)),
              const SizedBox(height: Space.m),
              TextField(key: const Key('cam_shot_name'), controller: name, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Name (optional)', hintText: 'e.g. Worn bearing')),
              const SizedBox(height: Space.s),
              TextField(key: const Key('cam_shot_note'), controller: note, minLines: 1, maxLines: 3, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Note (optional)')),
            ]))),
        footer: (x) => Row(children: [
              TextButton.icon(key: const Key('cam_shot_remove'), onPressed: () => Navigator.pop(x, 'remove'), icon: const Icon(Icons.delete_outline, size: 18), label: const Text('Remove')),
              const Spacer(),
              FilledButton(key: const Key('cam_shot_save'), onPressed: () => Navigator.pop(x, 'save'), child: const Text('Save')),
            ]));
    if (!mounted) return;
    setState(() {
      if (r == 'remove') { shots.removeAt(i); } else if (r == 'save') { s.name = name.text.trim(); s.note = note.text.trim(); }
    });
  }

  Future<void> nameCollection() async {
    final t = TextEditingController(text: collection);
    final r = await showPanel<String>(
        context: context,
        title: 'Name this set',
        builder: (x) => Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m),
            child: TextField(key: const Key('cam_collection_field'), controller: t, autofocus: true, maxLength: 60, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(hintText: 'e.g. Line 3 gearbox leak'), onSubmitted: (v) => Navigator.pop(x, v))),
        footer: (x) => Align(alignment: Alignment.centerRight, child: FilledButton(key: const Key('cam_collection_save'), onPressed: () => Navigator.pop(x, t.text), child: const Text('Save'))));
    if (r != null && mounted) setState(() => collection = r.trim());
  }

  Future<void> moveToJob() async {
    if (shots.isEmpty) return;
    final n = shots.length;
    final j = jobFromShots(List.of(shots), collection: collection);
    setState(() { shots.clear(); collection = ''; });
    final go = await showPanel<bool>(
        context: context,
        title: 'Moved to ${j.id}',
        builder: (x) => Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m), child: Text('$n item${n == 1 ? '' : 's'} are in a new job, "${j.title}" (Not started). Pick a machine for it any time.')),
        footer: (x) => Row(children: [
              Expanded(child: OutlinedButton(key: const Key('cam_stay'), onPressed: () => Navigator.pop(x, false), child: const Text('Stay'))),
              const SizedBox(width: Space.s),
              Expanded(child: FilledButton(key: const Key('cam_go_job'), onPressed: () => Navigator.pop(x, true), child: const Text('Go to job'))),
            ]));
    if (go == true && mounted) {
      Navigator.pop(context, CamResult(const [], movedTo: j));
      navigatorForJobs?.call()?.push(MaterialPageRoute(builder: (_) => JobScreen(job: j)));
    }
  }

  void done() {
    if (_recording) { _stopVideo().then((_) { if (mounted) Navigator.pop(context, CamResult(List.of(shots), collection: collection)); }); return; }
    Navigator.pop(context, CamResult(List.of(shots), collection: collection));
  }

  IconData get _flashIcon => switch (flash) { FlashMode.auto => Icons.flash_auto, FlashMode.always => Icons.flash_on, FlashMode.torch => Icons.highlight, _ => Icons.flash_off };
  String get _recLabel {
    if (!_recording || _recStarted == null) return '';
    final s = DateTime.now().difference(_recStarted!).inSeconds;
    return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext c) {
    final ready = cam != null && cam!.value.isInitialized;
    const dim = Colors.white70;
    Widget round(Key k, IconData i, String tip, VoidCallback? on, {Color? bg}) => IconButton(key: k, tooltip: tip, onPressed: on, icon: Icon(i, color: Colors.white), style: IconButton.styleFrom(backgroundColor: bg ?? Colors.black38));
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        key: const Key('app_camera'),
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xs),
              child: Row(children: [
                round(const Key('cam_close'), Icons.close, 'Close', () => shots.isEmpty && !_recording ? Navigator.pop(c) : done()),
                const SizedBox(width: Space.s),
                Expanded(
                  child: widget.multi
                      ? InkWell(
                          key: const Key('cam_collection'),
                          onTap: _recording ? null : nameCollection,
                          borderRadius: BorderRadius.circular(Radii.m),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                            child: Row(children: [
                              Flexible(child: Text(collection.isEmpty ? 'Name this set' : collection, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: collection.isEmpty ? dim : Colors.white, fontWeight: FontWeight.w700))),
                              const SizedBox(width: 4),
                              const Icon(Icons.edit, size: 14, color: dim),
                            ]),
                          ))
                      : Text(widget.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                ),
                if (_recording) Padding(padding: const EdgeInsets.only(right: Space.s), child: Row(children: [const Icon(Icons.fiber_manual_record, color: Colors.redAccent, size: 14), const SizedBox(width: 4), Text(_recLabel, key: const Key('cam_rec_time'), style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w800))])),
                round(const Key('cam_flash'), _flashIcon, 'Flash', ready || demo ? _flash : null),
                const SizedBox(width: Space.xs),
                round(const Key('cam_flip'), Icons.cameraswitch, _back.length > 1 ? 'Switch lens / camera' : 'Switch camera', _cams.length > 1 && !_recording ? _flip : null),
              ]),
            ),
            Expanded(
              child: LayoutBuilder(builder: (c, k) => GestureDetector(
                    key: const Key('cam_preview'),
                    onTapUp: (d) => _tapFocus(d, k),
                    onScaleStart: (_) => _pinchStart = zoom,
                    onScaleUpdate: (d) { if (d.pointerCount > 1 && !_recording) _setZoom(_pinchStart * d.scale); },
                    child: Stack(fit: StackFit.expand, children: [
                      if (ready) ClipRect(child: FittedBox(fit: BoxFit.cover, child: SizedBox(width: k.maxWidth, height: k.maxWidth * cam!.value.aspectRatio, child: CameraPreview(cam!))))
                      else if (demo) const ColoredBox(color: Color(0xFF1A1A1A), child: Center(child: Icon(Icons.photo_camera, color: Colors.white24, size: 72)))
                      else if (_failed) Center(child: Padding(padding: const EdgeInsets.all(Space.l), child: Column(mainAxisSize: MainAxisSize.min, children: [
                            const Text("The in-app camera couldn't start.", style: TextStyle(color: Colors.white)),
                            const SizedBox(height: Space.s),
                            FilledButton.tonalIcon(key: const Key('cam_fallback'), onPressed: _fallbackPhoto, icon: const Icon(Icons.photo_camera), label: const Text('Use the phone camera')),
                          ])))
                      else const Center(child: CircularProgressIndicator(color: Colors.white54)),
                      if (_focus != null) Positioned(left: _focus!.dx - 32, top: _focus!.dy - 32, child: IgnorePointer(child: Container(key: const Key('cam_focus_ring'), width: 64, height: 64, decoration: BoxDecoration(border: Border.all(color: Colors.amber, width: 1.5), borderRadius: BorderRadius.circular(8))))),
                      if (ready && _maxZoom > _minZoom && !_recording)
                        Positioned(left: Space.xl, right: Space.xl, bottom: Space.s, child: Row(children: [
                          Text(_lensLabel.isEmpty ? '${zoom.toStringAsFixed(1)}×' : _lensLabel, key: const Key('cam_zoom_label'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                          Expanded(child: Slider(key: const Key('cam_zoom'), value: zoom, min: _minZoom, max: _maxZoom, activeColor: Colors.white, inactiveColor: Colors.white24, onChanged: _setZoom)),
                        ])),
                      if (_back.length > 1 && !_recording)
                        Positioned(top: Space.s, right: Space.s, child: Wrap(spacing: 4, children: [
                          for (final b in _back)
                            ActionChip(
                              key: Key('cam_lens_${b.lensType.name}'),
                              label: Text(switch (b.lensType) { CameraLensType.ultraWide => '0.5×', CameraLensType.telephoto => '2×', _ => '1×' }, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                              backgroundColor: _cams[_camIx] == b ? Colors.white : Colors.black45,
                              labelStyle: TextStyle(color: _cams[_camIx] == b ? Colors.black : Colors.white),
                              visualDensity: VisualDensity.compact,
                              onPressed: () async {
                                _camIx = _cams.indexOf(b);
                                final old = cam; setState(() => cam = null); await old?.dispose(); await _start();
                              },
                            ),
                        ])),
                    ]),
                  )),
            ),
            if (widget.multi)
              SizedBox(
                height: 72,
                child: shots.isEmpty
                    ? const Center(child: Text('Photos and videos collect here. Tap one to name it.', style: TextStyle(color: Colors.white38, fontSize: 12)))
                    : ListView.separated(
                        key: const Key('cam_strip'),
                        scrollDirection: Axis.horizontal,
                        reverse: true,
                        padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s),
                        itemCount: shots.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 6),
                        itemBuilder: (_, r) {
                          final i = shots.length - 1 - r, s = shots[i];
                          return InkWell(
                            key: Key('cam_thumb_$i'),
                            onTap: _recording ? null : () => editShot(i),
                            child: Stack(children: [
                              ClipRRect(borderRadius: BorderRadius.circular(6), child: Image(image: s.thumb, width: 56, height: 56, fit: BoxFit.cover)),
                              if (s.isVideo) Positioned(left: 2, top: 2, child: Container(key: Key('cam_vid_badge_$i'), padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1), decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(3)), child: const Icon(Icons.videocam, size: 12, color: Colors.white))),
                              if (s.name.isNotEmpty || s.note.isNotEmpty) const Positioned(right: 2, bottom: 2, child: Icon(Icons.sticky_note_2, size: 14, color: Colors.amber)),
                            ]),
                          );
                        }),
              ),
            // Gallery · Photo shutter · Video shutter · Done  — both shutters always visible, no mode toggle
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.m, Space.xs, Space.m, Space.s),
              child: Row(children: [
                SizedBox(width: 56, child: round(const Key('cam_gallery'), Icons.photo_library_outlined, 'Gallery', _recording ? null : gallery)),
                const Spacer(),
                // Photo shutter
                Semantics(
                  button: true, label: 'Take photo',
                  child: GestureDetector(
                    key: const Key('shutter'),
                    onTap: _recording ? null : shootPhoto,
                    child: Opacity(
                      opacity: _recording ? .35 : 1,
                      child: Container(width: 64, height: 64, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)), padding: const EdgeInsets.all(4), child: const DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white))),
                    ),
                  ),
                ),
                const SizedBox(width: Space.l),
                // Video shutter — tap to start, tap again to stop
                Semantics(
                  button: true, label: _recording ? 'Stop recording' : 'Record video',
                  child: GestureDetector(
                    key: const Key('cam_video'),
                    onTap: toggleVideo,
                    child: Container(
                      width: 64, height: 64,
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _recording ? Colors.redAccent : Colors.white, width: 3)),
                      padding: const EdgeInsets.all(14),
                      child: AnimatedContainer(duration: const Duration(milliseconds: 150), decoration: BoxDecoration(color: Colors.redAccent, borderRadius: BorderRadius.circular(_recording ? 6 : 20))),
                    ),
                  ),
                ),
                const Spacer(),
                SizedBox(
                  width: 72,
                  child: widget.multi && shots.isNotEmpty && !_recording
                      ? FilledButton(key: const Key('cam_done'), onPressed: done, style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 8)), child: Text('Done · ${shots.length}', style: const TextStyle(fontSize: 12)))
                      : const SizedBox.shrink(),
                ),
              ]),
            ),
            if (widget.allowMoveToJob && shots.isNotEmpty && !_recording)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.s),
                child: TextButton.icon(key: const Key('cam_move_job'), onPressed: moveToJob, style: TextButton.styleFrom(foregroundColor: Colors.white70), icon: const Icon(Icons.drive_file_move_outline, size: 18), label: const Text('Move to a new job')),
              ),
          ]),
        ),
      ),
    );
  }
}

NavigatorState? Function()? navigatorForJobs;
