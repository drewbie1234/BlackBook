import 'dart:async' show unawaited;
import 'crew_wiring.dart' show installCrewShare;
import 'presets.dart' show installPresetHook;
import 'perf_probe.dart';
import 'emu_screen.dart' show ArcadeScreen, arcadeColor;
import 'export_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'app_camera.dart' show navigatorForJobs;
import 'package:shared_preferences/shared_preferences.dart';
import 'emu_store.dart' show EmuStore;
import 'ext_emu.dart' show ExtStore, ExtHost;
import 'h2h.dart' show H2hStore;
import 'team.dart' show TeamStore;
import 'team_screen.dart' show onMyNameChanged;
import 'crew.dart' show CrewStore, CrewScreen, crewColour;
import 'clock_dot.dart' show loadTodayDot;
import 'quick_photo.dart' show quickPhoto;
import 'onboarding.dart' show Onboarding;
import 'game_folders.dart' show maybeFolderPrompt, realAndroid;

import 'share_bundle.dart';
import 'bundle_io.dart';
import 'app_log.dart';
import 'selection_core.dart';
import 'me.dart';
import 'backup_job.dart';
import 'backups.dart';
import 'reset.dart';
import 'share_menu.dart';
import 'backups.dart' show BackupStore;
import 'video_io.dart' if (dart.library.js_interop) 'video_io_web.dart' as vio;
import 'package:url_launcher/url_launcher.dart';
import 'hub.dart';
import 'ds.dart';
import 'shift.dart';
import 'package:flutter/services.dart';
import 'data.dart';
import 'safety.dart';
import 'docs.dart';
import 'store.dart';
import 'startup.dart';
import 'video.dart';
import 'voice.dart';
import 'media_export.dart';
import 'projects.dart';
import 'vault.dart';
import 'calcs.dart';
import 'reference.dart';
import 'parts.dart';
import 'home.dart';
import 'ocr.dart';
import 'blackbook.dart';
import 'dev_shots.dart';
import 'global_search.dart';
export 'global_search.dart';

final dark = ValueNotifier<bool>(true);
final glove = ValueNotifier<bool>(false);
final aiTidy = ValueNotifier<bool>(false);
final metric = ValueNotifier<bool>(true);

/// Set right after a Reset app: 'empty' (neutral welcome) or 'demo' (quick tour). Shows once.
String? showFirstRun;

/// Decoded image cache limit (bytes).
const imageCacheBytes = 60 << 20;

