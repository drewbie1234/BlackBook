// Perf probe (web build, opt-in with ?perf=…). Prints "PERF {json}" to the browser console.
// ?perf=1      startup marks (ms since main() started) + first frame.
// ?perf=scroll seeds 600 parts with photos, opens Parts, auto-scrolls and reports frame build/raster times.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'data.dart';
import 'parts.dart';
import 'emu_store.dart';
import 'emu_cores.dart' show mgbaCore, bsnesCore, pcsxCore;

final _sw = Stopwatch();
final _marks = <String, double>{};
String get perfMode => Uri.base.queryParameters['perf'] ?? '';
void perfStart() { _sw.start(); }
void perfMark(String n) { if (perfMode.isNotEmpty) _marks[n] = _sw.elapsedMicroseconds / 1000; }

void perfSeedParts() {
  if (perfMode != 'scroll') return;
  const pics = ['robot_arm', 'laser_cutting', 'control_panel', 'cmm_three', 'cnc_machine', 'edm_wire', 'turret_mill', 'cnc_handwheel'];
  final base = PartsStore.i.parts.length;
  for (var i = 0; i < 600; i++) {
    PartsStore.i.parts.add(PartRec('PX$i', 'PX-${1000 + i}', 'Perf part $i (DEMO)', 'Maker ${i % 7}', 'RS-$i', 'Bay ${i % 20}', PartsStore.i.parts[i % base].category,
        photos: [demo(pics[i % pics.length])]));
  }
}

/// v2.30.3 ?perf=arcade: 400 games over three consoles, then Arcade is opened and scrolled.
void perfSeedArcade() {
  if (perfMode != 'arcade') return;
  final now = DateTime.now();
  for (var i = 0; i < 400; i++) {
    final (core, sys) = [(mgbaCore.id, 'gba'), (bsnesCore.id, 'snes'), (pcsxCore.id, 'psx')][i % 3];
    EmuStore.i.roms.add(Rom(id: 'perf$i', name: 'Perf game $i', core: core, system: sys, ext: sys == 'psx' ? 'chd' : sys == 'snes' ? 'sfc' : 'gba', bytes: (i + 1) << 16, added: now, played: i % 5 == 0 ? now.subtract(Duration(minutes: i)) : null));
  }
}

/// [openParts] switches to the Parts tab before the scroll run.
void perfAfterRunApp({VoidCallback? openParts, VoidCallback? openArcade}) {
  if (perfMode.isEmpty) return;
  SchedulerBinding.instance.addPostFrameCallback((_) {
    perfMark('firstFrame');
    if (perfMode == '1') { debugPrint('PERF ${jsonEncode(_marks)}'); return; }
    if (perfMode == 'scroll') { openParts?.call(); Timer(const Duration(seconds: 3), _scroll); }
    if (perfMode == 'arcade') { final sw = Stopwatch()..start(); openArcade?.call(); SchedulerBinding.instance.addPostFrameCallback((_) => _marks['arcadeOpen'] = sw.elapsedMicroseconds / 1000); Timer(const Duration(seconds: 3), _scroll); }
  });
}

ScrollableState? _findScrollable() {
  ScrollableState? best;
  void visit(Element e) {
    if (e is StatefulElement && e.state is ScrollableState) {
      final s = e.state as ScrollableState;
      // finite lists only (the Shift calendar is endless)
      if (s.position.axis == Axis.vertical && s.position.maxScrollExtent.isFinite && s.position.maxScrollExtent > (best?.position.maxScrollExtent ?? 0)) best = s;
    }
    e.visitChildren(visit);
  }
  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return best;
}

Future<void> _scroll() async {
  final s = _findScrollable();
  if (s == null) { debugPrint('PERF {"error":"no scrollable"}'); return; }
  final t = <FrameTiming>[];
  void cb(List<FrameTiming> l) => t.addAll(l);
  SchedulerBinding.instance.addTimingsCallback(cb);
  final frames = <double>[];
  var last = Duration.zero;
  void tick(Duration d) { if (last != Duration.zero) frames.add((d - last).inMicroseconds / 1000); last = d; }
  var running = true;
  void loop(Duration d) { tick(d); if (running) SchedulerBinding.instance.scheduleFrameCallback(loop); }
  SchedulerBinding.instance.scheduleFrameCallback(loop);
  final sw = Stopwatch()..start();
  final max = s.position.maxScrollExtent;
  // 3 passes down and up at a brisk fling-like speed.
  for (var i = 0; i < 3; i++) {
    await s.position.animateTo(max, duration: const Duration(seconds: 4), curve: Curves.linear);
    await s.position.animateTo(0, duration: const Duration(seconds: 4), curve: Curves.linear);
  }
  running = false;
  await Future<void>.delayed(const Duration(milliseconds: 500));
  SchedulerBinding.instance.removeTimingsCallback(cb);
  frames.sort();
  double pct(List<double> l, double p) => l.isEmpty ? -1 : l[(l.length * p).clamp(0, l.length - 1).floor()];
  final build = t.map((x) => x.buildDuration.inMicroseconds / 1000).toList()..sort();
  final raster = t.map((x) => x.rasterDuration.inMicroseconds / 1000).toList()..sort();
  debugPrint('PERF ${jsonEncode({
    if (_marks.containsKey('arcadeOpen')) 'arcadeOpenMs': _marks['arcadeOpen'],
    'scrollMs': sw.elapsedMilliseconds, 'extentPx': max.round(), 'frames': frames.length,
    'frameP50': pct(frames, .5), 'frameP90': pct(frames, .9), 'frameP99': pct(frames, .99), 'over20ms': frames.where((f) => f > 20).length,
    'timings': t.length, 'buildP50': pct(build, .5), 'buildP90': pct(build, .9), 'rasterP50': pct(raster, .5), 'rasterP90': pct(raster, .9),
    'imageCacheMB': (PaintingBinding.instance.imageCache.currentSizeBytes / (1 << 20)).toStringAsFixed(1), 'imageCacheCount': PaintingBinding.instance.imageCache.currentSize,
  })}');
}
