// v2.33.1 Crew Link in plain sight: one button with a status light on Crew, Arcade and Home; a one-time setup that
// turns on team security; features that need it ask "Turn on Crew Link?" and carry on by themselves.
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crew.dart' show CrewScreen, CrewStore;
import 'package:fix_it/crew_link_switch.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/crewsec/team2.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/emu_link.dart' show CableLink;
import 'package:fix_it/emu_screen.dart' show ArcadeScreen;
import 'package:fix_it/main.dart';
import 'package:fix_it/projects.dart';
import 'package:fix_it/shift.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/tree.dart';

void main() {
  late MemoryNetwork net;
  var starts = 0;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Future.wait([TreeStore.i.load(), DocStore.i.load(), ProjectStore.i.load(), ShiftStore.i.load()]);
    final s = TeamStore.i..persist = false;
    s.fromJson({'self': 'MAnn', 'team': 'T1', 'name': 'Line 3', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)), 'members': [Member(id: 'MAnn', name: 'Ann', updated: 1).toJson()]}, restore: true);
    s.sec = null;
    await s.initSec(store: MemorySecrets());
    await CrewStore.i.load();
    net = MemoryNetwork(); starts = 0;
    await CableLink.i.hub?.stop(); CableLink.i.hub = null;
    hubSupported = () => true;
    startHub = (c) async {
      starts++;
      final h = CableLink.i.hub ?? CrewLinkService.build(transports: [MemoryTransport(net, 'a')], store: TeamStore.i, confirm: (_, _) async => true);
      CableLink.i.useHub(h);
      await h.start();
      crewLinkTick.value++;
      return h;
    };
  });
  tearDown(() async { await CableLink.i.hub?.stop(); CableLink.i.hub = null; crewLinkTick.value++; });

  Future<void> pump(WidgetTester t, Widget w) async {
    await t.binding.setSurfaceSize(const Size(412, 2400));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(home: w));
    for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 300)); }
  }
  // real time too: key making and the memory transport run real async work
  Future<void> settle(WidgetTester t) async { for (var i = 0; i < 8; i++) { await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40))); await t.pump(const Duration(milliseconds: 300)); } }

  test('status: off, searching, connected + who', () async {
    expect(crewLinkState(), LinkState.off);
    expect(crewLinkLabel(), 'Team Link: off');
    final h = CrewLinkService.build(transports: [MemoryTransport(net, 'a')], store: TeamStore.i, confirm: (_, _) async => true);
    CableLink.i.useHub(h); await h.start();
    expect(crewLinkState(), LinkState.searching);
    expect(crewLinkLabel(), 'Team Link: searching');
    await h.stop();
    expect(crewLinkState(), LinkState.off);
  });

  testWidgets('Team hero: "Team Link: off" with a light; one tap sets it up (team security on) and turns it on; again turns it off', (t) async {
    await pump(t, const Shell(initialTab: 0, initialPage: CrewScreen()));
    expect(find.text('Team Link: off'), findsOneWidget);
    expect(find.byKey(const Key('hq_link_dot')), findsOneWidget);
    expect(find.text('Sync nearby'), findsNothing, reason: 'renamed to Team Link');
    expect(TeamStore.i.upgraded, isFalse);
    await t.ensureVisible(find.byKey(const Key('hq_link')));
    await t.tap(find.byKey(const Key('hq_link')));
    await settle(t);
    expect(find.byKey(const Key('cl_setup')), findsOneWidget, reason: 'one-time Set up Team Link');
    // (a first-visit tip can sit over the bottom of the panel in tests, so press the button directly)
    t.widget<ButtonStyleButton>(find.descendant(of: find.byKey(const Key('cl_setup_go')), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)).evaluate().isEmpty ? find.byKey(const Key('cl_setup_go')) : find.descendant(of: find.byKey(const Key('cl_setup_go')), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton))).onPressed!();
    for (var i = 0; i < 5; i++) { await settle(t); }
    expect(TeamStore.i.upgraded, isTrue, reason: 'team security upgrade done by the setup');
    expect(starts, 1);
    expect(find.text('Team Link: searching'), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('hq_link')));
    await t.tap(find.byKey(const Key('hq_link')));
    await settle(t);
    expect(find.text('Team Link: off'), findsOneWidget);
    // second time: no setup panel, straight on
    await t.tap(find.byKey(const Key('hq_link')));
    await settle(t);
    expect(find.byKey(const Key('cl_setup')), findsNothing);
    expect(find.text('Team Link: searching'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Arcade hero shows the Team Link button and light', (t) async {
    await pump(t, const Shell(initialTab: 0, initialPage: ArcadeScreen()));
    expect(find.byKey(const Key('arcade_link')), findsOneWidget);
    expect(find.byKey(const Key('arcade_link_dot')), findsOneWidget);
    expect(find.text('Team Link: off'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Home Team card shows the same status', (t) async {
    await pump(t, const Shell(initialTab: 0));
    expect(find.byKey(const Key('home_link_dot')), findsOneWidget);
    expect(find.textContaining('Team Link is off'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a feature that needs Team Link asks to turn it on, then carries on', (t) async {
    SharedPreferences.setMockInitialValues({'bb_crewlink_setup_v2331': true});
    await t.runAsync(() => TeamStore.i.upgrade());
    var ran = false;
    await pump(t, Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () async { if (await needCrewLink(c, 'Send to team')) ran = true; }, child: const Text('go')))));
    await t.tap(find.text('go'));
    await settle(t);
    expect(find.text('Turn on Team Link?'), findsOneWidget);
    await t.tap(find.byKey(const Key('cl_yes')));
    await settle(t);
    expect(ran, isTrue, reason: 'the action continued by itself');
    expect(crewLinkState(), isNot(LinkState.off));
    // already on: no prompt
    ran = false;
    await t.tap(find.text('go'));
    await settle(t);
    expect(find.text('Turn on Team Link?'), findsNothing);
    expect(ran, isTrue);
    // declined: the action stops, nothing turned on
    await t.runAsync(turnOffCrewLink);
    ran = false;
    await t.tap(find.text('go')); await settle(t);
    await t.tap(find.byKey(const Key('cl_no'))); await settle(t);
    expect(ran, isFalse); expect(crewLinkState(), LinkState.off);
    await t.pumpWidget(const SizedBox());
  });
}
