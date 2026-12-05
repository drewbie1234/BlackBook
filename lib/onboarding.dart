// v2.11 onboarding: welcome cards (fresh installs), a spotlight coach-mark tour, first-visit section tips,
// a one-time "take the tour" banner for people upgrading, and the Help & tour guide. All offline, skippable,
// never repeated, and readable with large text / TalkBack.
import 'dart:async';
import 'package:flutter/material.dart';
import 'blackbook.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';
import 'ds.dart';
import 'main.dart' show Shell, tabIndex, tabKeys;
import 'reset.dart' show startEmptyNow;

// ───────────────────────── state ─────────────────────────
class Onboarding extends ChangeNotifier {
  static final i = Onboarding._();
  Onboarding._();
  static const kSeen = 'onb_v1', kWelcome = 'onb_welcome_done', kTour = 'onb_tour_done', kTips = 'onb_tips_seen', kBanner = 'onb_banner_offered';

  /// Off in widget tests unless a test turns it on; main() turns it on for the real app.
  bool enabled = false;
  bool welcomeDone = true, tourDone = false, tourRunning = false;
  /// The upgrade banner on Home (shown in the session it is first offered, until tapped or dismissed).
  final banner = ValueNotifier<bool>(false);
  final tipsSeen = <int>{};
  OverlayEntry? _tip;
  bool _hooked = false;

  /// [freshInstall]: no saved data yet. [afterReset]: the user just reset (their own welcome shows instead).
  Future<void> load({required bool freshInstall, bool afterReset = false}) async {
    final p = await SharedPreferences.getInstance();
    final first = !p.containsKey(kSeen);
    if (first) {
      await p.setBool(kSeen, true);
      if (freshInstall && !afterReset) {
        await p.setBool(kWelcome, false); // brand new: welcome cards, then the tour
      } else {
        await p.setBool(kWelcome, true); // upgrading (or just reset): never forced through the welcome
        if (!afterReset) await p.setBool(kBanner, false);
      }
    }
    welcomeDone = p.getBool(kWelcome) ?? true;
    tourDone = p.getBool(kTour) ?? false;
    tipsSeen..clear()..addAll([for (final s in p.getStringList(kTips) ?? const <String>[]) if (int.tryParse(s) != null) int.parse(s)]);
    // offer the banner exactly once: it is marked offered the moment it shows
    banner.value = p.getBool(kBanner) == false;
    if (banner.value) await p.setBool(kBanner, true);
    if (enabled && !_hooked) { _hooked = true; tabIndex.addListener(_onTab); }
    notifyListeners();
  }

  bool get needsWelcome => !welcomeDone;

  Future<void> finishWelcome() async {
    welcomeDone = true;
    await (await SharedPreferences.getInstance()).setBool(kWelcome, true);
    notifyListeners();
  }

  Future<void> _setTour(bool done) async {
    tourDone = done;
    await (await SharedPreferences.getInstance()).setBool(kTour, done);
  }

  Future<void> markTip(int tab) async {
    tipsSeen.add(tab);
    await (await SharedPreferences.getInstance()).setStringList(kTips, [for (final t in tipsSeen) '$t']);
  }

  Future<void> resetTips() async {
    tipsSeen.clear();
    await (await SharedPreferences.getInstance()).remove(kTips);
  }

  void dismissBanner() => banner.value = false;

  void _onTab() {
    final t = tabIndex.value;
    Future.delayed(const Duration(milliseconds: 450), () { if (tabIndex.value == t) maybeTip(t); });
  }

  /// First visit of a tab: 2–3 short tips (never during the welcome or the tour, never twice).
  void maybeTip(int tab, {BuildContext? context}) {
    if (!enabled || !welcomeDone || tourRunning || _tip != null || tipsSeen.contains(tab) || tab < 0 || tab >= sectionTips.length) return;
    final c = context ?? tabKeys[tab].currentContext;
    if (c == null || !c.mounted) return;
    final o = Overlay.maybeOf(c, rootOverlay: true);
    if (o == null) return;
    markTip(tab);
    _tip = OverlayEntry(builder: (_) => SectionTipCard(tab: tab, onClose: () { _tip?.remove(); _tip = null; }));
    o.insert(_tip!);
  }

  /// Closes any open tip (tests, tour start).
  void closeTip() { _tip?.remove(); _tip = null; }
}

