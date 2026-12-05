// Start screen selection and the ?screen=… screenshot/demo hooks used for docs and release screenshots (split out of main.dart in v2.9-clean). Normal launches only use the default branch of startScreen().
import 'setup_flow.dart';
import 'presets.dart';
import 'duel.dart' show DuelGame;
import 'ext_emu.dart' show ExtStore, ExtGame, LaunchLog;
import 'library.dart';
import 'ext_emu.dart' show extApp;
import 'game_folders.dart';
import 'find_games.dart';
import 'dolphin_netplay.dart';
import 'crewlink/link.dart' show LinkSession;
import 'file_share.dart';
import 'players.dart';
import 'controllers.dart';
import 'versus.dart';
import 'tournament.dart';
import 'free.dart';
import 'duel_screen.dart' show DuelLobby, DuelPlay;
import 'emu_cores.dart' show mgbaCore, bsnesCore, clownCore, pcsxCore;
import 'emu_screen.dart' show ArcadeScreen, PlayScreen, CoreNotice, BiosSlot;
import 'emu_store.dart' show EmuStore, Rom;
import 'export_ui.dart';
import 'list_filter.dart';
import 'package:flutter/material.dart';
import 'onboarding.dart';
import 'quick_photo.dart' show quickPhoto;
import 'share_bundle.dart';
import 'storage_ui.dart';
import 'me.dart';
import 'backups.dart';
import 'reset.dart';
import 'reset_ui.dart';
import 'share_ui.dart';
import 'share_menu.dart';
import 'backups.dart' show BackupStore, BackupRec, BackupsScreen, FullTransferScreen;
import 'screens.dart';
import 'hub.dart';
import 'ds.dart';
import 'shift.dart';
import 'data.dart';
import 'docs.dart';
import 'gallery.dart';
import 'video.dart';
import 'voice.dart';
import 'add_content.dart';
import 'scan_pdf.dart';
import 'projects.dart';
import 'vault.dart';
import 'calcs.dart';
import 'reference.dart';
import 'tree.dart' show pickGroup;
import 'parts.dart';
import 'home.dart';
import 'asset_edit.dart';
import 'ocr.dart';
import 'main.dart';
import 'crew.dart';
import 'emu_link_screen.dart' show LinkCableScreen;
import 'team.dart' show Grouping, TeamStore;
import 'team_screen.dart';
import 'sci_calc.dart';
import 'seasons.dart';

