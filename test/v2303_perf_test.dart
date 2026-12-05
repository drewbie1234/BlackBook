// v2.30.3: Arcade with 400 games builds quickly and only builds the rows on screen. Prints PERF lines.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/emu_screen.dart' show ArcadeScreen;
import 'package:fix_it/emu_store.dart';
import 'package:fix_it/emu_cores.dart' show mgbaCore, bsnesCore, pcsxCore;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('Arcade with 400 games', (t) async {
    await t.binding.setSurfaceSize(const Size(412, 915));
    final now = DateTime.now();
    EmuStore.i.roms..clear()..addAll([
      for (var i = 0; i < 400; i++)
        Rom(id: 'p$i', name: 'Perf game $i', core: [mgbaCore.id, bsnesCore.id, pcsxCore.id][i % 3], system: ['gba', 'snes', 'psx'][i % 3], ext: ['gba', 'sfc', 'chd'][i % 3], bytes: (i + 1) << 16, added: now)
    ]);
    final sw = Stopwatch()..start();
    await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: const ArcadeScreen()));
    final first = sw.elapsedMicroseconds / 1000;
    final rows = find.textContaining('Perf game', skipOffstage: false).evaluate().length;
    sw.reset();
    for (var i = 0; i < 30; i++) { await t.drag(find.byKey(const Key('arcade_list')), const Offset(0, -300)); await t.pump(const Duration(milliseconds: 16)); }
    final scroll = sw.elapsedMicroseconds / 1000 / 30;
    expect(rows, lessThanOrEqualTo(8), reason: 'only the first rows of a long console are built');
    // ignore: avoid_print
    print('PERF arcade400 firstBuildMs=${first.toStringAsFixed(1)} rowsBuilt=$rows scrollStepMs=${scroll.toStringAsFixed(1)}');
    EmuStore.i.roms.clear();
  });
}
