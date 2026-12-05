import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:typed_data';
import 'package:fix_it/emu_cores.dart';
import 'package:fix_it/emu_store.dart';
import 'package:fix_it/ext_emu.dart';
import 'package:fix_it/library.dart';

void main() {
  test('package ids: NetherSX2 GitHub and Play builds, Dolphin and forks', () {
    final ps2 = extApp('nethersx2'), gc = extApp('dolphin');
    expect(ps2.pkgs, containsAll(['xyz.aethersx2.android', 'com.theemulatorapp.nethersx2']));
    expect(gc.pkgs, containsAll(['org.dolphinemu.dolphinemu', 'org.dolphinemu.mmjr', 'org.dolphinemu.handheld']));
    expect(ps2.sources.any((s) => s.play == 'com.theemulatorapp.nethersx2'), isTrue);
    expect(ps2.sources.any((s) => s.url.contains('github.com/Trixarian/NetherSX2-patch')), isTrue);
    expect(ps2.getIt.toLowerCase(), isNot(contains('not on google play')));
  });
  test('launch style per package', () {
    final ps2 = extApp('nethersx2'), gc = extApp('dolphin');
    expect(modeForPkg('xyz.aethersx2.android', ps2), 'aether');
    expect(modeForPkg('com.theemulatorapp.nethersx2', ps2), 'view');
    expect(modeForPkg('org.dolphinemu.handheld', gc), 'dolphin');
    expect(modeForPkg('com.other.app', gc), 'view');
  });
  test('a chosen app wins and is remembered', () async {
    SharedPreferences.setMockInitialValues({});
    final ps2 = extApp('nethersx2');
    ExtLauncher.have = {'xyz.aethersx2.android'};
    expect(ExtLauncher.pkgFor(ps2), 'xyz.aethersx2.android');
    await ExtLauncher.choose(ps2, 'com.my.ps2');
    expect(ExtLauncher.pkgFor(ps2), 'com.my.ps2');
    expect((await SharedPreferences.getInstance()).getString('bb_extpick_v2293.nethersx2'), 'com.my.ps2');
    await ExtLauncher.choose(ps2, null);
    expect(ExtLauncher.pkgFor(ps2), 'xyz.aethersx2.android');
  });
  test('manifest can see every package id and launchable apps', () {
    final m = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    for (final a in kExtApps) { for (final p in a.pkgs) { expect(m, contains('<package android:name="$p" />')); } }
    expect(m, contains('android.intent.category.LAUNCHER"/></intent>'));
  });
  test('per-console Add: case-insensitive types, unknown accepted with a warning', () {
    final ps1 = consoleById('psx'), gc = consoleById('gcwii'), ps2 = consoleById('ps2');
    for (final e in ['cue', 'BIN', 'img', 'Iso', 'chd', 'pbp', 'm3u', 'ecm', 'mdf', 'ccd', 'cbn', 'exe']) {
      final (k, w) = addChoice('Metal Gear Solid (Disc 1).$e', 700 << 20, ps1);
      expect(k.single.id, 'psx', reason: e); expect(w, isNull, reason: e);
    }
    for (final e in ['iso', 'GCM', 'rvz', 'wbfs', 'wia', 'ciso', 'gcz', 'dol', 'elf', 'tgc', 'wad']) { expect(addChoice('Game.$e', 1400 << 20, gc).$2, isNull, reason: e); }
    for (final e in ['iso', 'chd', 'cso', 'ZSO', 'gz', 'bin', 'elf']) { expect(addChoice('Game.$e', 3000 << 20, ps2).$2, isNull, reason: e); }
    final (k, w) = addChoice('mystery.xyz', 10, gc);
    expect(k.single.id, 'gcwii'); expect(w, contains('Added anyway'));
    expect(detectConsoles('Metal Gear Solid (USA) (Disc 1).BIN ', 700 << 20).map((x) => x.id), ['psx']);
  });
  test('PS1 .bin gets a cue; two discs become one game via m3u', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('bb2293');
    EmuStore.root = () async => dir;
    final s = EmuStore();
    Uint8List disc(int n) => Uint8List.fromList(List.generate(4096, (i) => (i * n) & 255));
    final d1 = await s.importBytes('Metal Gear Solid (USA) (Disc 1).bin', disc(3));
    expect(d1.ext, 'cue');
    final cue = File('${dir.path}/roms/${d1.id}.cue').readAsStringSync();
    expect(cue, contains('FILE "${d1.id}.bin" BINARY')); expect(cue, contains('MODE2/2352'));
    expect(File('${dir.path}/roms/${d1.id}.bin').existsSync(), isTrue);
    final d2 = await s.importBytes('Metal Gear Solid (USA) (Disc 2).BIN', disc(5));
    final g = s.roms.firstWhere((r) => r.ext == 'm3u');
    expect(g.name, 'Metal Gear Solid'); expect(g.discs, [d1.id, d2.id]);
    expect(d1.partOf, g.id); expect(d2.partOf, g.id);
    expect(File('${dir.path}/roms/${g.id}.m3u').readAsStringSync(), '${d1.id}.cue\n${d2.id}.cue');
    expect(s.grouped.single.$2.map((r) => r.id), [g.id]);
    final again = EmuStore()..fromJson(s.toJson());
    expect(again.roms.firstWhere((r) => r.id == g.id).discs, g.discs);
    expect(discNo('X [CD 2]'), 2); expect(discNo('X (Disk 1 of 2)'), 1); expect(discNo('X'), isNull);
    expect(detect('a.cue')!.$2.id, sysPsx.id);
  });
  test('Get app goes to Dolphin on Play, NetherSX2 on GitHub', () {
    expect(extApp('dolphin').getApp.play, 'org.dolphinemu.dolphinemu');
    expect(extApp('nethersx2').getApp.url, 'https://github.com/Trixarian/NetherSX2-patch/releases');
  });
}