// Screenshot hook (web only): ?screen=name opens a screen directly, inside the shell.
Widget startScreen() {
  final n = Uri.base.queryParameters['screen'];
  ShareBackupMenu.autoOpen = Uri.base.queryParameters['menu'] == null ? null : '${Uri.base.queryParameters['menu']}:${Uri.base.queryParameters['sec'] ?? ''}';
  final m = <String, (int, Widget Function()?)>{
    'searchfocus': (0, () => const GlobalSearch()), 'homescroll': (0, () => const HomeTab(initialScroll: 640)),
    'home': (0, null), 'list': (1, null), 'asset': (1, () => AssetScreen(asset: assets[1])), 'jobs': (2, null), 'job': (2, () => JobScreen(job: j142)),
    'step': (2, () => StepCaptureScreen(job: j142, index: 1)), 'sops': (3, null), 'sop': (3, () => const SopCaptureScreen()), 'guided': (3, () => SopGuidedScreen(sop: sopFor('Replace EDM ceramic guide'), machine: 'DEMO-A101')),
    'reference': (6, null), 'table': (6, () => const _TableShot('bolt_torque')), 'table2': (6, () => const _TableShot('metric_coarse', filter: 'M1')),
    'vaultentry': (0, () => const _VaultShot(entry: true)), 'vaultlist': (0, () => const _VaultShot(entry: false)),
    'projjob': (0, () => const _ProjJobShot(0)), 'projfrom': (0, () => const _ProjJobShot(1)), 'projfinish': (0, () => const _ProjJobShot(2)), 'projwithjobs': (0, () => const _ProjJobShot(3)),
    'vaultsetup': (0, () => const VaultSetupScreen()), 'vaultform': (0, () => const VaultForm(preAsset: 'DEMO-A101')),
    'projects': (0, () => const ProjectsScreen()), 'project': (0, () => const ProjectScreen(id: 'PR1')), 'projitem': (0, () => const ProjItemScreen(projectId: 'PR1', itemId: 'I3')), 'itemwizard': (0, () => const ItemWizard()),
    'calcs': (6, null), 'crew': (0, () => const CrewScreen()), 'sci': (6, () => const SciCalcScreen(demo: true)), 'board': (0, () => const BoardScreen(id: 'B1')), 'spin': (0, () => const SpinnerScreen(id: 'W1', autoSpin: true, freezeAt: .35)), 'spinres': (0, () => const SpinnerScreen(id: 'W1', autoSpin: true)), 'games': (0, () => const GamesScreen()), 'lbshifts': (0, () => const LeaderboardScreen(grouping: Grouping.shifts)), 'cablehost': (0, () => const LinkCableScreen(demo: 'host')), 'nethost': (0, () => const LinkCableScreen(demo: 'host', netplay: true)), 'netjoin': (0, () => const LinkCableScreen(demo: 'join', netplay: true)), 'netplay': (0, () => _Later(const ArcadeScreen(), (c) => Navigator.of(c, rootNavigator: true).push(MaterialPageRoute(builder: (_) => PlayScreen(rom: _snesDemo(), demoFrame: const AssetImage('assets/emu/demo_frame_snes.png'), demoLinked: 'Alex Reed'))))), 'netpause': (0, () => _Later(const ArcadeScreen(), (c) => Navigator.of(c, rootNavigator: true).push(MaterialPageRoute(builder: (_) => PlayScreen(rom: _snesDemo(), demoFrame: const AssetImage('assets/emu/demo_frame_snes.png'), demoLinked: 'Alex Reed', demoPaused: true))))), 'tourneys': (0, () { _tourneyDemo(); return const TournamentsScreen(); }), 'bracket': (0, () => ListenableBuilder(listenable: TeamStore.i, builder: (_, _) => TournamentScreen(key: ValueKey(TeamStore.i.selfId), id: _tourneyDemo()))), 'gamer': (0, () { _gamerDemo(); return MemberScreen(id: TeamStore.i.members.keys.firstWhere((k) => k.startsWith('Mdemo'))); }), 'free': (0, () => _Later((() { _arcadeDemo(); _freeDemo(); return const ArcadeScreen(); })(), (c) => freeToPlayPanel(c, demo: true))), 'freebanner': (0, () { _arcadeDemo(); _freeDemo(); return const ArcadeScreen(); }), 'extgames': (0, () { _arcadeDemo(); return const ArcadeScreen(); }), 'linkup': (0, () { _arcadeDemo(); return const LinkUpScreen(); }), 'whowon': (0, () => _Later((() { _arcadeDemo(); return const ArcadeScreen(); })(), (c) => linkedWhoWon(c, peer: 'Alex Reed', demo: true))), 'whowonlocal': (0, () => _Later((() { _arcadeDemo(); return const ArcadeScreen(); })(), (c) => whoWonLocal(c, 'My kart racer', demo: true))), 'padpair': (0, () => _Later((() { _arcadeDemo(); return const ArcadeScreen(); })(), (c) => pairingPanel(c, demo: true))), 'players': (0, () => _Later((() { _arcadeDemo(); return const ArcadeScreen(); })(), (c) => showPlayersPanel(c))), 'season': (0, () => const SeasonScreen()), 'champ': (0, () => const SeasonScreen(shifts: true)), 'trophies': (0, () => const TrophyScreen()), 'duels': (0, () => const DuelLobby(demo: 'lobby')), 'duelinvite': (0, () => const DuelLobby(demo: 'invite')), 'd24': (0, () => const DuelPlay(game: DuelGame.make24, seed: 7)), 'dwire': (0, () => const DuelPlay(game: DuelGame.wire, seed: 3)), 'dtorque': (0, () => const DuelPlay(game: DuelGame.torque, seed: 5)), 'dart': (0, () => const DuelPlay(game: DuelGame.artillery, seed: 11)), 'dquiz': (0, () => const DuelPlay(game: DuelGame.quiz, seed: 2)), 'psxplay': (0, () => _Later(const ArcadeScreen(), (c) => Navigator.of(c, rootNavigator: true).push(MaterialPageRoute(builder: (_) => PlayScreen(rom: _psxDemo(), demoFrame: const AssetImage('assets/emu/demo_frame_snes.png')))))), 'bios': (0, () => Scaffold(appBar: AppBar(title: const Text('Cores & licences')), body: ListView(padding: const EdgeInsets.all(16), children: [const CoreNotice(pcsxCore), BiosSlot(pcsxCore.bios!, demo: const []), const CoreNotice(bsnesCore), const CoreNotice(clownCore)]))), 'mdplay': (0, () => _Later(const ArcadeScreen(), (c) => Navigator.of(c, rootNavigator: true).push(MaterialPageRoute(builder: (_) => PlayScreen(rom: _mdDemo(), demoFrame: const AssetImage('assets/emu/demo_frame_snes.png')))))), 'mdpause': (0, () => _Later(const ArcadeScreen(), (c) => Navigator.of(c, rootNavigator: true).push(MaterialPageRoute(builder: (_) => PlayScreen(rom: _mdDemo(), demoFrame: const AssetImage('assets/emu/demo_frame_snes.png'), demoPaused: true))))), 'cablejoin': (0, () => const LinkCableScreen(demo: 'join')), 'cablelinked': (0, () => _Later(const ArcadeScreen(), (c) => Navigator.of(c, rootNavigator: true).push(MaterialPageRoute(builder: (_) => PlayScreen(rom: _arcadeDemo(), demoFrame: const AssetImage('assets/emu/demo_frame.png'), demoLinked: 'Alex Reed'))))), 'cablepause': (0, () => _Later(const ArcadeScreen(), (c) => Navigator.of(c, rootNavigator: true).push(MaterialPageRoute(builder: (_) => PlayScreen(rom: _arcadeDemo(), demoFrame: const AssetImage('assets/emu/demo_frame.png'), demoLinked: 'Alex Reed', demoPaused: true))))), 'connect': (0, () => _Later(const CrewScreen(), (c) => showConnect(c))), 'tracker': (0, () => const TrackerScreen(id: 'Kdemo_tea')), 'kitty': (0, () => const TrackerScreen(id: 'Kdemo_kitty')), 'crewlink': (0, () => const CrewLinkScreen(demo: true)), 'gclog': (0, () => _Later((() { _arcadeDemo(); ExtLauncher.have = {'org.dolphinemu.dolphinemu'}; LaunchLog.entries.clear(); LaunchLog.add('org.dolphinemu.dolphinemu', 'dolphin', 'ok', 'action=android.intent.action.MAIN\ncomponent=org.dolphinemu.dolphinemu/.ui.main.MainActivity\ncategories=android.intent.category.LAUNCHER\nflags=0x10000000\ndata=null\nclipData=null\nextra AutoStartFile=content://com.android.externalstorage.documents/tree/primary%3ABlackBook%2FGames%2FGameCube/document/primary%3ABlackBook%2FGames%2FGameCube%2FMy%20kart%20racer!!.rvz'); return const ArcadeScreen(initialScroll: 1400); })(), (c) async { consoleSettings(c, consoleById('gcwii'), coreInfo: (_) => const SizedBox()); await Future.delayed(const Duration(milliseconds: 600)); if (c.mounted) await showPanel(context: c, title: 'Launch log', builder: (d) => Padding(padding: const EdgeInsets.all(Space.l), child: SelectableText(LaunchLog.text, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)))); })), 'presets': (0, () => _Later((() { _arcadeDemo(); ExtLauncher.have = {'org.dolphinemu.dolphinemu'}; PresetStore.i..presets.clear()..presets.addAll(const [PadPreset(id: 'p1', name: '8BitDo Pro 2', emu: 'dolphin', kind: 'gcpad', text: '[Profile]'), PadPreset(id: 'p2', name: 'Wii Remote sideways', emu: 'dolphin', kind: 'wiimote', text: '[Profile]')])..dolphinTree = 'content://org.dolphinemu.dolphinemu.user/tree/root'..dolphinIni = '[Android]\nShowInputOverlay = False\n'; return const ArcadeScreen(initialScroll: 1400); })(), (c) => presetsPanel(c, extApp('dolphin'), demo: true))), 'dsetup': (0, () => _Later((() { _arcadeDemo(); ExtLauncher.have = {}; return const ArcadeScreen(initialScroll: 1400); })(), (c) => setupFlowPanel(c, extApp('dolphin'), demoDolphin: const DolphinState(installed: true, tree: 'none', openTapped: true)))), 'dsetupdone': (0, () => _Later((() { _arcadeDemo(); ExtLauncher.have = {'org.dolphinemu.dolphinemu'}; SetupMarks.i.done.add('dolphin'); return const ArcadeScreen(initialScroll: 1400); })(), (c) => consoleSettings(c, consoleById('gcwii'), coreInfo: (_) => const SizedBox()))), 'ps2setup': (0, () => _Later((() { _arcadeDemo(); return const ArcadeScreen(initialScroll: 1400); })(), (c) => setupFlowPanel(c, extApp('nethersx2'), demoPs2: const Ps2State(installed: true)))), 'gcset': (0, () => _Later((() { _arcadeDemo(); ExtLauncher.have = {'org.dolphinemu.dolphinemu'}; return const ArcadeScreen(initialScroll: 1400); })(), (c) => consoleSettings(c, consoleById('gcwii'), coreInfo: (_) => const SizedBox()))), 'ps2help': (0, () => _Later((() { _arcadeDemo(); ExtLauncher.have = {}; return const ArcadeScreen(initialScroll: 1400); })(), (c) => consoleSettings(c, consoleById('ps2'), coreInfo: (_) => const SizedBox()))), 'chooseapp': (0, () => _Later((() { _arcadeDemo(); return const ArcadeScreen(initialScroll: 1400); })(), (c) => chooseExtApp(c, extApp('nethersx2'), demoApps: [('com.theemulatorapp.nethersx2', 'NetherSX2 Emulator'), ('org.dolphinemu.dolphinemu', 'Dolphin'), ('com.android.chrome', 'Chrome'), ('com.spotify.music', 'Spotify')]))), 'folders': (0, () => _Later((() { _arcadeDemo(); GameFolders.i..tree = 'content://com.android.externalstorage.documents/tree/primary%3ABlackBook'..base = ''; return const ArcadeScreen(); })(), (c) => gameFoldersPanel(c, importScanned: (_, _) async => 0, moveExisting: (_) async => 0, toMove: 3, demo: true))), 'dolphinhelp': (0, () => _Later((() { _arcadeDemo(); GameFolders.i..tree = 'content://com.android.externalstorage.documents/tree/primary%3ABlackBook'..base = ''; return const ArcadeScreen(initialScroll: 1180); })(), (c) => dolphinTrouble(c, ExtGame(id: 'Xd', app: 'dolphin', name: 'Mario Kart - Double Dash!! (USA).nkit.iso', uri: ''), launched: true, demo: true))), 'arcademany': (0, () { _arcadeDemo(); final now = DateTime.now(); for (var i = 1; i <= 14; i++) { EmuStore.i.roms.add(Rom(id: 'many$i', name: 'Homebrew GBA game $i', core: mgbaCore.id, system: 'gba', ext: 'gba', bytes: (i * 3) << 18, added: now.subtract(Duration(days: i)))); } return const ArcadeScreen(initialScroll: 560); }), 'foldergone': (0, () => _Later((() { _arcadeDemo(); return const ArcadeScreen(); })(), (c) => folderGonePanel(c, demo: true))), 'findres': (0, () => _Later((() { _arcadeDemo(); _findDemo(); return const ArcadeScreen(); })(), (c) => findGamesPanel(c, demo: true))), 'gctile': (0, () { _arcadeDemo(); return const ArcadeScreen(initialScroll: 1180); }), 'npinvite': (0, () => _Later((() { _arcadeDemo(); return const ArcadeScreen(initialScroll: 1180); })(), (c) => netplayInvitePanel(c, NetplayInvite(_DemoSession(), 'Super Smash Bros. Melee', 'x', '2609', '192.168.1.40', kDolphinPort), demo: true, demoMine: '2609'))), 'npsteps': (0, () => _Later((() { _arcadeDemo(); return const ArcadeScreen(initialScroll: 1180); })(), (c) => netplayStepsDemo(c))), 'folderprompt': (0, () => _Later((() { _arcadeDemo(); return const ArcadeScreen(); })(), (c) => folderPromptPanel(c, demo: true))), 'recvfile': (0, () => _Later((() { _shareDemo(); GameFolders.i..tree = 'content://com.android.externalstorage.documents/tree/primary%3ABlackBook'..base = ''; return const CrewLinkScreen(demo: true); })(), (c) => receivePanel(c, Transfer(id: 'r1', kind: 'file', name: 'Line 3 changeover.pdf', size: 18 << 20, meta: const {}, incoming: true, peerId: 'd1', peerName: 'Alex Reed', state: TState.offered), demoDest: (tree: GameFolders.i.tree, path: 'Received', label: 'BlackBook/Received')))), 'sendfile': (0, () { _shareDemo(); return const CrewLinkScreen(demo: true); }), 'ps2tile': (0, () { _arcadeDemo(); ExtLauncher.have = {}; return const ArcadeScreen(initialScroll: 1450); }), 'mygames': (0, () { _arcadeDemo(); return const ArcadeScreen(initialScroll: 330); }), 'arcade': (0, () { _arcadeDemo(); return const ArcadeScreen(); }), 'emuplay': (0, () => _Later(const ArcadeScreen(), (c) => Navigator.of(c, rootNavigator: true).push(MaterialPageRoute(builder: (_) => PlayScreen(rom: _arcadeDemo(), demoFrame: const AssetImage('assets/emu/demo_frame.png')))))), 'emupause': (0, () => _Later(const ArcadeScreen(), (c) => Navigator.of(c, rootNavigator: true).push(MaterialPageRoute(builder: (_) => PlayScreen(rom: _arcadeDemo(), demoFrame: const AssetImage('assets/emu/demo_frame.png'), demoPaused: true))))), 'docs': (6, null),
    'pdf': (6, () => const PdfViewerScreen(title: 'FANUC alarm list (DEMO)', page: 2)),
    'docpicker': (2, () => _Later(StepCaptureScreen(job: j142, index: 0), (c) => pickDoc(c, title: 'Link a document to this step'))),
    'pcd': (6, () => CalcScreen(calc: calcs.firstWhere((k) => k.name.startsWith('Bolt circle')))), 'thread': (6, () => const ThreadLookupScreen()),
    'search': (0, () => const GlobalSearch(initial: 'M8')), 'shift': (5, null), 'agenda': (5, () => const ShiftTab(agenda: true)), 'leave': (5, () => const LeaveScreen()), 'day': (5, () => DayPanel(date: DateTime.utc(2026, 10, 16), page: true)),
    'wiz1': (5, () => const ShiftWizard()), 'wiz2': (5, () => ShiftWizard(start: fromPreset(presets.first, anchor: DateTime.utc(2026, 10, 12)), initialStep: 1)), 'wiz3': (5, () => ShiftWizard(start: fromPreset(presets.first, anchor: DateTime.utc(2026, 10, 12)), initialStep: 2)), 'wiz3b': (5, () => ShiftWizard(start: fromPreset(presets.first, anchor: DateTime.utc(2026, 10, 12))..blocks.last.count = 6, initialStep: 2)), 'wiz4': (5, () => ShiftWizard(start: fromPreset(presets.first, anchor: DateTime.utc(2026, 10, 12)), initialStep: 3)), 'wiz5': (5, () => ShiftWizard(start: fromPreset(presets.first, anchor: DateTime.utc(2026, 10, 12))..name = 'My 28-day rota', initialStep: 4)), 
    'recorder': (2, () => _Later(JobScreen(job: j142), (c) => showModalBottomSheet(context: c, isScrollControlled: true, useRootNavigator: true, builder: (_) => const RecordSheet(demo: true)))),
    'voicestep': (2, () { if (j142.steps[0].audio.isEmpty) j142.steps[0].audio.add(VoiceNote(asset: 'assets/demo/voice.m4a', ms: 4000, transcript: 'Guide bore 0.05 mm oversize, ordered two spare guides for the drawer')); return JobScreen(job: j142); }),
    'player': (2, () => VideoPlayerScreen(clip: demoClip('Test burn (DEMO)'))), 'galleryvideos': (0, () => const GalleryScreen(initialFilter: 'Videos')),
    'jobvideo': (2, () => JobScreen(job: jobs.firstWhere((j) => j.steps.any((s) => s.clips.isNotEmpty)))), 'videochooser': (2, () => _Later(JobScreen(job: j142), (c) => pickClip(c))),
    'sharesheet': (2, () => ShareSheetScreen(target: ShareTarget('job', '${j142.id} ${j142.title}', jobs: [j142]))),
    'sharegroup': (1, () => ShareSheetScreen(target: ShareTarget.group(TreeStore.i.byId('g_c1')!))),
    'pairing': (2, () => _BundleShot((b) => NearbySendScreen(bundle: b, demo: true), () => ShareTarget('job', '${j142.id} ${j142.title}', jobs: [j142]))),
    'preview': (0, () => _BundleShot((b) => PreviewScreen(bundle: b), () => ShareTarget.group(TreeStore.i.byId('g_c1')!))),
    'merge': (0, () => _BundleShot((b) => MergeScreen(bundle: b), () => ShareTarget('job', '${j142.id} ${j142.title}', jobs: [j142], parts: PartsStore.i.parts.take(2).toList(), sops: [sopFor(allSopTitles().first)]), extraRef: true)),
    'receive': (0, () => const ReceiveScreen()), 'backups': (0, () => const BackupsScreen()), 'fulltransfer': (0, () => const FullTransferScreen()),
    'gallery': (0, () => const GalleryScreen()), 'galleryselect': (0, () { if (quickInbox.isEmpty) quickInbox.addAll([demo('cnc_handwheel', 'Photo'), demo('pneumatic_cyl', 'Photo'), demo('relay_rack', 'Photo'), demo('turret_mill', 'Photo')]); return const GalleryScreen(selectDemo: true, initialFilter: 'Inbox'); }),
    'health': (0, () => const StorageScreen()), 'storage': (0, () => const StorageScreen()),
    'importfull': (0, () => _BundleShot((b) => PreviewScreen(bundle: b), () => ShareTarget.full())),
    'importscope': (4, () => _BundleShot((b) => PreviewScreen(bundle: b, here: 'parts'), () => ShareTarget.section('jobs'))),
    'importparts': (4, () => _BundleShot((b) => PreviewScreen(bundle: b, here: 'parts'), () => ShareTarget.section('parts'))),
    'backupsdemo': (0, () { _seedBackupShots(); return const BackupsScreen(); }),
    'restoresummary': (0, () => RestoreSummaryScreen(full: true, result: ImportResult())), 'vault': (0, () => const VaultScreen()),
    'colour': (5, () => const _ColourShot()), 'daysheet': (5, () => const _SheetShot()),
    'jobcard': (2, () => JobScreen(job: j142)), 'viewer': (2, () => PhotoViewer(photos: j142.photos, index: 0)), 'markup': (2, () => const _MarkupShot()),
    'tree': (1, null), 'level': (1, () => const LevelScreen(groupId: 'g_c1')), 'machine': (1, () => AssetScreen(asset: assets.firstWhere((a) => a.id == 'DEMO-A101'))), 'group': (1, () => const GroupScreen(groupId: 'g_c1')), 
    'import': (1, () => const ImportScreen()), 'links': (0, () => const LinkEditorScreen()), 'camera': (2, () => const CameraScreen()),
    'assetmenu': (1, () => _Later(AssetScreen(asset: a101), (c) => assetOptions(c, a101, onPage: true))),
    'assetedit': (1, () => _Later(AssetScreen(asset: a101), (c) => editAsset(c, a101))),
    'assetphoto': (1, () => _Later(AssetScreen(asset: a101), (c) => changeAssetPhoto(c, a101))),
    'soppicker': (3, () => AssetPicker(initial: sopLinks['Replace EDM ceramic guide']!, title: 'Machines for this SOP')),
    'pw0': (4, () => const PartWizard()), 'pw3': (4, () => const PartWizard(demoFill: true, initialStep: 3)), 'pw6': (4, () => const PartWizard(demoFill: true, initialStep: 6)),
    'scan': (4, () => const CropScreen(asset: demoLabel, kind: 'partNo')),
    'scanresult': (4, () => const OcrResultScreen(asset: demoLabel, rect: Rect.fromLTRB(100, 250, 640, 330), kind: 'partNo')),
    'stepaddpart': (2, () => _Later(JobScreen(job: j142), (c) => StepActions.part(c, j142.steps[0], () {}, assetId: j142.assetId))),
    'tablezoom': (6, () { forceTableZoom(0.7); return const _TableShot('bolt_torque'); }),
    'jobmenu': (2, () => _Later(JobScreen(job: j142), (c) => jobOptions(c, j142, changed: () {}))),
    'stepadd': (2, () => _Later(JobScreen(job: j142), (c) => addToStep(c, j142.steps[0], () {}, assetId: j142.assetId))),
    'newjob': (2, () => const AssetPicker(initial: {'DEMO-A101'}, title: 'New job · which machine?', single: true)),
    'photochooser': (2, () => _Later(StepCaptureScreen(job: j142, index: 0), (c) => pickPhoto(c))),
    'panelmini': (2, () => _AutoEdit(JobScreen(job: j142), open: (c) => confirm(c, 'Delete step 2?', 'You can undo straight after.', 'Delete'))),
    'panelhalf': (2, () => _AutoEdit(JobScreen(job: j142), open: (c) => showPanel(context: c, size: PanelSize.half, title: 'Edit J-0142', builder: (_) => ListView(padding: const EdgeInsets.symmetric(horizontal: Space.l), children: [for (final l in ['Title', 'Date', 'Alarm code', 'Notes']) Padding(padding: const EdgeInsets.only(bottom: Space.s), child: TextField(decoration: InputDecoration(labelText: l)))]), footer: (_) => const PanelFooter()))),
    'panelfull': (1, () => _AutoEdit(AssetScreen(asset: assets[1]), open: (c) => pickDoc(c, title: 'Add manuals & documents', assetId: assets[1].id))),
    'linkmachine': (4, () => _AutoEdit(PartScreen(part: PartsStore.i.parts.firstWhere((p) => p.partNo == '6204-2RS')), open: (c) => pickAssets(c, {}, title: 'Link machines to 6204-2RS'))),
    'linkpart': (1, () => _AutoEdit(AssetScreen(asset: assets[1]), open: (c) => linkPart(c, assets[1].id))),
    'movegroup': (1, () => _AutoEdit(AssetScreen(asset: assets[1]), open: (c) => pickGroup(c, title: 'Move ${assets[1].name} to…'))),
    'addasset': (1, () => _AutoEdit(const Scaffold(), open: (c) => GroupScreen(groupId: TreeStore.i.groups.first.id).addAsset(c, TreeStore.i.groups.first))),
    'pickjob': (2, () => _AutoEdit(const Scaffold(), open: (c) => pickMachine(c, initial: 'DEMO-C2W1', title: 'New job · which machine?'))),
    'pickjobnone': (2, () => _AutoEdit(const Scaffold(), open: (c) => pickMachine(c, title: 'New job · which machine?'))),
    'pickpart': (4, () => _AutoEdit(PartScreen(part: PartsStore.i.parts.firstWhere((p) => p.partNo == '6204-2RS')), open: (c) { final p = PartsStore.i.parts.firstWhere((p) => p.partNo == '6204-2RS'); pickAssets(c, Set.of(p.assetIds), title: 'Link machines to 6204-2RS'); })),
    'filterparts': (4, () => _AutoEdit(const Scaffold(), open: (c) => openFilters(c, ListFilters()..sel['machine'] = {'DEMO-A101'}..sel['project'] = {'PR1'}, [
          const FilterDim('machine', 'Machine', Icons.precision_manufacturing),
          FilterDim('sop', 'Used in SOP', Icons.auto_stories, {for (final t in allSopTitles()) if (sopFor(t).parts.isNotEmpty) t: t}),
          FilterDim('project', 'In project', Icons.list_alt, {for (final p in ProjectStore.i.projects) p.id: p.name}),
        ]))),
    'filterjobs': (2, () => _AutoEdit(const Scaffold(), open: (c) => openFilters(c, ListFilters()..sel['group'] = {TreeStore.i.groups.first.id}, [FilterDim('group', 'Group', Icons.account_tree, groupOptions()), const FilterDim('machine', 'Machine', Icons.precision_manufacturing)]))),
    'filtersops': (3, () => _AutoEdit(const Scaffold(), open: (c) => openFilters(c, ListFilters()..sel['machine'] = {'DEMO-A002'}, [FilterDim('group', 'Group', Icons.account_tree, groupOptions()), const FilterDim('machine', 'Machine', Icons.precision_manufacturing)]))),
    'partsfiltered': (4, () { ListFilters.shot = ListFilters()..sel['machine'] = {'DEMO-A101', 'DEMO-A002'}; return const PartsTab(); }),
    'jobsfiltered': (2, () { ListFilters.shot = ListFilters()..sel['group'] = {TreeStore.i.groups.first.id}; return const JobsScreen(); }),
    'sopparts': (3, () { _seedSopParts(); return const SopCaptureScreen(title: 'Replace EDM ceramic guide'); }),
    'partsops': (4, () { _seedSopParts(); return PartScreen(part: PartsStore.i.parts.firstWhere((p) => p.id == 'P030')); }),
    'protect': (2, () => _AutoEdit(const Scaffold(), open: (c) => askProtection(c, 'Protect the file', logins: 2, startOn: false))),
    'protectwarn': (2, () => _AutoEdit(const Scaffold(), open: (c) => warnUnprotected(c, 2))),
    'emailpresets': (0, () => _AutoEdit(const Scaffold(), open: (c) { EmailPresets.value.value = ['supervisor@site.co.uk', 'stores@site.co.uk']; editEmailPresets(c); })),
    'sopexport': (3, () => _AutoEdit(const SopCaptureScreen(title: 'Replace EDM ceramic guide'), open: (c) => exportSop(c, 'Replace EDM ceramic guide', 3, const []))),
    'addphoto': (2, () => _AutoEdit(JobScreen(job: j142), open: (c) => pickPhoto(c))),
    'editsheet': (4, () => _AutoEdit(PartScreen(part: PartsStore.i.parts.firstWhere((p) => p.partNo == '6204-2RS')))),
    'parts': (4, null), 'part': (4, () => PartScreen(part: PartsStore.i.parts.firstWhere((p) => p.partNo == '6204-2RS'))), 'assetpage': (1, () => AssetScreen(asset: assets.firstWhere((a) => a.id == 'DEMO-A101'))),
  };
  if (n == 'docs' || n == 'pdf') refSub.value = 2;
  if (n == 'calcs' || n == 'stardelta' || n == 'pcd' || n == 'thread') refSub.value = 1;
  if (n == 'welcome') { wipeMemory(); return const FirstRunScreen(empty: true); }
  if (n == 'firstrun' || (n == null && showFirstRun != null)) return FirstRunScreen(empty: showFirstRun == 'empty');
  if (Uri.base.queryParameters['empty'] == '1') wipeMemory();
  if (n == 'reset') return const Shell(initialTab: 2, openMe: true, mePage: _ResetShot());
  if (n == 'settingsfull') return const Shell(initialTab: 2, openMe: true, mePage: SettingsScreen());
  if (n == 'scanpdf') return Shell(initialTab: 6, initialPage: FutureBuilder(future: demoPages(), builder: (_, f) => f.hasData ? ScanPdfScreen(pages: f.data!) : const SizedBox()));
  if (n == 'me') return const Shell(initialTab: 2, openMe: true);
  if (n == 'settings') return const Shell(initialTab: 2, openMe: true, mePage: SettingsScreen());
  if (n == 'vaultme') return const Shell(initialTab: 2, openMe: true, mePage: VaultScreen());
  // v2.11 onboarding shots: ?screen=onboard[&page=n], ?screen=coach[&step=n]
  if (n == 'onboard') return WelcomeScreen(initialPage: int.tryParse(Uri.base.queryParameters['page'] ?? '') ?? 0);
  if (n == 'coach') { WidgetsBinding.instance.addPostFrameCallback((_) => Future.delayed(const Duration(milliseconds: 1200), () => startTour(from: int.tryParse(Uri.base.queryParameters['step'] ?? '') ?? 0))); return const Shell(); }
  if (n == 'tipshot') { WidgetsBinding.instance.addPostFrameCallback((_) => Future.delayed(const Duration(milliseconds: 1200), () { Onboarding.i.enabled = true; Onboarding.i.welcomeDone = true; Onboarding.i.maybeTip(tabIndex.value); })); return Shell(initialTab: int.tryParse(Uri.base.queryParameters['tab'] ?? '') ?? 1); }
  if (n == 'quickphoto') { WidgetsBinding.instance.addPostFrameCallback((_) => Future.delayed(const Duration(milliseconds: 1200), () { final c = tabKeys[0].currentContext; if (c != null && c.mounted) quickPhoto(c); })); return const Shell(); }
  if (n == null && Onboarding.i.needsWelcome) return const WelcomeScreen();
  final e = m[n];
  if (e == null) return const Shell();
  return Shell(initialTab: e.$1, initialPage: e.$2?.call());
}