Future<void> main() async {
  perfStart();
  WidgetsFlutterBinding.ensureInitialized();
  AppLog.installCrashLog(); // v2.39.2
  // v2.9: cap decoded-image memory (default is 100 MB / 1000 images); thumbnails are decoded small (Photo.thumb).
  PaintingBinding.instance.imageCache
    ..maximumSizeBytes = imageCacheBytes
    ..maximumSize = 300;
  StoredSettings.ints['videoMax'] = videoMaxSeconds;
  StoredSettings.values.addAll({'transcribe': transcribeVoice, 'compressVideos': compressVideos, 'saveGallery': saveToGallery, 'dark': dark, 'glove': glove, 'aiTidy': aiTidy, 'metric': metric});
  inboxRef = () => quickInbox;
  if (!kIsWeb) {
    ShareIO.read = (p) async { try { return await vio.readBytes(p); } catch (_) { return null; } };
    ShareIO.sizeOf = (p) async { try { return await vio.sizeOf(p); } catch (_) { return 0; } };
    ShareIO.write = (b, ext) async => vio.writeBytes(b, ext);
    ShareIO.writeFile = (src, ext) async => vio.writeFromFile(src, ext);
    unawaited(AppLog.load().then((_) => AppLog.add('app', 'started $appVersion')));
    diskFreeHook = (p) async { try { return await ExtHost.ch.invokeMethod<int>('freeSpace', {'path': p}) ?? -1; } catch (_) { return -1; } };
  }
  await loadWorkStores();
  perfMark('appDb');
  EmailPresets.load();
  if (const String.fromEnvironment('SMOKE') == 'ocr') ocrSmoke();
  if (Uri.base.queryParameters['glove'] == '1') glove.value = true;
  // v2.9: only what the first screen (Home: shift card, stats, recents) and the app lock need is awaited.
  // Docs and Projects load right after the first frame; their screens listen and fill in when ready.
  await Future.wait([ShiftStore.i.load(), VaultStore.i.load(), CrewStore.i.load(), H2hStore.i.load(), SafetyStore.i.load(), EmuStore.i.load(), ExtStore.i.load()]);
  perfMark('stores');
  showFirstRun = await afterReset();
  // v2.11 onboarding: welcome + tour for fresh installs, a one-time banner for upgraders, first-visit tips.
  Onboarding.i.enabled = Uri.base.queryParameters['screen'] == null || Uri.base.queryParameters['tips'] == '1';
  await Onboarding.i.load(freshInstall: AppDb.i.firstRun, afterReset: showFirstRun != null);
  await loadTodayDot(); // v2.17.2 Home strip: today's clock dot style
  await loadMonthSnap(); // v2.17 Shift calendar month snap
  await loadHeroDraft(); // v2.15 layout preview (Settings › Appearance)
  final dq = int.tryParse(Uri.base.queryParameters['draft'] ?? ''); // dev screenshots: ?draft=0..3 (not saved)
  if (dq != null) heroDraft.value = dq.clamp(0, 3);
  await loadMe();
  await TeamStore.i.load(myName: meName.value); // v2.20 Team centre (demo crew on first run only)
  if (!kIsWeb) await TeamStore.i.initSec(); // v2.32 device keys + signed team log
  onMyNameChanged = (n) async { meName.value = n; try { (await SharedPreferences.getInstance()).setString('fixit_me_name', n); } catch (_) {} };
  BackupStore.i.load();
  if (!kIsWeb) {
    // v2.38.1: read the last backup result, then sweep leftovers of earlier backups (all of them if the last run was cut off)
    BackupJob.i.load().then((_) => sweepBackupTemp(olderThan: BackupJob.i.interrupted ? Duration.zero : const Duration(minutes: 10)));
  }
  perfSeedParts();
  perfSeedArcade();
  perfMark('beforeRunApp');
  installPresetHook(); // v2.31.5
  await installCrewShare(); // v2.33 Send to crew, game night, WhatsApp group link
  runApp(const BlackBookApp());
  WidgetsBinding.instance.addPostFrameCallback((_) => Future.wait([DocStore.i.ensureLoaded(), ProjectStore.i.ensureLoaded()]).then((_) => perfMark('lazyStores')));
  navigatorForJobs = () { tabIndex.value = kTabJobs; return tabKeys[kTabJobs].currentState; }; // v2.36.1 camera › Go to job
  perfAfterRunApp(openParts: () => tabIndex.value = kTabParts, openArcade: () => tabKeys[0].currentState?.push(MaterialPageRoute(builder: (_) => const ArcadeScreen())));
}

Future<void> openUrl(String u) => launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
Future<void> searchRs(String q) => launchUrl(
    Uri.parse('https://uk.rs-online.com/web/c/?searchTerm=${Uri.encodeQueryComponent(q)}'),
    mode: LaunchMode.externalApplication);

