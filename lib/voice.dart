// v2.0 – Real voice notes: record m4a/AAC (record), timer, live level meter, pause/resume, stop, discard, save.
// Optional on-device transcription during recording (speech_to_text, Android offline recogniser).
// Master copy in app storage (vault: AES-GCM encrypted). In-app playback with just_audio (play/pause, scrub).
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'data.dart';
import 'ds.dart';
import 'vault.dart' show VaultStore;
import 'video_io.dart' if (dart.library.js_interop) 'video_io_web.dart' as vio;

/// Settings: transcribe while recording (on by default; uses the phone's offline recogniser when available).
final transcribeVoice = ValueNotifier<bool>(true);

/// Opens the recording sheet. Returns the saved note, or null if discarded.
Future<VoiceNote?> recordVoice(BuildContext c, {bool sensitive = false}) => showModalBottomSheet<VoiceNote>(
    context: c, isScrollControlled: true, isDismissible: false, enableDrag: false, useRootNavigator: true, builder: (_) => RecordSheet(sensitive: sensitive));

class RecordSheet extends StatefulWidget {
  final bool sensitive;
  final bool demo;
  const RecordSheet({super.key, this.sensitive = false, this.demo = false});
  @override
  State<RecordSheet> createState() => _RecordState();
}

enum _St { starting, recording, paused, saving, error }

class _RecordState extends State<RecordSheet> {
  final rec = AudioRecorder();
  final stt = SpeechToText();
  _St st = _St.starting;
  String? error, sttNote;
  final level = <double>[];
  final words = TextEditingController();
  String _done = ''; // finished recogniser segments
  Duration elapsed = Duration.zero;
  Timer? tick;
  StreamSubscription<Amplitude>? amp;
  bool sttOn = false;

  @override
  void initState() {
    super.initState();
    widget.demo ? _demo() : _start();
  }

  void _demo() {
    st = _St.recording;
    elapsed = const Duration(seconds: 12);
    level.addAll([for (var i = 0; i < 60; i++) (0.25 + 0.6 * ((i * 37) % 11) / 11)]);
    words.text = 'Spindle bearing noisy above 3000 rpm, check grease and preload next shutdown';
  }

  Future<void> _start() async {
    try {
      if (!await rec.hasPermission()) throw 'Microphone permission is needed to record';
      final path = kIsWeb ? '' : '${(await getTemporaryDirectory()).path}/fixit_rec_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await rec.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 44100, numChannels: 1), path: path);
      amp = rec.onAmplitudeChanged(const Duration(milliseconds: 100)).listen((a) {
        final v = ((a.current + 50) / 50).clamp(0.02, 1.0);
        setState(() { level.add(v); if (level.length > 60) level.removeAt(0); });
      });
      tick = Timer.periodic(const Duration(milliseconds: 200), (_) { if (st == _St.recording) setState(() => elapsed += const Duration(milliseconds: 200)); });
      setState(() => st = _St.recording);
      if (transcribeVoice.value) _listen(first: true);
    } catch (e) {
      setState(() { st = _St.error; error = e is String ? e : 'Couldn\'t start recording'; });
    }
  }

  /// The recogniser stops after a pause in speech, so restart it while recording and keep the text.
  Future<void> _listen({bool first = false}) async {
    try {
      if (first) {
        sttOn = await stt.initialize(onStatus: (s) { if ((s == 'done' || s == 'notListening') && st == _St.recording && mounted) _listen(); }, onError: (e) { if (mounted && e.permanent) setState(() => sttNote = 'Live transcript unavailable on this phone right now. You can type one.'); });
        if (!sttOn) { setState(() => sttNote = 'Speech recognition isn\'t available. You can type a transcript.'); return; }
      }
      if (!sttOn || stt.isListening || st != _St.recording) return;
      _done = words.text;
      await stt.listen(
          onResult: (r) { if (mounted) setState(() => words.text = [_done, r.recognizedWords].where((x) => x.trim().isNotEmpty).join(' ')); },
          listenOptions: SpeechListenOptions(onDevice: true, listenMode: ListenMode.dictation, partialResults: true, cancelOnError: false, pauseFor: const Duration(seconds: 8), listenFor: const Duration(minutes: 10)));
    } catch (_) {
      if (mounted) setState(() => sttNote = 'Live transcript unavailable. You can type one.');
    }
  }