class _TableShot extends StatelessWidget {
  final String id;
  final String? filter;
  const _TableShot(this.id, {this.filter});
  @override
  Widget build(BuildContext c) => FutureBuilder(future: RefLib.load(), builder: (_, s) => s.connectionState != ConnectionState.done ? const SizedBox() : TableScreen(table: RefLib.tables.firstWhere((t) => t.id == id), filter: filter));
}

/// Screenshot: change the Days colour to pink through the store, then show the Shift tab.
class _ColourShot extends StatefulWidget {
  const _ColourShot();
  @override
  State<_ColourShot> createState() => _ColourShotState();
}

class _ColourShotState extends State<_ColourShot> {
  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 600), () {
      ShiftStore.i.setColour('D', 0xFFEC407A);
      ShiftStore.i.setColour('O', 0xFF546E7A);
    });
  }
  @override
  Widget build(BuildContext c) => const ShiftTab();
}

class _SheetShot extends StatefulWidget {
  const _SheetShot();
  @override
  State<_SheetShot> createState() => _SheetShotState();
}

class _SheetShotState extends State<_SheetShot> {
  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 800), () { if (mounted) openDay(context, DateTime.utc(2026, 10, 16)); });
  }
  @override
  Widget build(BuildContext c) => const ShiftTab();
}