class BlackBookApp extends StatelessWidget {
  const BlackBookApp({super.key});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Listenable.merge([dark, glove]),
        builder: (_, _) {
          ThemeData t(Brightness b) => buildTheme(b, glove: glove.value);
          return MaterialApp(
              navigatorKey: rootNavKey,
            title: 'Black Book (prototype)',
            debugShowCheckedModeBanner: false,
            // Screenshot hook (web): ?inset=40 simulates an Android status bar (padding.top + a drawn bar).
            builder: Uri.base.queryParameters['inset'] == null ? null : (c, child) {
              final t = double.tryParse(Uri.base.queryParameters['inset']!) ?? 40;
              final mq = MediaQuery.of(c);
              return Directionality(textDirection: TextDirection.ltr, child: Material(type: MaterialType.transparency, child: Stack(children: [
                MediaQuery(data: mq.copyWith(padding: mq.padding.copyWith(top: t), viewPadding: mq.viewPadding.copyWith(top: t)), child: child!),
                Positioned(top: 0, left: 0, right: 0, height: t, child: IgnorePointer(child: Container(color: Colors.black.withValues(alpha: 0.55), padding: const EdgeInsets.symmetric(horizontal: 16), child: const Row(children: [
                  Text('20:46', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600, decoration: TextDecoration.none)), Spacer(),
                  Icon(Icons.signal_cellular_alt, color: Colors.white, size: 16), SizedBox(width: 4), Icon(Icons.wifi, color: Colors.white, size: 16), SizedBox(width: 4), Icon(Icons.battery_5_bar, color: Colors.white, size: 16),
                ])))),
              ])));
            },
            theme: t(Brightness.light),
            darkTheme: t(Brightness.dark),
            themeMode: dark.value ? ThemeMode.dark : ThemeMode.light,
            home: startScreen(),
          );
        },
      );
}


/// Header for pushed pages: back arrow is automatic, title doubles as breadcrumb. (No BETA tag since v2.5.)
AppBar bar(String title, {List<Widget> actions = const []}) =>
    AppBar(title: _fitTitle(title), actions: actions);

/// The full title always shows: it scales down a little instead of being cut off.
Widget _fitTitle(String t) => FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(t, maxLines: 1, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -.2)));

Widget _ib(Key k, String tip, IconData i, VoidCallback f) => IconButton(key: k, tooltip: tip, icon: Icon(i, size: 23), visualDensity: VisualDensity.compact, constraints: const BoxConstraints.tightFor(width: 42, height: 44), padding: EdgeInsets.zero, onPressed: f);

/// Standard tab header (v2.5). Left to right: title, +, ⋯, camera, search, Me (far right).
/// v2.15: the title is the brand lockup (mark + tab name + BLACK BOOK) with the amber rule under the bar, as on Home.
/// ⋯ is the master menu: it lists every option on the page, including the bar's own buttons.
AppBar topBar(BuildContext c, String title, {Widget? titleWidget, VoidCallback? onAdd, String addLabel = 'Add', Key? addKey, List<BarAction> more = const [], PreferredSizeWidget? bottom, ShareBackupMenu? menu}) {
  // v2.10: Quick photo (Single / Multiple, optional comments) saved to the inbox as ONE entry.
  Future<void> camera() => quickPhoto(c);
  final all = [
    if (onAdd != null) BarAction('add', addLabel, Icons.add, onAdd),
    ...more,
    BarAction('camera', 'Quick photo', Icons.photo_camera, camera, sub: 'To the quick-capture inbox'),
    BarAction('search', 'Search everything', Icons.search, () => go(c, const GlobalSearch())),
    BarAction('me', 'Me & settings', Icons.account_circle, () => openMe(c)),
  ];
  final m = menu?.withExtra(all, title) ?? ShareBackupMenu.page(key: const Key('page_menu'), title: title, extra: all);
  return AppBar(
    bottom: bottom == null ? const BrandRule() : RuledBottom(bottom),
    // v2.36: Shift and Tools & reference open from Home, so they get a back arrow there
    automaticallyImplyLeading: Navigator.maybeOf(c)?.canPop() ?? false,
    // v2.31.5: no gap reserved on the right of the title, so the lockup gets all the width up to the buttons.
    titleSpacing: 0,
    title: Padding(padding: const EdgeInsets.only(left: Space.l), child: titleWidget ?? BrandLockup(title: title, tagline: appName.toUpperCase())),
    actionsPadding: const EdgeInsets.only(right: 4),
    actions: [
      if (onAdd != null) _ib(addKey ?? const Key('bar_add'), addLabel, Icons.add, onAdd),
      m,
      _ib(const Key('header_camera'), 'Quick photo', Icons.photo_camera, camera),
      _ib(const Key('global_search'), 'Search', Icons.search, () => go(c, const GlobalSearch())),
      _ib(const Key('me'), 'Me & settings', Icons.account_circle, () => openMe(c)),
    ],
  );
}