// ───────────────────────── welcome cards ─────────────────────────
class WelcomeCard {
  final IconData icon;
  final String title, body;
  final bool blackBook; // v2.13: draw the Black Book mark instead of the icon
  const WelcomeCard(this.icon, this.title, this.body, {this.blackBook = false});
}

const welcomeCards = [
  WelcomeCard(Icons.handyman, blackBook: true, 'Black Book, for maintenance engineers', 'Every engineer\'s little black book: machines, jobs, parts, your shift, tools and reference in one pocket app. Built for the shop floor: big buttons, glove mode, quick capture.'),
  WelcomeCard(Icons.phone_android, 'Everything stays on your phone', 'No account, no cloud, no tracking. Your data is encrypted on this phone and works fully offline.'),
  WelcomeCard(Icons.backup, 'Back up and share when you choose', 'Save a backup to Downloads or a card, or send a job or whole area to a colleague. Protect files with a PIN or a passphrase.'),
];

/// Swipeable welcome. [upgrade]: shown from the banner to someone who already has data: the last card offers the
/// tour instead of the demo/empty choice (which would replace their data).
class WelcomeScreen extends StatefulWidget {
  final bool upgrade;
  final int initialPage;
  const WelcomeScreen({super.key, this.upgrade = false, this.initialPage = 0});
  @override
  State<WelcomeScreen> createState() => WelcomeState();
}

class WelcomeState extends State<WelcomeScreen> {
  late final pc = PageController(initialPage: widget.initialPage);
  late int page = widget.initialPage;
  int get pages => welcomeCards.length + 1;

  @override
  void dispose() { pc.dispose(); super.dispose(); }

  Future<void> _finish({required bool demo, bool tour = true}) async {
    if (tour) Onboarding.i.tourRunning = true; // no section tip may jump in before the tour starts
    if (!demo) await startEmptyNow();
    await Onboarding.i.finishWelcome();
    if (!mounted) return;
    if (widget.upgrade) {
      Navigator.pop(context);
    } else {
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const Shell()));
    }
    if (tour) WidgetsBinding.instance.addPostFrameCallback((_) => Future.delayed(const Duration(milliseconds: 500), startTour));
  }

  void _next() => pc.nextPage(duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);

  Widget _card(BuildContext c, WelcomeCard w, int n) => Semantics(
      container: true,
      label: 'Welcome card ${n + 1} of $pages',
      child: Padding(
          padding: const EdgeInsets.all(Space.xl),
          child: Center(
              child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 120, height: 120, decoration: BoxDecoration(color: AppColors.accent.withValues(alpha: .16), shape: BoxShape.circle), child: w.blackBook ? const Center(child: BlackBookMark(size: 84)) : Icon(w.icon, size: 64, color: AppColors.accent)),
            const SizedBox(height: Space.xl),
            Text(w.title, key: Key('welcome_title_$n'), textAlign: TextAlign.center, style: Theme.of(c).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
            const SizedBox(height: Space.m),
            Text(w.body, textAlign: TextAlign.center, style: Theme.of(c).textTheme.bodyLarge),
          ])))));

  Widget _choice(BuildContext c) => Padding(
      padding: const EdgeInsets.all(Space.xl),
      child: Center(
          child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Icon(Icons.rocket_launch, size: 64, color: AppColors.accent),
        const SizedBox(height: Space.l),
        Text(widget.upgrade ? 'Take the 1-minute tour?' : 'How do you want to start?', key: const Key('welcome_choice'), textAlign: TextAlign.center, style: Theme.of(c).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
        const SizedBox(height: Space.s),
        Text(widget.upgrade ? 'About a minute: the tabs, the top bar, a job and the vault. Skip any time.' : 'Demo data has made-up machines, jobs and parts marked DEMO so you can explore. You can remove it later in Settings › Reset app.',
            textAlign: TextAlign.center),
        const SizedBox(height: Space.xl),
        if (widget.upgrade) ...[
          PrimaryButton('Start the tour', key: const Key('welcome_tour'), icon: Icons.play_arrow, onPressed: () => _finish(demo: true)),
          const SizedBox(height: Space.m),
          SecondaryButton('Not now', key: const Key('welcome_close'), onPressed: () => _finish(demo: true, tour: false)),
        ] else ...[
          PrimaryButton('Start with demo data', key: const Key('welcome_demo'), icon: Icons.science, onPressed: () => _finish(demo: true)),
          const SizedBox(height: Space.m),
          SecondaryButton('Start empty', key: const Key('welcome_empty_start'), icon: Icons.check_box_outline_blank, onPressed: () => _finish(demo: false)),
        ],
      ]))));

  @override
  Widget build(BuildContext c) => Scaffold(
      body: SafeArea(
          child: Column(children: [
        Align(
            alignment: Alignment.centerRight,
            child: page < pages - 1 ? TextButton(key: const Key('welcome_skip'), onPressed: () => pc.animateToPage(pages - 1, duration: const Duration(milliseconds: 300), curve: Curves.easeOut), child: const Text('Skip')) : const SizedBox(height: 48)),
        Expanded(
            child: PageView(key: const Key('welcome_pages'), controller: pc, onPageChanged: (p) => setState(() => page = p), children: [
          for (var n = 0; n < welcomeCards.length; n++) _card(c, welcomeCards[n], n),
          _choice(c),
        ])),
        Semantics(
            label: 'Page ${page + 1} of $pages',
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var n = 0; n < pages; n++)
                AnimatedContainer(duration: const Duration(milliseconds: 200), margin: const EdgeInsets.all(4), width: n == page ? 22 : 8, height: 8, decoration: BoxDecoration(color: n == page ? AppColors.accent : Colors.white24, borderRadius: BorderRadius.circular(4))),
            ])),
        Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.l),
            child: page < pages - 1 ? SizedBox(width: double.infinity, child: PrimaryButton('Next', key: const Key('welcome_next'), icon: Icons.arrow_forward, onPressed: _next)) : const SizedBox(height: 48)),
      ])));
}