/// Screenshot: markup editor with a few demo marks already drawn.
class _MarkupShot extends StatelessWidget {
  const _MarkupShot();
  @override
  Widget build(BuildContext c) => MarkupEditor(photo: j142.photos.first, demoMarks: true);
}
Job get j142 => jobs.firstWhere((j) => j.id == 'J-0142');
Asset get a101 => assets.firstWhere((a) => a.id == 'DEMO-A101');

/// Screenshot helper: shows [child] then runs [then] after it settles.
class _Later extends StatefulWidget {
  final Widget child;
  final void Function(BuildContext) then;
  const _Later(this.child, this.then);
  @override
  State<_Later> createState() => _LaterState();
}

class _LaterState extends State<_Later> {
  final k = GlobalKey();
  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 1200), () { if (k.currentContext != null) widget.then(k.currentContext!); });
  }
  @override
  Widget build(BuildContext c) => KeyedSubtree(key: k, child: widget.child);
}



/// Screenshot hook only (web): creates a throwaway vault (PIN 1234) with a sample entry.
class _VaultShot extends StatelessWidget {
  final bool entry;
  const _VaultShot({required this.entry});
  static Future<void> _prep() async {
    final v = VaultStore.i;
    if (!v.ready) await v.load();
    if (!v.unlocked) { v.isSetUp ? await v.unlockPin('1234') : await v.create('1234'); }
    if (v.entries.isEmpty) {
      await v.save(VaultEntry(id: 'VS2', title: 'CMM PC login', user: 'cmmuser', pass: 'Calypso-2024', host: 'CMM-PC-03', assets: {'DEMO-A103', 'DEMO-A104'}));
      await v.save(VaultEntry(id: 'VS1', title: 'HMI service login', user: 'service', pass: 'Sinu840D!svc', host: '192.168.214.1', notes: 'Service level 2. Change after the OEM visit.', assets: {'DEMO-A101', 'DEMO-A102'}, photos: [demo('control_panel', 'HMI login screen')], docs: ['SINUMERIK diagnostics manual (DEMO)'], fields: [['Access level', '2 (service)'], ['VNC port', '5900']])..content.addAll([ContentItem(ContentKind.voice, text: 'Password resets to default after a control software update.'), ContentItem(ContentKind.photo, photo: demo('relay_rack', 'Cabinet label')), ContentItem(ContentKind.part, ref: 'P001', qty: 1)]));
    }
  }
  @override
  Widget build(BuildContext c) => FutureBuilder(future: _prep(), builder: (_, s) => s.connectionState != ConnectionState.done ? const Scaffold(body: Center(child: CircularProgressIndicator())) : entry ? const VaultEntryScreen(id: 'VS1') : const VaultScreen());
}


