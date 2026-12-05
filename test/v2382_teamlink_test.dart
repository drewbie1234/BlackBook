// v2.38.2: Nearby status 8034 (decoded, fixed at the root), "nearby only" never latched when Nearby is not running,
// no "tap Allow" for a phone that is already a member, link-drop diagnostics, and the one-tap fix sheet.
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/crew_join.dart';
import 'package:fix_it/crewlink/link.dart';
import 'package:fix_it/crewlink/nearby_status.dart';
import 'package:fix_it/crewlink/sync.dart';
import 'package:fix_it/crewlink/transport_memory.dart';
import 'package:fix_it/crewsec/team2.dart';
import 'package:fix_it/nearby_fix.dart';
import 'package:fix_it/team.dart';
import 'package:fix_it/team_link.dart';

Future<TeamStore> phone(String name, {String team = 'T1'}) async {
  final s = TeamStore()..persist = false;
  s.fromJson({'self': 'M$name', 'team': team, 'name': 'Team', 'key': base64.encode(Uint8List(32)..fillRange(0, 32, 7)), 'members': [Member(id: 'M$name', name: name, updated: 1).toJson()]}, restore: true);
  await s.initSec(store: MemorySecrets());
  return s;
}

/// The in-memory pipe can leave a half-open test link whose close never completes; a real socket always does.
Future<void> down(CrewLink l) => l.stop().timeout(const Duration(seconds: 2), onTimeout: () {});

final _e8034 = NearbyStartError('discovery', PlatformException(code: 'Failure', message: '8034: MISSING_PERMISSION_ACCESS_COARSE_LOCATION'));
const _timeout = 'SocketException: Connection timed out (192.168.0.14 port 47812)';

