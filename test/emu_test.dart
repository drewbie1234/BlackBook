import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/emu_cores.dart';
import 'package:fix_it/emu_store.dart';
import 'package:fix_it/emu_screen.dart';

Uint8List fakeRom(int seed) => Uint8List.fromList(List.generate(4096, (i) => (i * 7 + seed) & 255));

void main() {
  late Directory tmp;
  final calls = <MethodCall>[];
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('emu');
    EmuStore.root = () async => tmp;
    EmuStore.i.fromJson({});
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(EmuHost.channel, (c) async {
      calls.add(c);
      return null;
    });
  });
  tearDown(() => tmp.delete(recursive: true));

  test('registry: auto-detect system by extension', () {
    expect(detect('Pokemon - FireRed (USA).gba')!.$2.id, 'gba');
    expect(detect('tetris.GB')!.$2.id, 'gb');
    expect(detect('zelda.gbc')!.$1.id, 'mgba_libretro');
    expect(detect('notes.txt'), isNull);
    expect(detect('Kart.sfc')!.$1.id, 'bsnes_libretro');
    expect(detect('brawl.MD')!.$2.id, 'md');
    expect(detect('x.gen')!.$1.id, 'clownmdemu_libretro');
    expect(netplaySystems.map((s) => s.id), ['snes', 'md', 'psx']);
    expect(detect('Racer (Disc 1).chd')!.$1.id, 'pcsx_rearmed_libretro');
    expect(detect('game.pbp')!.$2.id, 'psx');
    expect(pcsxCore.portDevice, 0x205, reason: 'DualShock');
    expect(psxLayout.stick, isTrue);
    expect(pcsxCore.bios!.size, 512 * 1024);
    expect(sysMd.layout.face.map((k) => k.label), ['A', 'B', 'C', 'X', 'Y', 'Z']);
    expect(bsnesCore.fixed['bsnes_entropy'], 'None', reason: 'netplay needs identical power-on');
    expect(allExtensions, containsAll(['gba', 'gb', 'gbc']));
    for (final c in kCores) {
      expect(c.licence, isNotEmpty);
      expect(c.notice, contains(c.name));
    }
  });

  test('registry: a new core plugs in with one entry', () {
    const nes = EmuSystem('nes', 'NES', 'NES', ['nes'], gbLayout, 4 / 3, 0xFFE53935);
    const fake = EmuCore(id: 'fceumm_libretro', name: 'FCEUmm', version: '1', licence: 'GPL-2.0', licenceUrl: '', sourceUrl: '', notice: 'FCEUmm', systems: [nes]);
    expect(detect('smb.nes', cores: [...kCores, fake])!.$1.id, 'fceumm_libretro');
  });

  test('titles, masks and d-pad zones', () {
    expect(titleOf('Pokemon - FireRed Version (USA, Europe) (Rev 1).gba'), 'Pokemon - FireRed Version');
    expect(titleOf('my_game.gbc'), 'my game');
    expect(maskOf([Pad.a, Pad.start]), (1 << 8) | (1 << 3));
    expect(DPad.dirsAt(const Offset(75, 75), 150), isEmpty);
    expect(DPad.dirsAt(const Offset(75, 5), 150), {Pad.up});
    expect(DPad.dirsAt(const Offset(145, 145), 150), {Pad.down, Pad.right});
  });

  test('import, group, dedupe, remove keeps saves, backup/restore re-links by checksum', () async {
    final s = EmuStore.i;
    final a = await s.importBytes('Alpha (USA).gba', fakeRom(1));
    await s.importBytes('Beta.gb', fakeRom(2));
    await s.importBytes('Alpha copy.gba', fakeRom(1)); // same bytes → same entry
    expect(s.roms.length, 2);
    expect(s.grouped.map((g) => g.$1.id), ['gba', 'gb']);
    expect(() => s.importBytes('x.zip', fakeRom(3)), throwsA(isA<String>()));
    await File(await s.sramPath(a)).writeAsBytes([1, 2, 3]);
    await File(await s.statePath(a, 2)).writeAsBytes([9, 9]);
    final media = <String, Uint8List>{};
    final j = await s.backup((b, ext) { final n = 'media/${media.length}.$ext'; media[n] = b; return n; });
    expect((j['saves'] as List).length, 2);
    expect(j.toString(), isNot(contains('roms/'))); // games themselves never go in backups
    // new phone
    await tmp.delete(recursive: true); await tmp.create();
    s.fromJson({});
    expect(await s.restore(j, (n) => media[n]), 2);
    final r = s.roms.firstWhere((x) => x.id == a.id);
    expect(r.present, isFalse);
    expect(await File(await s.sramPath(r)).readAsBytes(), [1, 2, 3]);
    await s.importBytes('Alpha (USA).gba', fakeRom(1));
    expect(s.roms.firstWhere((x) => x.id == a.id).present, isTrue);
    await s.remove(r);
    expect(await File(await s.sramPath(r)).exists(), isTrue);
  });

  testWidgets('Arcade shows the own-games note and groups by system', (t) async {
    await t.runAsync(() async { await EmuStore.i.importBytes('Alpha.gba', fakeRom(1)); await EmuStore.i.importBytes('Beta.gbc', fakeRom(2)); });
    t.view.physicalSize = const Size(1080, 2340); t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: ArcadeScreen()));
    await t.pump();
    await t.scrollUntilVisible(find.text('Alpha'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text(ownGamesNote), findsOneWidget);
    expect(find.byKey(const Key('sys_gb')), findsOneWidget, reason: 'v2.28: GB, GBC and GBA share one console group');
    expect(find.text('Beta'), findsOneWidget);
    expect(find.text('Alpha'), findsOneWidget);
  });

  testWidgets('player: touch and controller buttons send one libretro mask; pause panel', (t) async {
    t.view.physicalSize = const Size(1080, 2340); t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final r = (await t.runAsync(() => EmuStore.i.importBytes('Alpha.gba', fakeRom(1))))!;
    EmuStore.i.haptics = false;
    final key = GlobalKey<PlayScreenState>();
    await t.pumpWidget(MaterialApp(home: PlayScreen(key: key, rom: r, demoFrame: MemoryImage(Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, 0, 0, 0, 1, 8, 2, 0, 0, 0, 144, 119, 83, 222, 0, 0, 0, 12, 73, 68, 65, 84, 120, 156, 99, 96, 96, 96, 0, 0, 0, 4, 0, 1, 246, 23, 56, 85, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130])))));
    await t.pump();
    expect(find.byKey(const Key('pad_A')), findsOneWidget);
    expect(find.byKey(const Key('pad_L')), findsOneWidget);
    final g = await t.startGesture(t.getCenter(find.byKey(const Key('pad_A'))));
    await t.pump();
    expect(key.currentState!.sent, 1 << Pad.a);
    await t.sendKeyDownEvent(LogicalKeyboardKey.gameButtonStart);
    expect(key.currentState!.sent, (1 << Pad.a) | (1 << Pad.start));
    await g.up(); await t.sendKeyUpEvent(LogicalKeyboardKey.gameButtonStart);
    await t.pump();
    expect(key.currentState!.sent, 0);
    await t.tap(find.byKey(const Key('emu_menu')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('pause_panel')), findsOneWidget);
    expect(find.byKey(const Key('save_slot_3')), findsOneWidget);
    await t.tap(find.byKey(const Key('emu_ff_switch')));
    await t.pump();
    expect(key.currentState!.fast, isTrue);
  });

  test('v2.23 BIOS slot: size-checked, stored in the system folder, removable', () async {
    final b = pcsxCore.bios!;
    expect(await EmuStore.i.biosFiles(b), isEmpty);
    expect(() => EmuStore.i.importBios(b, 'notes.bin', Uint8List(1000)), throwsA(contains('expected 512 KB')));
    final n = await EmuStore.i.importBios(b, 'SCPH1001.BIN', Uint8List(512 * 1024));
    expect(n, 'scph1001.bin');
    expect(await EmuStore.i.biosFiles(b), ['scph1001.bin']);
    await EmuStore.i.removeBios(n);
    expect(await EmuStore.i.biosFiles(b), isEmpty);
  });
}