/// Screenshot hook only (web): a job started from the "Fixture rebuild" project with some parts allocated.
class _ProjJobShot extends StatelessWidget {
  final int mode;
  const _ProjJobShot(this.mode);
  static Future<Job> _prep() async {
    if (ProjectStore.i.byId('PR1') == null) await ProjectStore.i.ensureLoaded();
    final p = ProjectStore.i.byId('PR1')!;
    final ex = jobs.where((j) => j.id == 'J-0160').firstOrNull;
    if (ex != null) return ex;
    final j = Job('J-0160', 'DEMO-A101', p.name, '—', '11/10/2026', [
      JobStep('Stripped old fixture clamps', photos: [demo('milling_tapping', 'Old clamps')])..parts[projKey('PR1', 'I1')] = 12,
      JobStep('Fitted new air fittings')..parts[projKey('PR1', 'I3')] = 4,
      JobStep(''),
    ], projectId: 'PR1');
    jobs.insert(0, j);
    if (!p.jobIds.contains(j.id)) p.jobIds.insert(0, j.id);
    return j;
  }
  @override
  Widget build(BuildContext c) => FutureBuilder<Job>(
      future: _prep(),
      builder: (_, s) {
        if (!s.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
        final j = s.data!;
        return switch (mode) {
          1 => _Later(JobScreen(job: j), (c) => StepActions.part(c, j.steps[2], () {})),
          2 => _Later(JobScreen(job: j), (c) => finishProjectJob(c, j)),
          3 => const ProjectScreen(id: 'PR1', initialScroll: 520),
          _ => JobScreen(job: j),
        };
      });
}




/// Screenshot helper: builds a bundle, then shows a sharing screen for it.
class _BundleShot extends StatelessWidget {
  final Widget Function(Bundle) child;
  final ShareTarget Function() target;
  final bool extraRef;
  const _BundleShot(this.child, this.target, {this.extraRef = false});
  @override
  Widget build(BuildContext c) => FutureBuilder<Bundle>(
      future: buildBundle(target(), from: 'Engineer 2 · Galaxy S24').then((b) {
        if (extraRef) (b.json['refAssets'] as Map)['X-77'] = 'Hurco VMX 42 (Engineer 2)';
        return b;
      }),
      builder: (_, f) => f.hasData ? child(f.data!) : const Scaffold(body: Center(child: CircularProgressIndicator())));
}


class _ResetShot extends StatelessWidget {
  const _ResetShot();
  @override
  Widget build(BuildContext c) => _Later(const SettingsScreen(), (c) => showResetSheet(c));
}


/// Screenshot hook only (web): example backup records of each scope (in memory, not saved).
void _seedSopParts() {
  final s = sopFor('Replace EDM ceramic guide');
  if (s.parts.isNotEmpty) return;
  setSopStepParts(s.steps[2], {'P030': 1});
  setSopStepParts(s.steps[3], {'P031': 4});
  if (s.info.isEmpty) s.info.addAll([ContentItem(ContentKind.text, text: 'Keep a spare ceramic guide in the EDM drawer (DEMO).'), ContentItem(ContentKind.photo, photo: demo('edm_wire', 'Guide seat'))]);
}

void _seedBackupShots() {
  final now = DateTime.now();
  BackupStore.i.list
    ..clear()
    ..addAll([
      BackupRec('s1', now.subtract(const Duration(hours: 2)), 3565158, {'machines': 46, 'jobs': 9, 'parts': 32}, scope: 'app', section: 'all'),
      BackupRec('s2', now.subtract(const Duration(days: 1)), 412000, {'parts': 32}, locked: false, scope: 'section', section: 'parts', title: 'All Parts'),
      BackupRec('s3', now.subtract(const Duration(days: 3)), 1830000, {'machines': 7, 'jobs': 3}, scope: 'group', section: 'assets', title: 'Cell 1'),
      BackupRec('s4', now.subtract(const Duration(days: 6)), 96000, {'SOPs': 1}, scope: 'item', section: 'sops', title: 'Replace EDM ceramic guide'),
    ]);
  BackupStore.i.loaded = true;
}

/// Screenshot hook: a page with the standard edit sheet open.
class _AutoEdit extends StatefulWidget {
  final Widget child;
  final void Function(BuildContext c)? open;
  const _AutoEdit(this.child, {this.open});
  @override
  State<_AutoEdit> createState() => _AutoEditState();
}

class _AutoEditState extends State<_AutoEdit> {
  final _k = GlobalKey();
  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 800), () { final c = _k.currentContext; if (c != null && c.mounted) { widget.open != null ? widget.open!(c) : askText(c, 'Edit Manufacturer', initial: 'SKF', ok: 'Save'); } });
  }
  @override
  Widget build(BuildContext c) => KeyedSubtree(key: _k, child: widget.child);
}