void go(BuildContext c, Widget w) => Navigator.push(c, MaterialPageRoute(builder: (_) => w, settings: RouteSettings(name: w is LevelScreen ? w.groupId : null)));

final tabIndex = ValueNotifier<int>(0);
/// Photos from the header camera, not yet filed to a job or asset.
final quickInbox = <Photo>[];
/// Reference tab sub-tab: 0 = reference tables, 1 = calculators.
final refSub = ValueNotifier<int>(0);

/// Reference tab (v2.13 called it Black Book; v2.14 gave that name to the app): reference tables and calculators as two sub-tabs, so the bottom bar keeps 7 items.
class RefTab extends StatefulWidget {
  const RefTab({super.key});
  @override
  State<RefTab> createState() => _RefTabState2();
}

/// v2.18: the Tables / Calculators / Docs switcher now sits under each sub-tab's hero (see [RefSubBar]).
TabController? refTabs;

/// The Reference sub-tab bar, placed straight under the hero so the hero runs edge to edge under the header.
class RefSubBar extends StatelessWidget {
  const RefSubBar({super.key});
  @override
  Widget build(BuildContext c) => refTabs == null
      ? const SizedBox.shrink()
      : MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: TabBar(key: const Key('ref_subtabs'), controller: refTabs, tabs: const [Tab(icon: Icon(Icons.menu_book, size: 20), text: 'Tables', height: 54), Tab(icon: Icon(Icons.calculate, size: 20), text: 'Calculators', height: 54), Tab(icon: Icon(Icons.folder_open, size: 20), text: 'Docs', height: 54)]));
}

class _RefTabState2 extends State<RefTab> with SingleTickerProviderStateMixin {
  late final tc = refTabs = TabController(length: 3, vsync: this, initialIndex: refSub.value);
  void _sync() { if (tc.index != refSub.value) tc.animateTo(refSub.value); }
  @override
  void initState() {
    super.initState();
    refSub.addListener(_sync);
    tc.addListener(() => refSub.value = tc.index);
  }
  @override
  void dispose() { refSub.removeListener(_sync); if (refTabs == tc) refTabs = null; tc.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: topBar(c, referenceTitle, menu: ShareBackupMenu(key: const Key('section_menu'), level: ShareLevel.section, section: 'docs', tooltip: 'Docs: share & backup', target: () => ShareTarget.section('docs'))),
      body: TabBarView(controller: tc, children: const [ReferenceTab(embedded: true), CalculatorsTab(embedded: true), DocsTab(embedded: true)]));
}
final tabKeys = List.generate(7, (_) => GlobalKey<NavigatorState>());
// v2.36.1: Home · Assets · Jobs · Parts · Team · Arcade · Ref (SOPs are jobs; Shift lives on Home)
const _tabColours = [AppColors.accent, AppColors.assets, AppColors.jobs, AppColors.parts, crewColour, arcadeColor, AppColors.ref];
const kTabHome = 0, kTabAssets = 1, kTabJobs = 2, kTabParts = 3, kTabTeam = 4, kTabArcade = 5, kTabRef = 6;