  Future<void> _pause() async {
    if (st == _St.recording) {
      await rec.pause();
      await stt.stop();
      setState(() => st = _St.paused);
    } else if (st == _St.paused) {
      await rec.resume();
      setState(() => st = _St.recording);
      if (transcribeVoice.value) _listen();
    }
  }

  Future<void> _discard() async {
    if (!widget.demo) { await stt.cancel(); await rec.cancel(); }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _save() async {
    if (widget.demo) { Navigator.pop(context, VoiceNote(asset: 'assets/demo/voice.m4a', ms: 4000, transcript: words.text)); return; }
    setState(() => st = _St.saving);
    try {
      await stt.stop();
      final out = await rec.stop();
      if (out == null) throw 'no file';
      final ms = elapsed.inMilliseconds;
      final note = await storeVoice(out, ms: ms, transcript: words.text.trim(), sensitive: widget.sensitive);
      if (mounted) Navigator.pop(context, note);
    } catch (_) {
      if (mounted) setState(() { st = _St.error; error = 'Couldn\'t save the recording'; });
    }
  }

  @override
  void dispose() {
    tick?.cancel();
    amp?.cancel();
    rec.dispose();
    super.dispose();
  }

  String get _time => '${elapsed.inMinutes}:${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext c) {
    final col = AppColors.section['Notes']!;
    final live = st == _St.recording;
    return SafeArea(
        child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.l),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                IconBadge(Icons.mic, col),
                const SizedBox(width: Space.m),
                Expanded(child: Text(st == _St.paused ? 'Paused' : st == _St.saving ? 'Saving…' : st == _St.error ? 'Recording problem' : 'Recording', style: Theme.of(c).textTheme.titleLarge)),
                if (live) Container(width: 12, height: 12, decoration: const BoxDecoration(color: AppColors.danger, shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Text(_time, style: Theme.of(c).textTheme.headlineSmall?.copyWith(fontFeatures: AppText.tabular)),
              ]),
              const SizedBox(height: Space.m),
              if (st == _St.error)
                Banner2(error ?? 'Error', color: AppColors.danger, icon: Icons.mic_off)
              else
                SizedBox(
                    height: 56,
                    child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                      for (var i = 0; i < 60; i++)
                        Expanded(
                            child: Center(
                                child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 90),
                                    width: 3,
                                    height: 4 + 50 * (i < 60 - level.length ? 0.02 : level[i - (60 - level.length)]) * (live ? 1 : 0.4),
                                    decoration: BoxDecoration(color: col.withValues(alpha: live ? 1 : 0.4), borderRadius: BorderRadius.circular(2))))),
                    ])),
              const SizedBox(height: Space.m),
              TextField(key: const Key('voice_transcript'), controller: words, minLines: 2, maxLines: 5, decoration: InputDecoration(labelText: transcribeVoice.value ? 'Transcript (live, editable)' : 'Transcript (optional)', prefixIcon: const Icon(Icons.subject))),
              if (sttNote != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(sttNote!, style: const TextStyle(fontSize: 12))),
              const SizedBox(height: Space.m),
              Row(children: [
                Expanded(child: TertiaryButton('Discard', key: const Key('voice_discard'), icon: Icons.delete_outline, onPressed: st == _St.saving ? null : _discard)),
                Expanded(child: SecondaryButton(st == _St.paused ? 'Resume' : 'Pause', key: const Key('voice_pause'), icon: st == _St.paused ? Icons.fiber_manual_record : Icons.pause, onPressed: st == _St.recording || st == _St.paused ? _pause : null)),
                const SizedBox(width: Space.s),
                Expanded(child: PrimaryButton('Save', key: const Key('voice_save'), icon: Icons.stop, onPressed: st == _St.recording || st == _St.paused ? _save : null)),
              ]),
            ])));
  }
}