/// Screenshot-only Arcade library (no files: rows only). The frame is from the Black Book homebrew test ROM.
Rom _snesDemo() { _arcadeDemo(); return EmuStore.i.roms.firstWhere((r) => r.id == 'demo5'); }
Rom _psxDemo() { _arcadeDemo(); return EmuStore.i.roms.firstWhere((r) => r.id == 'demo7'); }
Rom _mdDemo() { _arcadeDemo(); return EmuStore.i.roms.firstWhere((r) => r.id == 'demo6'); }

Rom _arcadeDemo() {
  final s = EmuStore.i;
  if (s.roms.isEmpty) {
    final now = DateTime.now();
    s.roms.addAll([
      Rom(id: 'demo1', name: 'BB Test ROM (homebrew)', core: mgbaCore.id, system: 'gba', ext: 'gba', bytes: 4608, added: now, played: now.subtract(const Duration(minutes: 8))),
      Rom(id: 'demo2', name: 'My GBA game', core: mgbaCore.id, system: 'gba', ext: 'gba', bytes: 16 << 20, added: now.subtract(const Duration(days: 3)), played: now.subtract(const Duration(hours: 5))),
      Rom(id: 'demo3', name: 'My GBC game', core: mgbaCore.id, system: 'gbc', ext: 'gbc', bytes: 2 << 20, added: now.subtract(const Duration(days: 9))),
      Rom(id: 'demo5', name: 'Homebrew pong (SNES)', core: bsnesCore.id, system: 'snes', ext: 'sfc', bytes: 256 << 10, added: now.subtract(const Duration(days: 1))),
      Rom(id: 'demo6', name: 'My Mega Drive game', core: clownCore.id, system: 'md', ext: 'md', bytes: 2 << 20, added: now.subtract(const Duration(days: 2))),
      Rom(id: 'demo7', name: 'My PlayStation disc', core: pcsxCore.id, system: 'psx', ext: 'chd', bytes: 380 << 20, added: now.subtract(const Duration(days: 1))),
      Rom(id: 'demo4', name: 'Old cartridge backup', core: mgbaCore.id, system: 'gb', ext: 'gb', bytes: 512 << 10, added: now.subtract(const Duration(days: 20)), present: false),
    ]);
  }
  // v2.28: external games and controllers for the one-library screenshots
  if (ExtStore.i.games.isEmpty) {
    final now = DateTime.now();
    ExtLauncher.demo = true;
    ExtStore.i.persist = false;
    ExtStore.i.games.addAll([
      ExtGame(id: 'e1', app: 'dolphin', name: 'My kart racer (GameCube).rvz', uri: '', size: 900 * 1048576, plays: 6, played: now.subtract(const Duration(minutes: 3))),
      ExtGame(id: 'e2', app: 'dolphin', name: 'Party game (Wii).wbfs', uri: '', size: 4300 * 1048576, plays: 2),
      ExtGame(id: 'e3', app: 'nethersx2', name: 'Football 2004 (PS2).chd', uri: '', size: 2100 * 1048576),
    ]);
    Players.i
      ..persist = false
      ..demo = const [PadInfo('pad1', '8BitDo Pro 2'), PadInfo('pad2', 'Xbox Wireless Controller')];
    Controllers.i
      ..persist = false
      ..seen.addAll({'pad1': (vendor: 0x2dc8, product: 0x6003, name: '8BitDo Pro 2', bus: 'bluetooth'), 'pad2': (vendor: 0x045e, product: 0x0b13, name: 'Xbox Wireless Controller', bus: 'bluetooth')});
  }
  return s.roms.first;
}


