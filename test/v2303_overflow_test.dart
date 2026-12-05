// v2.30.3: every main screen at 1.3x and 2x text: no "RenderFlex overflowed" anywhere.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/main.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/shift.dart';
import 'package:fix_it/tree.dart';
import 'package:fix_it/emu_screen.dart' show ArcadeScreen;
import 'package:fix_it/crew.dart' show CrewScreen;
import 'package:fix_it/versus.dart' show LinkUpScreen;
import 'package:fix_it/duel_screen.dart' show DuelLobby;
import 'package:fix_it/tournament.dart' show TournamentsScreen;
import 'package:fix_it/seasons.dart' show SeasonScreen, TrophyScreen;
import 'package:fix_it/team_screen.dart' show CrewLinkScreen, LeaderboardScreen;
import 'package:fix_it/emu_link_screen.dart' show LinkCableScreen;

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load()]);
  });
  final screens = <String, Widget Function()>{
    for (var t = 0; t < 7; t++) 'tab$t': () => Shell(initialTab: t),
    'arcade': () => const Shell(initialTab: 0, initialPage: ArcadeScreen()),
    'crew': () => const Shell(initialTab: 0, initialPage: CrewScreen()),
    'linkup': () => const Shell(initialPage: LinkUpScreen()),
    'duels': () => const Shell(initialPage: DuelLobby(demo: 'lobby')),
    'tourneys': () => const Shell(initialPage: TournamentsScreen()),
    'season': () => const Shell(initialPage: SeasonScreen()),
    'trophies': () => const Shell(initialPage: TrophyScreen()),
    'crewlink': () => const Shell(initialPage: CrewLinkScreen(demo: true)),
    'leaderboard': () => const Shell(initialPage: LeaderboardScreen()),
    'cable': () => const Shell(initialPage: LinkCableScreen(demo: 'host')),
  };
  for (final scale in [1.3, 2.0]) {
    for (final MapEntry(key: name, value: w) in screens.entries) {
      testWidgets('$name at ${scale}x text fits', (t) async {
        await t.binding.setSurfaceSize(const Size(384, 832)); // v2.36.1: S24 Ultra width — 7 tabs must still fit
        final over = <String>[];
        final old = FlutterError.onError;
        FlutterError.onError = (d) { final s = d.exceptionAsString(); if (s.contains('overflowed')) { final loc = RegExp(r'lib/[a-z_/]+\.dart:\d+').allMatches(d.toString()).map((m) => m.group(0)).take(2).join(' '); over.add('${s.split('\n').first} @ $loc'); } else { old?.call(d); } };
        await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: child!), home: w()));
        for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
        FlutterError.onError = old;
        // the bottom bar: every label fits inside its own slot
        for (var i = 0; i < 7; i++) {
          final slot = t.getRect(find.byKey(Key('nav_$i')));
          final label = find.descendant(of: find.byKey(Key('nav_$i')), matching: find.byType(Text));
          if (label.evaluate().isNotEmpty) { final r = t.getRect(label.first); expect(r.width <= slot.width + .5 && r.bottom <= slot.bottom + .5, isTrue, reason: 'nav label $i fits at ${scale}x'); }
        }
        expect(over, isEmpty, reason: over.join('\n'));
        await t.pumpWidget(const SizedBox());
      });
    }
  }
}