/// Copy the recording into app storage (vault: encrypted) and build the note.
Future<VoiceNote> storeVoice(String src, {required int ms, String transcript = '', bool sensitive = false}) async {
  if (kIsWeb) return VoiceNote(url: src, ms: ms, transcript: transcript);
  final master = await vio.copyIn(src, 'm4a');
  await vio.remove(src);
  final size = await vio.sizeOf(master);
  if (sensitive) {
    final sealed = await VaultStore.i.sealBlob(await vio.readBytes(master));
    final p = await vio.writeBytes(sealed, 'enc');
    await vio.remove(master);
    return VoiceNote(path: p, ms: ms, size: size, transcript: transcript, enc: true);
  }
  return VoiceNote(path: master, ms: ms, size: size, transcript: transcript);
}

Future<void> deleteVoiceFile(VoiceNote v) async { if (v.path != null) await vio.remove(v.path!); }

/// Inline player: play/pause, scrub, time; transcript below (tap to edit when [onEdit] is given).
class VoicePlayer extends StatefulWidget {
  final VoiceNote note;
  final VoidCallback? onEdit;
  final Widget? trailing;
  const VoicePlayer(this.note, {super.key, this.onEdit, this.trailing});
  @override
  State<VoicePlayer> createState() => _VoicePlayerState();
}

class _VoicePlayerState extends State<VoicePlayer> {
  AudioPlayer? p;
  String? temp;
  bool loading = false;

  Future<void> _ensure() async {
    if (p != null) return;
    setState(() => loading = true);
    final n = widget.note;
    final pl = AudioPlayer();
    try {
      if (n.asset != null) {
        await pl.setAsset(n.asset!);
      } else if (n.url != null) {
        await pl.setUrl(n.url!);
      } else if (n.enc) {
        temp = await vio.writeTemp(await VaultStore.i.openBlob(await vio.readBytes(n.path!)), 'm4a');
        await pl.setFilePath(temp!);
      } else {
        await pl.setFilePath(n.path!);
      }
      pl.playerStateStream.listen((s) { if (s.processingState == ProcessingState.completed) { pl.pause(); pl.seek(Duration.zero); } });
      p = pl;
    } catch (_) {
      await pl.dispose();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Couldn\'t play this voice note')));
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  void dispose() {
    p?.dispose();
    if (temp != null) vio.remove(temp!); // decrypted vault copy removed after playback
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final n = widget.note, col = AppColors.section['Notes']!;
    final total = Duration(milliseconds: n.ms);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        p == null
            ? IconButton.filledTonal(key: const Key('voice_play'), tooltip: 'Play', onPressed: loading ? null : () async { await _ensure(); p?.play(); }, icon: loading ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(Icons.play_arrow, color: col))
            : StreamBuilder<PlayerState>(
                stream: p!.playerStateStream,
                builder: (_, s) => IconButton.filledTonal(tooltip: s.data?.playing == true ? 'Pause' : 'Play', onPressed: () => s.data?.playing == true ? p!.pause() : p!.play(), icon: Icon(s.data?.playing == true ? Icons.pause : Icons.play_arrow, color: col))),
        Expanded(
            child: p == null
                ? Slider(value: 0, onChanged: null, activeColor: col)
                : StreamBuilder<Duration>(
                    stream: p!.positionStream,
                    builder: (_, s) {
                      final d = p!.duration ?? total;
                      final pos = (s.data ?? Duration.zero).inMilliseconds.clamp(0, d.inMilliseconds == 0 ? 1 : d.inMilliseconds).toDouble();
                      return Slider(value: pos, max: d.inMilliseconds == 0 ? 1 : d.inMilliseconds.toDouble(), activeColor: col, onChanged: (v) => p!.seek(Duration(milliseconds: v.round())));
                    })),
        Text(n.duration, style: const TextStyle(fontFeatures: AppText.tabular)),
        if (n.enc) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.lock, size: 14)),
        ?widget.trailing,
      ]),
      InkWell(
          onTap: widget.onEdit,
          child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
              child: Text(n.transcript.isEmpty ? 'No transcript · tap to add' : n.transcript, style: TextStyle(fontStyle: n.transcript.isEmpty ? FontStyle.italic : null)))),
    ]);
  }
}
