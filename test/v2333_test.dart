import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/presets.dart';

void main() {
  final gc = File('assets/presets/dolphin_default_gcpad.ini').readAsStringSync();
  final wii = File('assets/presets/dolphin_default_wiimote.ini').readAsStringSync();

  test('bundled defaults carry DualSense key assignments', () {
    expect(isPlaceholderProfile(gc), isFalse);
    expect(hasButtonKeys(gc, 'Profile'), isTrue);
    expect(hasButtonKeys(wii, 'Profile'), isTrue);
  });

  Future<(Map<String, String>, ControlsResult)> run(Map<String, String> fs, {String? g, String? w}) async {
    final r = await writeDolphinControls((p) async => fs[p], (p, t) async => fs[p] = t, gc: g ?? gc, wii: w ?? wii);
    return (fs, r);
  }

  test('Set up writes profiles and active files that contain the Buttons/ keys (fresh Dolphin)', () async {
    final (fs, r) = await run({});
    final prof = fs['Config/Profiles/GCPad/Black Book default.ini']!;
    expect(prof, contains('Buttons/A = `Button A`'));
    expect(fs['Config/Profiles/Wiimote/Black Book default.ini'], contains('Buttons/A'));
    expect(hasButtonKeys(fs['Config/GCPadNew.ini']!, 'GCPad1'), isTrue);
    expect(fs['Config/GCPadNew.ini'], contains('Device = Android/1/DualSense Wireless Controller'));
    expect(hasButtonKeys(fs['Config/WiimoteNew.ini']!, 'Wiimote1'), isTrue);
    expect(fs['Config/WiimoteNew.ini'], contains('Source = 1'));
    expect([r.gcProfile, r.gcActive, r.wiiProfile, r.wiiActive], [true, true, true, true]);
  });

  test('existing CRLF / BOM Dolphin files: [GCPad1] replaced, other ports kept, backup made', () async {
    const old = '\uFEFF[GCPad1]\r\nDevice = Android/0/Touchscreen\r\n[GCPad2]\r\nDevice = Android/0/Other\r\nButtons/A = `X`\r\n';
    final (fs, r) = await run({'Config/GCPadNew.ini': old, 'Config/WiimoteNew.ini': '[Wiimote1]\nSource = 2\n'});
    final g = fs['Config/GCPadNew.ini']!;
    expect(RegExp(r'\[GCPad1\]').allMatches(g).length, 1, reason: 'no duplicate section after a BOM');
    expect(hasButtonKeys(g, 'GCPad1'), isTrue);
    expect(g, contains('[GCPad2]'));
    expect(g, isNot(contains('Touchscreen')));
    expect(fs['Config/GCPadNew.ini.blackbook-backup'], old);
    expect(fs['Config/WiimoteNew.ini'], isNot(contains('Source = 2')));
    expect(r.gcActive && r.wiiActive, isTrue);
  });

  test('a file that reads back blank (Dolphin overwrote it) is reported, not claimed as done', () async {
    final fs = <String, String>{};
    final r = await writeDolphinControls((p) async => p == 'Config/GCPadNew.ini' ? '[GCPad1]\nDevice = Android/0/Touchscreen\n' : fs[p], (p, t) async => fs[p] = t, gc: gc, wii: wii);
    expect(r.gcProfile, isTrue);
    expect(r.gcActive, isFalse);
  });

  test('hasButtonKeys ignores other sections and empty values', () {
    expect(hasButtonKeys('[GCPad2]\nButtons/A = `A`\n[GCPad1]\nButtons/A = \n', 'GCPad1'), isFalse);
  });
}