// v2.29 screenshot demos
String _tourneyDemo() {
  final x = Tourneys();
  final have = x.all.where((t) => t.j['demo'] == true && t.format == TFormat.double).firstOrNull;
  if (have != null) return have.id;
  final ids = [TeamStore.i.selfId, ...TeamStore.i.members.keys.where((k) => k.startsWith('Mdemo')).take(5)];
  final t = x.create(name: 'Break-room cup', format: TFormat.double, seeding: 'season', game: 'duel', gameName: 'Make 24', players: ids, demo: true);
  for (final m in x.matches(t.id).where((m) => !m.bye).take(2)) { x.claim(m, m.a); x.answer(x.matches(t.id).firstWhere((y) => y.id == m.id), true); }
  final p = x.matches(t.id).where((m) => !m.played && !m.bye).firstOrNull;
  if (p != null) x.claim(p, p.b);
  x.create(name: 'Pool league', format: TFormat.league, seeding: 'random', game: 'manual', gameName: 'Pool', players: ids.take(4).toList(), demo: true);
  return t.id;
}

void _gamerDemo() {
  final m = TeamStore.i.members.values.firstWhere((m) => m.id.startsWith('Mdemo'));
  m..tag = 'SparkyDave'..fav = 'Make 24'..main = 'Toad'..pads = '8BitDo Pro 2, Xbox pad';
}

