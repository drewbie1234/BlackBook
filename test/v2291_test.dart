import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:fix_it/library.dart';
import 'package:fix_it/emu_screen.dart' show PlatformTile;

void main() {
  test('every platform listed, N64 later', () {
    final p = platforms(const []);
    expect(p.map((x) => x.$1.id), ['gb', 'gbc', 'gba', 'snes', 'md', 'psx', 'gcwii', 'ps2', 'n64']);
    expect(p.every((x) => x.$2.isEmpty), isTrue);
    expect(consoleById('n64').later, isTrue);
    expect(detectConsoles('mario.z64', 8 << 20), isEmpty);
  });
  test('platform info', () {
    expect(platformInfo(consoleById('snes')).runs, 'Built in');
    expect(platformInfo(consoleById('snes')).players, 4);
    expect(platformInfo(consoleById('psx')).bios, isTrue);
    expect(platformInfo(consoleById('ps2')).runs, 'Opens in NetherSX2');
    expect(platformInfo(consoleById('gcwii')).installed, isFalse);
    expect(detectConsoles('a.gbc', 1 << 20).map((k) => k.id), ['gbc']);
  });
  testWidgets('v2.29.2: games sit inside their console box; empty shows the line', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ListView(children: [
      PlatformTile(consoleById('snes'), 2, games: const [Text('Pong'), Text('Kart')], onAdd: () {}, onSettings: () {}),
      PlatformTile(consoleById('md'), 0, onAdd: () {}, onSettings: () {}),
    ]))));
    final box = find.byKey(const Key('platform_snes'));
    expect(find.descendant(of: box, matching: find.text('Pong')), findsOneWidget);
    expect(find.descendant(of: box, matching: find.byKey(const Key('games_snes'))), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('platform_md')), matching: find.text('No games yet.')), findsOneWidget);
    expect(find.byKey(const Key('games_md')), findsNothing);
  });
}