void main() {
  final origPerms = TlPlatform.perms, origStatus = TlPlatform.status, origCheck = crewPermCheck;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TeamLinkLog.file = () async => null;
  });
  tearDown(() {
    TlPlatform.perms = origPerms; TlPlatform.status = origStatus; crewPermCheck = origCheck;
    CrewLink.debugSink = null; CrewLink.holdHook = null;
    CrewLink.peerStale = const Duration(seconds: 60); CrewLink.retryTick = const Duration(seconds: 3);
  });

  group('8034 decoded', () {
    test('the status table names 8034 and the neighbours', () {
      expect(nearbyStatusNames[8034], 'MISSING_PERMISSION_ACCESS_COARSE_LOCATION');
      expect(nearbyStatusNames[8036], 'MISSING_PERMISSION_ACCESS_FINE_LOCATION');
      expect(nearbyStatusNames[8001], 'STATUS_ALREADY_ADVERTISING');
      expect(nearbyStatusNames[8002], 'STATUS_ALREADY_DISCOVERING');
      expect(nearbyStatusNames[8025], 'MISSING_SETTING_LOCATION_MUST_BE_ON');
    });
    test('the plugin error text decodes to "8034 MISSING_PERMISSION_ACCESS_COARSE_LOCATION"', () {
      final e = PlatformException(code: 'Failure', message: '8034: MISSING_PERMISSION_ACCESS_COARSE_LOCATION');
      expect(nearbyStatusLabel(e), '8034 MISSING_PERMISSION_ACCESS_COARSE_LOCATION');
      expect(nearbyNeedsLocation(e), isTrue);
      expect(nearbyStatusLabel('timeout after 8034 ms'), '8034 MISSING_PERMISSION_ACCESS_COARSE_LOCATION', reason: 'any whole 8xxx token that is a known code');
      expect(nearbyStatusLabel('port 47812'), isNull);
      expect(nearbyAlreadyRunning(PlatformException(code: 'Failure', message: '8001: STATUS_ALREADY_ADVERTISING')), isTrue);
      expect('$_e8034', 'discovery failed: 8034 MISSING_PERMISSION_ACCESS_COARSE_LOCATION');
    });
    test('the 8034 fix names the Location setting, the exact path and the Location switch', () {
      final f = fixFor('$_e8034')!;
      expect(f, contains('Settings › Apps › Black Book › Permissions › Location › Allow'));
      expect(f, contains('approximate'));
    });
    test('the debug log keeps the status name but still hides long secrets', () {
      expect(TeamLinkLog.scrub('Nearby could not start: 8034 MISSING_PERMISSION_ACCESS_COARSE_LOCATION'), contains('MISSING_PERMISSION_ACCESS_COARSE_LOCATION'));
      expect(TeamLinkLog.scrub('key ${'A1B2C3D4' * 8}'), contains('<hidden>'));
      expect(TeamLinkLog.scrub('key ${'abcdef0123456789' * 4}'), contains('<hidden>'));
    });
  });

  group('permissions', () {
    List<String> need(int api, {bool loc = false}) => [for (final p in permLinesFor(TlStatus(sdk: api), scan: true, adv: true, con: true, wifiPerm: true, fineLoc: loc, btOn: true)) if (p.required && !p.ok) p.key];
    test('Location is required on Android 11, 12, 13, 16 and 17 alike (v2.38.1 skipped it from 13 up)', () {
      for (final api in [30, 31, 33, 34, 36, 37]) {
        expect(need(api), contains('perm_location'), reason: 'api $api');
        expect(need(api, loc: true), isEmpty, reason: 'api $api');
      }
      expect([for (final p in permLinesFor(const TlStatus(sdk: 37), scan: true, adv: true, con: true, wifiPerm: true, fineLoc: true, btOn: true)) p.key], containsAll(['perm_nearby', 'perm_wifi', 'perm_location']));
    });
    test('the Location switch is required up to Android 12, a warning from 13', () {
      PermLine on(int api) => permLinesFor(TlStatus(sdk: api, locationOn: false), scan: true, adv: true, con: true, wifiPerm: true, fineLoc: true, btOn: true).firstWhere((p) => p.key == 'perm_loc_on');
      expect(on(32).required, isTrue);
      expect(on(36).required, isFalse);
      expect(on(37).required, isFalse);
    });
    test('an "Approximate" Location grant counts; a missing one does not (Android reports it per permission)', () async {
      TlPlatform.status = () async => const TlStatus(sdk: 37);
      final base = {'scan': true, 'advertise': true, 'connect': true, 'wifi': true};
      TlPlatform.perms = () async => {...base, 'coarse': true, 'fine': false};
      var l = await origCheck(ask: false);
      expect(l.firstWhere((p) => p.key == 'perm_location').ok, isTrue);
      TlPlatform.perms = () async => {...base, 'coarse': false, 'fine': false};
      l = await origCheck(ask: false);
      expect(l.firstWhere((p) => p.key == 'perm_location').ok, isFalse);
      expect(permsReady(l), isFalse);
    });
    test('the debug export lists each permission', () async {
      TlPlatform.status = () async => const TlStatus(sdk: 36, maker: 'samsung');
      TlPlatform.perms = () async => {'scan': true, 'coarse': false};
      final t = await TeamLinkLog.exportText();
      expect(t, contains('permissions: scan=yes coarse=NO'));
    });
  });

  group('nearby only is never a dead end', () {
    Future<(TeamStore, TeamStore)> pair() async {
      final a = await phone('Engineer 1', team: 'TA'), b = await phone('Phone', team: 'TB');
      await a.createTeam('Team Yellow');
      b.startJoin(await a.newInvite());
      return (a, b);
    }

    test('Nearby failed with 8034 + "Use Nearby only" on: Wi-Fi still runs, peers are honoured, the join completes', () async {
      final (a, b) = await pair();
      final nW = MemoryNetwork(), nN = MemoryNetwork();
      final aW = MemoryTransport(nW, 'a2', kind: 'wifi'), bW = MemoryTransport(nW, 'b2', kind: 'wifi');
      final bN = MemoryTransport(nN, 'b', kind: 'nearby', failStart: _e8034);
      final la = CrewLinkService.build(transports: [aW], store: a, confirm: (s, c) async => true)..autoConnect = true;
      final lb = CrewLinkService.build(transports: [bN, bW], store: b, confirm: (s, c) async => true)..autoConnect = true..nearbyOnly = true;
      await Future.wait([la.start(), lb.start()]);
      for (var i = 0; i < 8; i++) { aW.rediscover(); bW.rediscover(); await Future<void>.delayed(const Duration(milliseconds: 300)); }
      await Future<void>.delayed(const Duration(seconds: 2));
      final logs = lb.log.map((e) => e.text).join(' | ');
      expect(lb.activeTransports, {'wifi'}, reason: logs);
      expect(lb.nearbyUp, isFalse);
      expect(logs, isNot(contains('could not search at all')));
      expect(logs, contains('Nearby could not start: discovery · 8034 MISSING_PERMISSION_ACCESS_COARSE_LOCATION'));
      expect(b.teamId, a.teamId, reason: logs);
      await down(la); await down(lb);
    });

    test('Wi-Fi timeouts with Nearby down never latch "Nearby only"', () async {
      final a = await phone('Ann'), b = await phone('Bob');
      final nW = MemoryNetwork(), nN = MemoryNetwork();
      final aW = MemoryTransport(nW, 'a2', kind: 'wifi');
      final bN = MemoryTransport(nN, 'b', kind: 'nearby', failStart: _e8034);
      final bW = MemoryTransport(nW, 'b2', kind: 'wifi', connectError: _timeout, delay: const Duration(milliseconds: 50));
      CrewLink.retryTick = const Duration(milliseconds: 200);
      final la = CrewLinkService.build(transports: [aW], store: a, confirm: (s, c) async => true);
      final lb = CrewLinkService.build(transports: [bN, bW], store: b, confirm: (s, c) async => true)..autoConnect = true;
      await Future.wait([la.start(), lb.start()]);
      for (var i = 0; i < 24; i++) { bW.rediscover(); await Future<void>.delayed(const Duration(milliseconds: 500)); }
      expect(bW.connects, greaterThan(2), reason: 'timeouts are retried, not given up on');
      expect(lb.lanBlocked, isFalse);
      expect(lb.log.any((e) => e.text.contains('keeps phones apart')), isFalse);
      expect(lb.log.any((e) => e.text.contains('could not search at all')), isFalse);
      expect(lb.activeTransports, {'wifi'});
      await down(la); await down(lb);
    });

    test('with Nearby really running, Wi-Fi timeouts latch it; a restart and Retry clear the latch', () async {
      final a = await phone('Ann'), b = await phone('Bob');
      final nW = MemoryNetwork(), nN = MemoryNetwork();
      final aW = MemoryTransport(nW, 'a2', kind: 'wifi');
      final bN = MemoryTransport(nN, 'b', kind: 'nearby');
      final bW = MemoryTransport(nW, 'b2', kind: 'wifi', connectError: _timeout);
      CrewLink.retryTick = const Duration(milliseconds: 200);
      final lb = CrewLinkService.build(transports: [bN, bW], store: b, confirm: (s, c) async => true)..autoConnect = true;
      final la = CrewLinkService.build(transports: [aW], store: a, confirm: (s, c) async => true);
      await Future.wait([la.start(), lb.start()]);
      for (var i = 0; i < 60 && !lb.lanBlocked; i++) { bW.rediscover(); await Future<void>.delayed(const Duration(milliseconds: 500)); }
      expect(lb.nearbyUp, isTrue);
      expect(lb.lanBlocked, isTrue, reason: 'Nearby is up, so using it alone is right: ${lb.log.map((e) => e.text).join(' | ')}');
      await lb.retryNow();
      expect(lb.lanBlocked, isFalse, reason: 'Retry clears it');
      lb.lanBlocked = true;
      await down(lb); await lb.start();
      expect(lb.lanBlocked, isFalse, reason: 'every start clears it');
      await down(la); await down(lb);
    });

    test('no Nearby transport at all: "Nearby only" is not honoured', () async {
      final (a, b) = await pair();
      final nW = MemoryNetwork();
      final bW = MemoryTransport(nW, 'b2', kind: 'wifi');
      final lb = CrewLinkService.build(transports: [bW], store: b, confirm: (s, c) async => true)..autoConnect = true..nearbyOnly = true;
      await lb.start();
      expect(lb.nearbyUp, isFalse);
      expect(lb.activeTransports, {'wifi'}, reason: 'no Nearby transport at all: nearby only is not honoured');
      await down(lb);
      expect(a.teamId, isNotEmpty);
    });
  });

  group('Allow hint', () {
    test('a refused connection is never "tap Allow"; a refused join is, but not for a member', () {
      const refused = 'SocketException: Connection refused (OS Error: Connection refused, errno = 111), address = 192.168.0.14, port = 41237';
      expect(fixFor(refused), isNot(contains('tap Allow')));
      expect(fixFor(refused, member: true), isNot(contains('tap Allow')));
      expect(fixFor('Join refused'), contains('tap Allow'));
      expect(fixFor('Join refused', member: true), isNot(contains('tap Allow')));
      expect(fixFor('Connection refused (errno = 111)'), contains('Open Black Book there'));
    });

    test('a team member that cannot connect is not told to tap Allow', () async {
      final a = await phone('Ann', team: 'TA');
      await a.createTeam('Team Yellow');
      final b = await phone('Bob', team: 'TB');
      b.startJoin(await a.newInvite());
      final nW = MemoryNetwork();
      final aW = MemoryTransport(nW, 'a2', kind: 'wifi'), bW = MemoryTransport(nW, 'b2', kind: 'wifi');
      final la = CrewLinkService.build(transports: [aW], store: a, confirm: (s, c) async => true)..autoConnect = true;
      final lb = CrewLinkService.build(transports: [bW], store: b, confirm: (s, c) async => true)..autoConnect = true;
      await Future.wait([la.start(), lb.start()]);
      await Future<void>.delayed(const Duration(seconds: 3));
      expect(b.teamId, a.teamId);
      await down(lb);
      // Bob is a member now, and the admin side goes away: its next connect is refused.
      final nW2 = MemoryNetwork();
      final aW2 = MemoryTransport(nW2, 'a3', kind: 'wifi', connectError: 'SocketException: Connection refused (errno = 111)');
      final lm = CrewLinkService.build(transports: [aW2], store: a, confirm: (s, c) async => true)..autoConnect = true;
      final cW2 = MemoryTransport(nW2, 'c3', kind: 'wifi');
      await lm.start();
      await cW2.start(me: 'Ann', tag: lm.identity().tag);
      await Future<void>.delayed(const Duration(seconds: 2));
      final errs = lm.log.where((e) => e.kind == 'error' && e.text.contains('Could not connect'));
      expect(errs, isNotEmpty);
      expect(errs.every((e) => !(e.fix ?? '').contains('tap Allow')), isTrue, reason: errs.map((e) => e.fix).join(' | '));
      await down(la); await down(lm);
    });
  });

  group('Wi-Fi peers', () {
    test('a peer that stops beaconing is forgotten, and a restarted phone replaces its old port', () async {
      final a = await phone('Ann', team: 'TA');
      await a.createTeam('Team Yellow');
      final nW = MemoryNetwork();
      final aW = MemoryTransport(nW, 'a2', kind: 'wifi', connectError: 'SocketException: Connection refused (errno = 111)');
      CrewLink.peerStale = const Duration(seconds: 1); CrewLink.retryTick = const Duration(milliseconds: 200);
      final traced = <String>[];
      CrewLink.debugSink = traced.add;
      final la = CrewLinkService.build(transports: [aW], store: a, confirm: (s, c) async => true)..autoConnect = true;
      await la.start();
      final tag = la.identity().tag;
      final p1 = MemoryTransport(nW, '10.0.0.5:47812', kind: 'wifi'), p2 = MemoryTransport(nW, '10.0.0.5:51000', kind: 'wifi');
      await p1.start(me: 'Bob', tag: tag);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(la.peers.keys, ['wifi:10.0.0.5:47812']);
      await p2.start(me: 'Bob', tag: tag); // same phone, new port
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(la.peers.keys, ['wifi:10.0.0.5:51000'], reason: 'the old port only ever gave "refused"');
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(la.peers, isEmpty, reason: 'no beacon for longer than the stale limit');
      expect(traced.any((l) => l.contains('wifi peer gone')), isTrue);
      await down(la);
    });
  });

  group('link diagnostics', () {
    test('an open link that ends says how long it was open and why; the hold hook follows the links', () async {
      final a = await phone('Ann', team: 'TA'), b = await phone('Bob', team: 'TB');
      await a.createTeam('Team Yellow');
      b.startJoin(await a.newInvite());
      final lines = <String>[];
      CrewLink.debugSink = lines.add;
      final holds = <String>[];
      CrewLink.holdHook = (on, who) => holds.add('$on:$who');
      final net = MemoryNetwork();
      final la = CrewLinkService.build(transports: [MemoryTransport(net, 'a', kind: 'nearby')], store: a, confirm: (s, c) async => true)..autoConnect = true;
      final lb = CrewLinkService.build(transports: [MemoryTransport(net, 'b', kind: 'nearby')], store: b, confirm: (s, c) async => true)..autoConnect = true;
      await Future.wait([la.start(), lb.start()]);
      await Future<void>.delayed(const Duration(seconds: 3));
      expect(b.teamId, a.teamId);
      expect(holds.where((h) => h.startsWith('true')), isNotEmpty, reason: 'a link opened');
      for (final s in [...la.sessions]) { await s.close(); }
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(lines.any((l) => l.contains('link ended') && l.contains('open ') && l.contains('last data')), isTrue, reason: lines.join('\n'));
      expect(holds.last, startsWith('false'), reason: holds.join(','));
      await down(la); await down(lb);
    });
  });

  group('fix sheet', () {
    const sizes = [Size(360, 800), Size(412, 874), Size(690, 840), Size(800, 960)];
    PermLine locLine(bool ok) => PermLine('perm_location', 'Location', 'why', ok, 'Settings › Apps › Black Book › Permissions › Location › Allow (Approximate is fine)', action: 'settings');
    for (final sz in sizes) {
      testWidgets('permanently denied: shows what is missing, the exact path and Open app settings (${sz.width.toInt()}×${sz.height.toInt()})', (t) async {
        t.view.physicalSize = sz; t.view.devicePixelRatio = 1; addTearDown(t.view.reset);
        var granted = false;
        crewPermCheck = ({bool ask = true}) async => [locLine(granted), const PermLine('perm_bt_on', 'Bluetooth is on', '', true, '')];
        late BuildContext ctx;
        await t.pumpWidget(MaterialApp(home: Builder(builder: (c) { ctx = c; return const SizedBox(); })));
        final done = showNearbyFix(ctx, detail: '8034 MISSING_PERMISSION_ACCESS_COARSE_LOCATION');
        await t.pumpAndSettle();
        expect(find.byKey(const Key('nearby_fix')), findsOneWidget);
        expect(find.byKey(const Key('nearby_fix_perm_location')), findsOneWidget);
        expect(find.textContaining('8034 MISSING_PERMISSION_ACCESS_COARSE_LOCATION'), findsOneWidget);
        await t.tap(find.byKey(const Key('nearby_fix_allow')));
        await t.pumpAndSettle();
        // asked, still not allowed: Android no longer asks, so go to Settings
        expect(find.byKey(const Key('nearby_fix_settings')), findsOneWidget);
        expect(find.textContaining('Settings › Apps › Black Book › Permissions › Location › Allow'), findsOneWidget);
        expect(t.takeException(), isNull, reason: 'no overflow');
        final r = t.getRect(find.byKey(const Key('nearby_fix_settings')));
        expect(r.bottom, lessThanOrEqualTo(sz.height));
        // the user allows it in Settings and comes back: the sheet notices and closes by itself
        granted = true;
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
        expect(await done, isTrue);
        expect(find.byKey(const Key('nearby_fix')), findsNothing);
      });
    }

    testWidgets('Allow in the dialog grants it: the sheet closes with true', (t) async {
      var granted = false;
      crewPermCheck = ({bool ask = true}) async { if (ask) granted = true; return [locLine(granted)]; };
      late BuildContext ctx;
      await t.pumpWidget(MaterialApp(home: Builder(builder: (c) { ctx = c; return const SizedBox(); })));
      final done = showNearbyFix(ctx);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('nearby_fix_allow')));
      await t.pumpAndSettle();
      expect(await done, isTrue);
    });
  });
}
