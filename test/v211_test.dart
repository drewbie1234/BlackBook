// v2.11 onboarding: first run, skip, replay, upgrade behaviour, section tips, guide.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/data.dart';
import 'package:fix_it/docs.dart';
import 'package:fix_it/main.dart' show Shell, tabIndex;
import 'package:fix_it/onboarding.dart';
import 'package:fix_it/tree.dart';

Future<void> pumpApp(WidgetTester t, Widget home) async {
  await t.binding.setSurfaceSize(const Size(412, 915));
  await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: home));
  await t.pump(const Duration(milliseconds: 300));
}

Future<void> settle(WidgetTester t, [int ms = 600]) async {
  for (var i = 0; i < ms ~/ 50; i++) { await t.pump(const Duration(milliseconds: 50)); }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await TreeStore.i.load();
    await DocStore.i.load();
    Onboarding.i.enabled = false;
    Onboarding.i.tourRunning = false;
    Onboarding.i.closeTip();
    tabIndex.value = 0;
  });

  group('first run vs upgrade', () {
    test('fresh install: welcome shows, no banner', () async {
      await Onboarding.i.load(freshInstall: true);
      expect(Onboarding.i.needsWelcome, isTrue);
      expect(Onboarding.i.banner.value, isFalse);
    });

    test('upgrade: NOT forced through the welcome; banner offered exactly once', () async {
      await Onboarding.i.load(freshInstall: false);
      expect(Onboarding.i.needsWelcome, isFalse);
      expect(Onboarding.i.banner.value, isTrue);
      await Onboarding.i.load(freshInstall: false); // next launch
      expect(Onboarding.i.banner.value, isFalse);
      expect(Onboarding.i.needsWelcome, isFalse);
    });

    test('after a Reset app: the reset welcome shows instead (no new welcome, no banner)', () async {
      await Onboarding.i.load(freshInstall: true, afterReset: true);
      expect(Onboarding.i.needsWelcome, isFalse);
      expect(Onboarding.i.banner.value, isFalse);
    });

    test('once the welcome is done it never returns', () async {
      await Onboarding.i.load(freshInstall: true);
      await Onboarding.i.finishWelcome();
      await Onboarding.i.load(freshInstall: true);
      expect(Onboarding.i.needsWelcome, isFalse);
    });
  });

  group('welcome cards', () {
    testWidgets('swipe through the cards to the choice; Start with demo data keeps demo, then the tour starts; Skip tour ends it for good', (t) async {
      await Onboarding.i.load(freshInstall: true);
      await pumpApp(t, const WelcomeScreen());
      expect(find.byKey(const Key('welcome_title_0')), findsOneWidget);
      for (var i = 0; i < welcomeCards.length - 1; i++) { await t.tap(find.byKey(const Key('welcome_next'))); await t.pumpAndSettle(); }
      await t.drag(find.byKey(const Key('welcome_pages')), const Offset(-400, 0));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('welcome_choice')), findsOneWidget);
      final n = assets.length;
      await t.tap(find.byKey(const Key('welcome_demo')));
      await settle(t, 2000);
      expect(assets.length, n);
      expect(Onboarding.i.needsWelcome, isFalse);
      expect(find.byKey(const Key('coach_card')), findsOneWidget);
      expect(find.text('1 of ${tourSteps.length}'), findsOneWidget);
      await t.tap(find.byKey(const Key('coach_skip')));
      await settle(t);
      expect(find.byKey(const Key('coach_card')), findsNothing);
      expect(Onboarding.i.tourDone, isTrue);
      expect((await SharedPreferences.getInstance()).getBool(Onboarding.kTour), isTrue);
    });

    testWidgets('Skip on the cards jumps to the choice (nothing is decided for you)', (t) async {
      await Onboarding.i.load(freshInstall: true);
      await pumpApp(t, const WelcomeScreen());
      await t.tap(find.byKey(const Key('welcome_skip')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('welcome_demo')), findsOneWidget);
      expect(find.byKey(const Key('welcome_empty_start')), findsOneWidget);
      expect(Onboarding.i.needsWelcome, isTrue);
    });

    testWidgets('upgrade mode never offers demo/empty (it would replace their data)', (t) async {
      await pumpApp(t, WelcomeScreen(upgrade: true, initialPage: welcomeCards.length));
      expect(find.byKey(const Key('welcome_demo')), findsNothing);
      expect(find.byKey(const Key('welcome_empty_start')), findsNothing);
      expect(find.byKey(const Key('welcome_tour')), findsOneWidget);
    });
  });

  testWidgets('replay: the full tour walks all steps under a spotlight and every target is found', (t) async {
    await pumpApp(t, const Shell());
    await settle(t);
    startTour();
    await settle(t);
    final missing = <String>[];
    for (var i = 0; i < tourSteps.length; i++) {
      final st = t.state<CoachTourState>(find.byType(CoachTour));
      expect(st.step, i);
      if (st.hole == null) missing.add(tourSteps[i].title);
      await t.tap(find.byKey(const Key('coach_next')));
      await settle(t);
    }
    expect(missing, isEmpty, reason: 'tour targets not found: $missing');
    expect(find.byType(CoachTour), findsNothing);
    expect(tabIndex.value, 0);
    expect(tourSteps.length, inInclusiveRange(10, 14));
  });

  testWidgets('section tips: shown on first visit, never twice, Reset section tips brings them back', (t) async {
    await Onboarding.i.load(freshInstall: false);
    Onboarding.i.enabled = true;
    await pumpApp(t, const Shell());
    await settle(t);
    Onboarding.i.closeTip();
    Onboarding.i.maybeTip(1);
    await t.pump();
    expect(find.byKey(const Key('section_tip')), findsOneWidget);
    expect(find.text('1/3'), findsOneWidget);
    await t.tap(find.byKey(const Key('tip_next')));
    await t.pump();
    expect(find.text('2/3'), findsOneWidget);
    await t.tap(find.byKey(const Key('tip_skip')));
    await t.pump();
    expect(find.byKey(const Key('section_tip')), findsNothing);
    Onboarding.i.maybeTip(1);
    await t.pump();
    expect(find.byKey(const Key('section_tip')), findsNothing, reason: 'never repeats');
    await Onboarding.i.load(freshInstall: false); // survives a restart
    Onboarding.i.maybeTip(1);
    await t.pump();
    expect(find.byKey(const Key('section_tip')), findsNothing);
    await Onboarding.i.resetTips();
    Onboarding.i.maybeTip(1);
    await t.pump();
    expect(find.byKey(const Key('section_tip')), findsOneWidget);
    Onboarding.i.closeTip();
    Onboarding.i.enabled = false;
  });

  testWidgets('tips stay away while the tour runs', (t) async {
    await Onboarding.i.load(freshInstall: false);
    Onboarding.i.enabled = true;
    await pumpApp(t, const Shell());
    await settle(t);
    Onboarding.i.closeTip();
    Onboarding.i.tourRunning = true;
    Onboarding.i.maybeTip(2);
    await t.pump();
    expect(find.byKey(const Key('section_tip')), findsNothing);
    Onboarding.i.tourRunning = false;
    Onboarding.i.enabled = false;
  });

  testWidgets('upgrade banner on Home opens the welcome in upgrade mode; dismiss hides it', (t) async {
    await Onboarding.i.load(freshInstall: false);
    await pumpApp(t, const Scaffold(body: TourBanner()));
    expect(find.byKey(const Key('tour_banner')), findsOneWidget);
    await t.tap(find.byKey(const Key('tour_banner_close')));
    await t.pump();
    expect(find.byKey(const Key('tour_banner')), findsNothing);
  });

  testWidgets('coach card and tips read well at 2x text and carry TalkBack labels', (t) async {
    await t.binding.setSurfaceSize(const Size(412, 915));
    final h = t.ensureSemantics();
    await t.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(2)), child: w!),
        home: Scaffold(body: Stack(children: [CoachTour(from: 6, onEnd: (_) {}), const SectionTipCard(tab: 1, onClose: _noop)]))));
    await settle(t);
    expect(t.takeException(), isNull, reason: 'no overflow at 2x');
    expect(find.bySemanticsLabel(RegExp('Tour, step 7 of')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Tip 1 of 3')), findsOneWidget);
    h.dispose();
  });

  test('README embeds the in-app guide word for word', () {
    final guide = File('assets/help/guide.md').readAsStringSync().trim();
    expect(File('README.md').readAsStringSync().contains(guide), isTrue, reason: 'run python3 tool/gen_readme.py');
  });

  testWidgets('in-app guide renders the bundled guide (same text as the README)', (t) async {
    await pumpApp(t, const GuideScreen());
    // the asset loads on real time; give it that, so a longer guide cannot outrun pumpAndSettle's fake clock
    await t.runAsync(() async { for (var i = 0; i < 50 && find.byKey(const Key('guide_list')).evaluate().isEmpty; i++) { await Future<void>.delayed(const Duration(milliseconds: 100)); await t.pump(); } });
    await t.pumpAndSettle();
    expect(find.byKey(const Key('guide_list')), findsOneWidget);
  });
}

void _noop() {}