// ───────────────────────── spotlight tour ─────────────────────────
class TourStep {
  final String title, body;
  final int tab;
  final bool Function(Key? k) target;
  const TourStep(this.title, this.body, {required this.tab, required this.target});
}

bool Function(Key?) _is(String s) => (k) => k is ValueKey<String> && k.value == s;
bool Function(Key?) _prefix(String s, {String? not}) => (k) => k is ValueKey<String> && k.value.startsWith(s) && k.value != not;

final tourSteps = <TourStep>[
  TourStep('Seven tabs', 'Home, Assets, Jobs, Parts, Team, Arcade and Ref. Tap the tab you\'re on to jump back to its start.', tab: 0, target: _is('nav_0')),
  TourStep('Search everything', 'Part numbers, machines, jobs, documents and notes, all at once. Works offline.', tab: 0, target: _is('global_search')),
  TourStep('Quick photo', 'One tap: a single photo or several, with optional comments. They wait in the inbox until you file them.', tab: 0, target: _is('header_camera')),
  TourStep('The ⋯ menu', 'Every option for the page you\'re on: share, back up, export, email and more.', tab: 0, target: _is('page_menu')),
  TourStep('Me & settings', 'Your profile, settings, backups, the vault and Help & tour.', tab: 0, target: _is('me')),
  TourStep('Shift', 'Your rota, leave and overtime live on the Home card and the Shift tile.', tab: 0, target: _is('home_hub')),
  TourStep('Assets', 'Areas, cells and machines. Each machine keeps its manuals, jobs, parts, photos and logins.', tab: 1, target: _is('nav_1')),
  TourStep('+ adds', 'Adds a new item for the tab you\'re on. On Jobs it starts a new job.', tab: 2, target: _is('bar_add')),
  TourStep('A job', 'Steps with photos, voice notes, video, documents and parts used. Run it step by step, or Repeat it for a fresh copy.', tab: 2, target: _prefix('job_row_')),
  TourStep('Parts', 'Your stores: search by part number, maker, RS number or location, or scan a label.', tab: 3, target: _is('nav_3')),
  TourStep('Team', 'Your team, Team Link, head-to-heads and sending things to teammates.', tab: 4, target: _is('nav_4')),
  TourStep('Arcade', 'Your retro games and emulators, for breaks.', tab: 5, target: _is('nav_5')),
  TourStep('Ref', 'Tables, calculators and manuals. Offline and always two taps away from Home too.', tab: 6, target: _is('nav_6')),
  TourStep('The vault', 'Equipment logins, encrypted with your passcode (and fingerprint if you like). Me › Vault.', tab: 0, target: _is('me')),
];