/// Root shell: one Navigator per tab inside an IndexedStack, so the bottom bar
/// stays visible on every sub-page. Back pops within the tab; tapping the
/// active tab pops it to its root.
class Shell extends StatefulWidget {
  final int initialTab;
  final Widget? initialPage;
  final Widget? mePage;
  final bool openMe;
  const Shell({super.key, this.initialTab = 0, this.initialPage, this.openMe = false, this.mePage});
  static const roots = <Widget>[HomeTab(), AssetsTab(), JobsScreen(), PartsTab(), CrewScreen(), ArcadeScreen(), RefTab()];
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  @override
  void initState() {
    super.initState();
    tabIndex.value = widget.initialTab;
    if (widget.openMe) WidgetsBinding.instance.addPostFrameCallback((_) => openMe(context, page: widget.mePage));
    // v2.11: first-visit tip for the tab we open on (other tabs: on first switch)
    if (!widget.openMe) WidgetsBinding.instance.addPostFrameCallback((_) => Future.delayed(const Duration(milliseconds: 900), () => Onboarding.i.maybeTip(tabIndex.value)));
    // v2.29.4: once, the BlackBook folder panel (fresh installs after the welcome, upgraders on first open)
    if (!widget.openMe && realAndroid) WidgetsBinding.instance.addPostFrameCallback((_) => Future.delayed(const Duration(milliseconds: 1600), () { if (mounted && Onboarding.i.welcomeDone && !Onboarding.i.tourRunning) maybeFolderPrompt(context); }));
  }

  NavigatorState? get _nav => tabKeys[tabIndex.value].currentState;

  void _select(int v) {
    SelectionController.exitAll(); // v2.39: switching tab leaves any multi-select
    if (v == tabIndex.value) {
      _nav?.popUntil((r) => r.isFirst);
    } else {
      tabIndex.value = v;
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
      valueListenable: tabIndex,
      builder: (_, i, _) => PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) return;
              if (SelectionController.exitTop()) return; // v2.39: Back leaves multi-select first
              if (_nav?.canPop() ?? false) {
                _nav!.pop();
              } else if (i != 0) {
                tabIndex.value = 0;
              } else {
                SystemNavigator.pop();
              }
            },
            child: Scaffold(
              body: IndexedStack(index: i, children: [
                for (var t = 0; t < 7; t++)
                  // v2.15 draft 3 ("One surface"): the tab's colour fades down behind see-through pages.
                  SectionSurface(
                      color: _tabColours[t],
                      child: ValueListenableBuilder<int>(
                          valueListenable: heroDraft,
                          builder: (ctx, d, nav) => d < 2 ? nav! : Theme(data: draftTheme(Theme.of(ctx), d), child: nav!),
                          child: Navigator(
                            key: tabKeys[t],
                            onGenerateInitialRoutes: (_, _) => [
                              MaterialPageRoute(builder: (_) => Shell.roots[t]),
                              if (t == widget.initialTab && widget.initialPage != null) MaterialPageRoute(builder: (_) => widget.initialPage!),
                            ],
                          ))),
              ]),
              // v2.36.1: custom 7-tab bar — FittedBox keeps every label on one line on a 384 dp phone (S24 Ultra).
              bottomNavigationBar: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.2, child: _SevenTabBar(index: i, onSelect: _select)),
            ),
          ));
}

/// Opens Me as its own full-screen flow on the ROOT navigator (outside the tab navigators).
Future<void> openMe(BuildContext c, {Widget? page}) => Navigator.of(c, rootNavigator: true).push(PageRouteBuilder(
    settings: const RouteSettings(name: 'me'),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (_, _, _) => MeFlow(page: page),
    transitionsBuilder: (_, a, _, child) => SlideTransition(position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: FadeTransition(opacity: a, child: child))));