void _freeDemo() {
  if (FreeLink.i.offers.isNotEmpty) return;
  FreeLink.i.offers.add(FreeOffer('Mdemo0', 'Alex Reed', 'Make 24', DateTime.now().add(const Duration(minutes: 25)).millisecondsSinceEpoch, null));
}

void _shareDemo() {
  final f = FileShare.i;
  if (f.transfers.isNotEmpty) return;
  f.transfers['d1'] = Transfer(id: 'd1', kind: 'file', name: 'Line 3 changeover.pdf', size: 18 << 20, meta: const {}, incoming: false, peerId: 'd1', peerName: 'Alex Reed', state: TState.sending)..done = 11 << 20;
  f.transfers['d2'] = Transfer(id: 'd2', kind: 'save', name: 'Kart racer.sav', size: 128 << 10, meta: const {'sys': 'gba', 'title': 'Kart racer'}, incoming: true, peerId: 'd2', peerName: 'Jordan Cole', state: TState.offered);
  f.transfers['d3'] = Transfer(id: 'd3', kind: 'invite', name: 'Break-room cup', size: 0, meta: const {'what': 'tourney'}, incoming: true, peerId: 'd1', peerName: 'Alex Reed', state: TState.offered);
}

class _DemoSession implements LinkSession {
  @override
  String get peerName => 'Alex Reed';
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

void _findDemo() {
  GameFolders.i..tree = 'content://com.android.externalstorage.documents/tree/primary%3ABlackBook'..base = '';
  FEntry e(String n, int mbs, [String f = '']) => FEntry(n, n, n, size: mbs * 1048576, folder: f);
  final f = FindGames.i..where = kDownloads..state = FindState.done..skippedHave = 2..skippedDup = 1..now = '';
  f.found = [
    FoundGame(consoleById('gba'), 'Golden Sun', [e('Golden Sun (USA).gba', 8, 'Games')]),
    FoundGame(consoleById('gba'), 'Advance Wars', [e('Advance Wars (Europe).gba', 8, 'Games')]),
    FoundGame(consoleById('snes'), 'Super Mario World', [e('Super Mario World.sfc', 1)]),
    FoundGame(consoleById('psx'), 'Crash Bandicoot', [e('Crash Bandicoot.cue', 0, 'PS1'), e('Crash Bandicoot.bin', 512, 'PS1')]),
    FoundGame(consoleById('psx'), 'Final Fantasy VII', [e('Final Fantasy VII (Disc 1).bin', 690, 'PS1'), e('Final Fantasy VII (Disc 2).bin', 680, 'PS1'), e('Final Fantasy VII (Disc 3).bin', 650, 'PS1')])..discTitle = 'Final Fantasy VII',
    FoundGame(consoleById('gcwii'), 'Super Smash Bros. Melee', [e('Melee.rvz', 1100)], sub: 'GameCube')..picked = false,
    FoundGame(consoleById('ps2'), 'Gran Turismo 4', [e('Gran Turismo 4.iso', 4300)]),
    FoundGame(consoleById('psx'), 'scph1001.bin', [const FEntry('b', 'b', 'scph1001.bin', size: 512 * 1024)], biosFolder: 'BIOS/PS1'),
  ];
}