/// The on-screen rectangle of the first VISIBLE widget whose key matches (IndexedStack hides other tabs with Visibility).
Rect? findTarget(bool Function(Key?) match) {
  Rect? out;
  void visit(Element e, bool hidden) {
    if (out != null) return;
    final w = e.widget;
    if (!hidden && match(w.key)) {
      final ro = e.findRenderObject();
      if (ro is RenderBox && ro.attached && ro.hasSize) {
        final r = ro.localToGlobal(Offset.zero) & ro.size;
        if (r.width > 0 && r.height > 0) { out = r; return; }
      }
    }
    final hide = hidden || (w is Offstage && w.offstage) || (w is Visibility && !w.visible);
    e.visitChildren((ch) => visit(ch, hide));
  }
  final root = WidgetsBinding.instance.rootElement;
  if (root != null) visit(root, false);
  return out;
}

OverlayEntry? _tourEntry;

/// Starts (or replays) the full tour over the main screen.
Future<void> startTour({int from = 0}) async {
  final c = tabKeys[0].currentContext;
  if (c == null || _tourEntry != null) return;
  Navigator.of(c, rootNavigator: true).popUntil((r) => r.isFirst);
  for (final k in tabKeys) { k.currentState?.popUntil((r) => r.isFirst); }
  Onboarding.i.closeTip();
  Onboarding.i.tourRunning = true;
  final done = Completer<void>();
  _tourEntry = OverlayEntry(builder: (_) => CoachTour(from: from, onEnd: (finished) async {
        _tourEntry?.remove();
        _tourEntry = null;
        Onboarding.i.tourRunning = false;
        await Onboarding.i._setTour(true); // finished or skipped: never shown again unless replayed
        tabIndex.value = 0;
        if (!done.isCompleted) done.complete();
      }));
  Overlay.of(c, rootOverlay: true).insert(_tourEntry!);
  return done.future;
}

class CoachTour extends StatefulWidget {
  final void Function(bool finished) onEnd;
  final int from;
  const CoachTour({super.key, required this.onEnd, this.from = 0});
  @override
  State<CoachTour> createState() => CoachTourState();
}

class CoachTourState extends State<CoachTour> {
  int step = 0;
  Rect? hole;

  @override
  void initState() { super.initState(); _go(widget.from.clamp(0, tourSteps.length - 1)); }

  Future<void> _go(int n) async {
    setState(() { step = n; hole = null; });
    tabIndex.value = tourSteps[n].tab;
    await Future.delayed(const Duration(milliseconds: 380));
    if (!mounted || step != n) return;
    setState(() => hole = findTarget(tourSteps[n].target));
  }

  void next() => step + 1 < tourSteps.length ? _go(step + 1) : widget.onEnd(true);
  void back() { if (step > 0) _go(step - 1); }
  void skip() => widget.onEnd(false);

  // Sized from the overlay's own constraints (not MediaQuery), so split-screen / pop-up windows place it right.
  @override
  Widget build(BuildContext c) => LayoutBuilder(builder: (c, box) => _build(c, box.biggest));

  Widget _build(BuildContext c, Size size) {
    final s = tourSteps[step];
    final pad = MediaQuery.paddingOf(c);
    final h = hole?.inflate(6).intersect(Offset.zero & size);
    // the card goes in the larger free region above or below the target (scrolls inside it if text is large)
    final spaceAbove = h == null ? 0.0 : h.top - pad.top, spaceBelow = h == null ? size.height : size.height - pad.bottom - h.bottom;
    final below = h == null || spaceBelow >= spaceAbove;
    final card = ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Material(
            type: MaterialType.card,
            color: Theme.of(c).colorScheme.surfaceContainerHigh,
            elevation: 8,
            borderRadius: BorderRadius.circular(Radii.l),
            child: Container(
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(Radii.l), border: Border.all(color: AppColors.accent, width: 2)),
                padding: const EdgeInsets.all(Space.l),
                child: SingleChildScrollView(
                    child: Semantics(
                        container: true,
                        liveRegion: true,
                        label: 'Tour, step ${step + 1} of ${tourSteps.length}',
                        child: Column(key: const Key('coach_card'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${step + 1} of ${tourSteps.length}', style: const TextStyle(color: AppColors.accent, fontWeight: FontWeight.w800)),
                          const SizedBox(height: Space.xs),
                          Text(s.title, key: const Key('coach_title'), style: Theme.of(c).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
                          const SizedBox(height: Space.s),
                          Text(s.body, style: Theme.of(c).textTheme.bodyLarge),
                          const SizedBox(height: Space.m),
                          Wrap(alignment: WrapAlignment.end, spacing: Space.s, runSpacing: Space.s, children: [
                            TextButton(key: const Key('coach_skip'), onPressed: skip, child: const Text('Skip tour')),
                            if (step > 0) OutlinedButton(key: const Key('coach_back'), onPressed: back, child: const Text('Back')),
                            FilledButton(key: const Key('coach_next'), style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: Colors.black), onPressed: next, child: Text(step + 1 < tourSteps.length ? 'Next' : 'Done')),
                          ]),
                        ]))))));
    return Material(
        type: MaterialType.transparency,
        child: Stack(children: [
          Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () {}, child: ExcludeSemantics(child: CustomPaint(painter: SpotlightPainter(h))))),
          Positioned(
              left: Space.l,
              right: Space.l,
              top: below ? (h == null ? pad.top + Space.l : h.bottom + Space.m) : pad.top + Space.m,
              bottom: below ? pad.bottom + Space.m : size.height - h.top + Space.m,
              child: Align(alignment: h == null ? Alignment.center : below ? Alignment.topCenter : Alignment.bottomCenter, child: card)),
        ]));
  }
}

