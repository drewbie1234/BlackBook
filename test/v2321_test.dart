// v2.32.1 UI map: key actions are reachable within 2 taps of their tab, under a parent whose name says what's inside.
// The full before/after table is in docs/ui-map.md.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crew.dart' show CrewScreen, CrewStore;
import 'package:fix_it/docs.dart';
import 'package:fix_it/emu_screen.dart' show ArcadeScreen;
import 'package:fix_it/main.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/shift.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/tree.dart';

/// tab → (actions on the tab itself = 1 tap, parent key → actions inside it = 2 taps)
final map = <String, (Widget Function(), List<String>, Map<String, List<String>>)>{
  'Home': (() => const Shell(initialTab: 0), ['hq_shift', 'hq_leave'], {}),
  'Assets': (() => const Shell(initialTab: 1), ['hq_add', 'hq_inbox', 'hq_gallery'], {}),
  'Jobs': (() => const Shell(initialTab: 2), ['hq_new_job', 'hq_inbox', 'hq_export'], {}),
  'Parts': (() => const Shell(initialTab: 3), ['hq_new_part', 'hq_csv', 'hq_export'], {}),
  'Ref': (() => const Shell(initialTab: kTabRef), ['hq_calcs', 'hq_docs', 'hq_thread'], {}),
  'Arcade': (() => const Shell(initialTab: 0, initialPage: ArcadeScreen()), ['arcade_import', 'arcade_transfer', 'arcade_players', 'arcade_folders', 'arcade_cores'], {}),
  'Team': (() => const Shell(initialTab: 0, initialPage: CrewScreen()), ['hq_team', 'hq_link'], {
    'hq_team': ['team_invite', 'team_join', 'team_sync', 'team_settings', 'leave_team'],
  }),
  'Settings': (() => const Shell(initialTab: 0), ['me'], {'me': ['me_settings', 'me_vault', 'me_receive', 'me_crew']}),
};

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load()]);
    TeamStore.i.persist = false;
    if (TeamStore.i.selfId.isEmpty) await TeamStore.i.load(myName: 'Me');
    await CrewStore.i.load();
  });
  for (final MapEntry(key: tab, value: (w, direct, under)) in map.entries) {
    testWidgets('$tab: key actions within 2 taps', (t) async {
      await t.binding.setSurfaceSize(const Size(412, 2400));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(home: w()));
      for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
      for (final k in direct) { expect(find.byKey(Key(k)), findsWidgets, reason: '$tab: $k on the tab (1 tap)'); }
      for (final MapEntry(key: parent, value: inside) in under.entries) {
        await t.tap(find.byKey(Key(parent)).first);
        for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
        for (final k in inside) { expect(find.byKey(Key(k)), findsWidgets, reason: '$tab: $k inside $parent (2 taps)'); }
      }
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Team: the Team button is named for what it holds, and Leave is not hidden on the profile', (t) async {
    await t.binding.setSurfaceSize(const Size(412, 2400));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(const MaterialApp(home: Shell(initialTab: 0, initialPage: CrewScreen())));
    for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
    expect(find.text('Team'), findsWidgets);
    expect(find.text('Connect'), findsNothing, reason: 'old vague parent name');
    expect(find.text('My team QR'), findsNothing);
    await t.tap(find.byKey(const Key('hq_team')));
    for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
    expect(find.byKey(const Key('leave_team'), skipOffstage: false), findsOneWidget);
    expect(find.textContaining(RegExp('Leave (this team|the demo team)'), skipOffstage: false), findsOneWidget);
    // Upgrade shows only while the team is still on the old security; once upgraded it is not offered.
    expect(find.byKey(const Key('team_upgrade')).evaluate().length + (TeamStore.i.upgraded ? 1 : 0), greaterThan(0));
  });
}
