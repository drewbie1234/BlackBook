// v2.36.1: Ref is the 7th bottom-bar tab again; Invite to team on the Team banner; labels fit on an S24 Ultra.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/main.dart';
import 'package:fix_it/onboarding.dart';
import 'package:fix_it/share_bundle.dart' show appVersion;
import 'package:fix_it/team.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('version and tab constants', () {
    expect(appVersion, '2.39.4');
    expect(kTabRef, 6);
    expect(Shell.roots.length, 7);
    expect(Shell.roots.last, isA<RefTab>());
    expect(tabDestinations.map((d) => d.label), ['Home', 'Assets', 'Jobs', 'Parts', 'Team', 'Arcade', 'Ref']);
    expect(tourSteps.any((s) => s.tab == 6 && s.title == 'Ref'), isTrue);
    expect(sectionTips.length, 7);
  });

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('S24 Ultra (384 dp) at ${scale}x: 7 labels each fit their slot, no overlap', (t) async {
      await t.binding.setSurfaceSize(const Size(384, 832));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: child!), home: const Shell()));
      for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
      Rect? prev;
      for (var i = 0; i < 7; i++) {
        final slot = t.getRect(find.byKey(Key('nav_$i')));
        final label = t.getRect(find.descendant(of: find.byKey(Key('nav_$i')), matching: find.byType(Text)).first);
        expect(label.width <= slot.width + .5, isTrue, reason: 'label $i fits');
        // the test font draws every glyph 1 em wide; Roboto averages ~0.6 em, so check the real width budget too
        final txt = tabDestinations[i].label;
        expect(txt.length * 11 * (scale > 1.15 ? 1.15 : scale) * .6 <= slot.width - 8, isTrue, reason: '"$txt" fits in Roboto');
        if (prev != null) expect(label.left >= prev.right - .5, isTrue, reason: 'label $i clear of ${i - 1}');
        prev = label;
      }
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('Ref tab opens Tables / Calculators / Docs; Home shortcut jumps to it', (t) async {
    await t.binding.setSurfaceSize(const Size(384, 832));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: const Shell()));
    for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
    await t.tap(find.byKey(const Key('nav_6')));
    for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
    expect(tabIndex.value, kTabRef);
    expect(find.byKey(const Key('ref_subtabs')).hitTestable(), findsOneWidget);
    tabIndex.value = 0;
    for (var i = 0; i < 4; i++) { await t.pump(const Duration(milliseconds: 300)); }
    await t.ensureVisible(find.byKey(const Key('hub_reference')));
    await t.tap(find.byKey(const Key('hub_reference')));
    for (var i = 0; i < 4; i++) { await t.pump(const Duration(milliseconds: 300)); }
    expect(tabIndex.value, kTabRef);
  });

  testWidgets('Team hero shows Invite to team; opening it shows the QR panel with Copy and Share', (t) async {
    await t.binding.setSurfaceSize(const Size(384, 832));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await TeamStore.i.load(myName: 'Me');
    expect(TeamStore.i.noTeam, isFalse, reason: 'demo team is seeded');
    await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: const Shell(initialTab: kTabTeam)));
    for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
    expect(find.byKey(const Key('hq_invite')).hitTestable(), findsOneWidget);
    await t.tap(find.byKey(const Key('hq_invite')));
    for (var i = 0; i < 8; i++) { await t.pump(const Duration(milliseconds: 300)); }
    expect(find.byKey(const Key('connect_panel')), findsOneWidget);
    expect(find.byKey(const Key('crew_qr')), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const Key('invite_share')), 200, scrollable: find.descendant(of: find.byKey(const Key('connect_panel')), matching: find.byType(Scrollable)).first);
    expect(find.byKey(const Key('invite_copy')), findsOneWidget);
    expect(find.byKey(const Key('invite_share')), findsOneWidget);
  });
}