/// Dims the screen except a rounded hole around the target, outlined in the accent yellow.
class SpotlightPainter extends CustomPainter {
  final Rect? hole;
  SpotlightPainter(this.hole);
  @override
  void paint(Canvas cv, Size size) {
    final all = Path()..addRect(Offset.zero & size);
    if (hole == null) { cv.drawPath(all, Paint()..color = Colors.black.withValues(alpha: .72)); return; }
    final r = RRect.fromRectAndRadius(hole!, const Radius.circular(14));
    cv.drawPath(Path.combine(PathOperation.difference, all, Path()..addRRect(r)), Paint()..color = Colors.black.withValues(alpha: .72));
    cv.drawRRect(r, Paint()..color = AppColors.accent..style = PaintingStyle.stroke..strokeWidth = 3);
  }
  @override
  bool shouldRepaint(SpotlightPainter o) => o.hole != hole;
}

// ───────────────────────── section tips ─────────────────────────
const sectionTips = <List<(String, String)>>[
  [('Home', 'Your next shift, leave and overtime, search, and a shortcut to Ref.'), ('Search', 'The search bar at the top finds anything in the app.')],
  [('Assets', 'Areas hold cells and machines. Tap an area to drill in.'), ('Machines', 'A machine page has its manuals, jobs, parts, photos and logins.'), ('Duplicate', 'Use ⋯ on a card to duplicate or move it.')],
  [('Jobs', 'Each job is a list of steps. Add photos, voice, video, docs, safety and parts to any step.'), ('Run and repeat', 'Run walks you through a job step by step. Repeat makes a fresh copy with nothing ticked.')],
  [('Parts', 'Search your stores or filter by category.'), ('Scan', 'Add a part by scanning its label with the camera.')],
  [('Team', 'Your team, Team Link and head-to-heads. Invite to team is on the banner.'), ('Send', 'Send a job, part or photo to a teammate. They accept it first.')],
  [('Arcade', 'Your retro games and emulators.'), ('Controllers', 'Set up Dolphin and controller profiles from a game\'s options.')],
  [('Ref', 'Tables, calculators and your manuals.'), ('Docs', 'Import a PDF or make one from photos of a paper page.')],
];

class SectionTipCard extends StatefulWidget {
  final int tab;
  final VoidCallback onClose;
  const SectionTipCard({super.key, required this.tab, required this.onClose});
  @override
  State<SectionTipCard> createState() => _SectionTipState();
}

class _SectionTipState extends State<SectionTipCard> {
  int n = 0;
  @override
  Widget build(BuildContext c) {
    final tips = sectionTips[widget.tab];
    final t = tips[n];
    return Positioned(
        left: Space.m,
        right: Space.m,
        bottom: MediaQuery.paddingOf(c).bottom + 92,
        child: Center(
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Material(
                    key: const Key('section_tip'),
                    elevation: 10,
                    color: Theme.of(c).colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(Radii.l),
                    child: Container(
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(Radii.l), border: Border.all(color: AppColors.accent, width: 2)),
                        padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.s, Space.s),
                        child: Semantics(
                            container: true,
                            liveRegion: true,
                            label: 'Tip ${n + 1} of ${tips.length}',
                            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Row(children: [
                                const Icon(Icons.lightbulb, color: AppColors.accent),
                                const SizedBox(width: Space.s),
                                Expanded(child: Text(t.$1, key: const Key('tip_title'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
                                Text('${n + 1}/${tips.length}', style: const TextStyle(color: AppColors.accent, fontWeight: FontWeight.w700)),
                              ]),
                              const SizedBox(height: Space.xs),
                              Padding(padding: const EdgeInsets.only(right: Space.s), child: Text(t.$2)),
                              Align(
                                  alignment: Alignment.centerRight,
                                  child: Wrap(alignment: WrapAlignment.end, children: [
                                    TextButton(key: const Key('tip_skip'), onPressed: widget.onClose, child: const Text('Skip tips')),
                                    TextButton(key: const Key('tip_next'), onPressed: () => n + 1 < tips.length ? setState(() => n++) : widget.onClose(), child: Text(n + 1 < tips.length ? 'Next' : 'Got it')),
                                  ])),
                            ])))))));
  }
}