/// Compact 7-tab bar. Same destinations as [tabDestinations]; labels scale down instead of wrapping.
class _SevenTabBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onSelect;
  const _SevenTabBar({required this.index, required this.onSelect});
  @override
  Widget build(BuildContext c) {
    final scheme = Theme.of(c).colorScheme;
    final bar = NavigationBarTheme.of(c);
    return Material(
      key: const Key('nav_bar'),
      color: bar.backgroundColor ?? scheme.surfaceContainer,
      elevation: 3,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(children: [
            for (var t = 0; t < tabDestinations.length; t++)
              Expanded(
                child: Tooltip(
                  message: tabTooltips[t],
                  child: InkWell(
                    key: Key('nav_$t'),
                    onTap: () => onSelect(t),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(color: t == index ? (bar.indicatorColor ?? scheme.secondaryContainer) : Colors.transparent, borderRadius: BorderRadius.circular(16)),
                        child: Icon(tabIcons[t], size: 22, color: t == index ? scheme.onSecondaryContainer : scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 2),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(tabDestinations[t].label, maxLines: 1, style: TextStyle(fontSize: 11, letterSpacing: -.1, fontWeight: t == index ? FontWeight.w700 : FontWeight.w500, color: t == index ? scheme.onSurface : scheme.onSurfaceVariant)),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

const tabDestinations = [
  NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
  NavigationDestination(icon: Icon(Icons.precision_manufacturing), label: 'Assets'),
  NavigationDestination(icon: Icon(Icons.build), label: 'Jobs'),
  NavigationDestination(icon: Icon(Icons.inventory_2), label: 'Parts'),
  NavigationDestination(icon: Icon(Icons.groups), label: 'Team'),
  NavigationDestination(icon: Icon(Icons.sports_esports), label: 'Arcade'),
  NavigationDestination(icon: Icon(Icons.menu_book), label: 'Ref'),
];
const tabTooltips = ['Home', 'Assets', 'Jobs', 'Parts', 'Team', 'Arcade', 'Reference: tables, calculators, docs'];
const tabIcons = <IconData>[Icons.home, Icons.precision_manufacturing, Icons.build, Icons.inventory_2, Icons.groups, Icons.sports_esports, Icons.menu_book];

/// Me, Settings, Vault, Projects, Health… live in this flow. The bottom bar shows no tab selected;
/// tapping a tab closes the flow and opens that tab at its root. The X closes back to where you were.
class MeFlow extends StatefulWidget {
  final Widget? page;
  const MeFlow({super.key, this.page});
  @override
  State<MeFlow> createState() => _MeFlowState();
}

final meNavKey = GlobalKey<NavigatorState>();
/// v2.35.1: the app's root navigator, so Crew Link can ask (code check, admin Allow) from wherever you are.
final rootNavKey = GlobalKey<NavigatorState>();

class _MeFlowState extends State<MeFlow> {
  void _tab(int i) {
    Navigator.of(context).pop();
    tabIndex.value = i;
    tabKeys[i].currentState?.popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext c) {
    final scheme = Theme.of(c).colorScheme;
    final plain = WidgetStatePropertyAll(IconThemeData(color: scheme.onSurfaceVariant));
    final label = WidgetStatePropertyAll(TextStyle(fontSize: 10, letterSpacing: -.2, color: scheme.onSurfaceVariant, fontWeight: FontWeight.w500));
    return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          final n = meNavKey.currentState;
          if (n != null && n.canPop()) { n.pop(); } else { Navigator.of(c).pop(); }
        },
        child: Scaffold(
            body: Navigator(
                key: meNavKey,
                onGenerateInitialRoutes: (_, _) => [
                      MaterialPageRoute(builder: (_) => const MeScreen()),
                      if (widget.page != null) MaterialPageRoute(builder: (_) => widget.page!),
                    ]),
            bottomNavigationBar: NavigationBarTheme(
                data: NavigationBarThemeData(iconTheme: plain, labelTextStyle: label, indicatorColor: Colors.transparent),
                child: NavigationBar(key: const Key('me_navbar'), selectedIndex: 0, labelBehavior: NavigationDestinationLabelBehavior.alwaysShow, onDestinationSelected: _tab, destinations: tabDestinations))));
  }
}