// ───────────────────────── upgrade banner ─────────────────────────
/// Subtle one-time banner on Home for people who upgraded: offers the welcome + tour, never forces it.
class TourBanner extends StatelessWidget {
  const TourBanner({super.key});
  @override
  Widget build(BuildContext c) => ValueListenableBuilder<bool>(
      valueListenable: Onboarding.i.banner,
      builder: (_, on, _) => !on
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m),
              child: Material(
                  key: const Key('tour_banner'),
                  color: AppColors.accent.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(Radii.m),
                  child: Padding(
                      padding: const EdgeInsets.fromLTRB(Space.m, Space.xs, Space.xs, Space.xs),
                      child: Row(children: [
                        const Icon(Icons.tour, color: AppColors.accent),
                        const SizedBox(width: Space.s),
                        const Expanded(child: Text('New: a 1-minute tour of Black Book', style: TextStyle(fontWeight: FontWeight.w700))),
                        TextButton(key: const Key('tour_banner_go'), onPressed: () { Onboarding.i.dismissBanner(); Navigator.of(c, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const WelcomeScreen(upgrade: true))); }, child: const Text('Show me')),
                        IconButton(key: const Key('tour_banner_close'), tooltip: 'Dismiss', onPressed: Onboarding.i.dismissBanner, icon: const Icon(Icons.close)),
                      ])))));
}

// ───────────────────────── in-app guide (mirrors README) ─────────────────────────
/// Renders assets/help/guide.md (the same text as the README feature guide) with a tiny Markdown subset:
/// #/##/### headings, - bullets, **bold** spans, blank-line paragraphs.
class GuideScreen extends StatelessWidget {
  const GuideScreen({super.key});
  static Future<String> load() => rootBundle.loadString('assets/help/guide.md');
  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: AppBar(title: const Text('User guide')),
      body: FutureBuilder<String>(
          future: load(),
          builder: (_, s) => !s.hasData
              ? const Center(child: CircularProgressIndicator())
              : ListView(key: const Key('guide_list'), padding: const EdgeInsets.all(Space.l), children: [for (final w in guideWidgets(c, s.data!)) w])));
}

List<Widget> guideWidgets(BuildContext c, String md) {
  final t = Theme.of(c).textTheme;
  TextSpan spans(String s) {
    final parts = s.replaceAll('`', '').split('**');
    return TextSpan(children: [for (var i = 0; i < parts.length; i++) TextSpan(text: parts[i], style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w800) : null)]);
  }
  final out = <Widget>[];
  for (final raw in md.split('\n')) {
    final l = raw.trimRight();
    if (l.isEmpty || l.startsWith('![') || l.startsWith('<')) continue;
    if (l.startsWith('### ')) {
      out.add(Padding(padding: const EdgeInsets.only(top: Space.m, bottom: Space.xs), child: Text(l.substring(4), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800))));
    } else if (l.startsWith('## ')) {
      out.add(Padding(padding: const EdgeInsets.only(top: Space.l, bottom: Space.xs), child: Text(l.substring(3), style: t.titleLarge?.copyWith(fontWeight: FontWeight.w900, color: AppColors.accent))));
    } else if (l.startsWith('# ')) {
      out.add(Text(l.substring(2), style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w900)));
    } else if (l.startsWith('- ') || l.startsWith('* ')) {
      out.add(Padding(padding: const EdgeInsets.only(left: Space.s, bottom: 4), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('•  '), Expanded(child: Text.rich(spans(l.substring(2))))])));
    } else if (l.startsWith('|')) {
      continue; // tables are README-only
    } else {
      out.add(Padding(padding: const EdgeInsets.only(bottom: Space.s), child: Text.rich(spans(l))));
    }
  }
  return out;
}
