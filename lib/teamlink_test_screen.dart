// v2.37 Team Link test: run it on both phones at the same time. Each line is green (fine), amber (works, less
// reliably) or red (won't work), with a plain fix. The round trip sends random bytes only, never team data.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'crew_join.dart' show crewPermCheck, PermLine;
import 'crew_link_switch.dart' show crewLinkListenable, turnOnCrewLink;
import 'crewlink/link.dart';
import 'ds.dart';
import 'emu_link.dart' show CableLink;
import 'main.dart' show bar;
import 'team_link.dart';

enum TestMark { pending, ok, warn, bad }

class TestLine {
  final String key, label;
  TestMark mark;
  String detail, fix;
  TestLine(this.key, this.label, {this.mark = TestMark.pending, this.detail = '', this.fix = ''});
}

/// Test hook: how long to wait for the other phone.
Duration teamLinkTestWait = const Duration(seconds: 30);

class TeamLinkTestScreen extends StatefulWidget {
  const TeamLinkTestScreen({super.key});
  @override
  State<TeamLinkTestScreen> createState() => _TState();
}

class _TState extends State<TeamLinkTestScreen> {
  List<TestLine> lines = [];
  bool running = false;
  CrewLink? _h;

  @override
  void initState() { super.initState(); WidgetsBinding.instance.addPostFrameCallback((_) => _run()); }
  @override
  void dispose() { if (_h != null) _h!.keepAwake--; TlPlatform.screenOn(false); super.dispose(); }

  TestLine _line(String k, String l) { final x = TestLine(k, l); setState(() => lines.add(x)); return x; }
  void _set(TestLine x, TestMark m, [String d = '', String f = '']) { if (!mounted) return; setState(() { x..mark = m..detail = d..fix = f; }); }

  Future<void> _run() async {
    if (running) return;
    setState(() { running = true; lines = []; });
    TlPlatform.screenOn(true);
    TeamLinkLog.add('test   start');
    // 1 permissions and switches
    final p = _line('t_perms', 'Permissions and switches');
    final pl = await crewPermCheck(ask: true);
    final badReq = pl.where((x) => x.required && !x.ok).toList(), warn = pl.where((x) => !x.required && !x.ok).toList();
    _set(p, badReq.isNotEmpty ? TestMark.bad : warn.isNotEmpty ? TestMark.warn : TestMark.ok, [for (final x in [...badReq, ...warn]) x.label].join(', '), [for (final PermLine x in [...badReq, ...warn]) x.fix].join(' · '));
    // 2 Team Link on
    final on = _line('t_on', 'Team Link is searching');
    if (!mounted) return;
    await turnOnCrewLink(context);
    final h = CableLink.i.hub;
    if (h == null || !h.running) { _set(on, TestMark.bad, 'Team Link didn\'t start', 'Turn on Team Link from the Team tab, then run the test again'); setState(() => running = false); return; }
    if (_h == null) { _h = h; h.keepAwake++; }
    _set(on, h.failed.isEmpty ? TestMark.ok : TestMark.warn, h.failed.isEmpty ? 'Nearby and Wi-Fi started' : '${h.failed.keys.join(', ')} could not start', h.failed.isEmpty ? '' : fixFor(h.failed.values.first) ?? '');
    // 3 + 4 the other phone, over Wi-Fi and Nearby
    final wifi = _line('t_wifi', 'Wi-Fi: other phone heard'), nb = _line('t_nearby', 'Nearby: other phone found');
    final until = DateTime.now().add(teamLinkTestWait);
    while (DateTime.now().isBefore(until) && mounted) {
      final w = h.peers.values.any((x) => x.transport == 'wifi'), n = h.peers.values.any((x) => x.transport == 'nearby');
      if (w) _set(wifi, TestMark.ok, 'Seen on this network');
      if (n) _set(nb, TestMark.ok, 'Seen over Bluetooth');
      if ((w && n) || h.sessions.any((s) => s.state == SessionState.open)) break;
      await Future.delayed(const Duration(milliseconds: 500));
    }
    if (wifi.mark == TestMark.pending) _set(wifi, TestMark.warn, 'Not seen on Wi-Fi', 'Same Wi-Fi on both phones? Guest and office Wi-Fi often block phone-to-phone traffic. A hotspot on one phone works.');
    if (nb.mark == TestMark.pending) _set(nb, h.transports.any((t) => t.name == 'nearby') ? TestMark.warn : TestMark.bad, 'Not found over Nearby', 'Keep both phones close with Bluetooth on and Black Book open on the Team Link test');
    // 5 secured link
    final sec = _line('t_secure', 'Secured link');
    final until2 = DateTime.now().add(teamLinkTestWait);
    LinkSession? open;
    while (DateTime.now().isBefore(until2) && mounted) {
      open = h.sessions.where((s) => s.state == SessionState.open).firstOrNull;
      if (open != null) break;
      await Future.delayed(const Duration(milliseconds: 500));
    }
    if (open == null) {
      _set(sec, TestMark.bad, 'No secured link', h.lastError?.fix ?? 'Both phones must be in the same team. Run the test on both phones at the same time.');
    } else {
      _set(sec, TestMark.ok, 'Linked over ${open.transport == 'wifi' ? 'Wi-Fi' : 'Nearby'}');
      // 6 round trips
      final rt = _line('t_rtt', 'Round trip 1 KB · 100 KB · 2 MB');
      try {
        final r = <String>[];
        var mbps = 0.0;
        for (final b in [1024, 100 * 1024, 2 << 20]) {
          final ms = await DiagChannel.i.roundTrip(open, b);
          r.add('${b >= 1 << 20 ? '${b >> 20} MB' : '${b >> 10} KB'} $ms ms');
          if (b == 2 << 20 && ms > 0) mbps = (2 * 2 * 1000 / ms);
        }
        _set(rt, mbps > 0 && mbps < .2 ? TestMark.warn : TestMark.ok, '${r.join(' · ')}${mbps > 0 ? ' · ${mbps.toStringAsFixed(1)} MB/s' : ''}', mbps > 0 && mbps < .2 ? 'Slow link: move closer, or use the same Wi-Fi' : '');
      } on TimeoutException {
        _set(rt, TestMark.warn, 'No echo', 'The other phone needs Black Book v2.37 or newer for this check');
      } catch (e) {
        _set(rt, TestMark.bad, '$e', 'Try again with the phones closer');
      }
    }
    TeamLinkLog.add('test   done ${[for (final l in lines) '${l.key}=${l.mark.name}'].join(' ')}');
    if (mounted) setState(() => running = false);
  }

  @override
  Widget build(BuildContext c) {
    Color col(TestMark m) => switch (m) { TestMark.ok => const Color(0xFF3FB950), TestMark.warn => const Color(0xFFD29922), TestMark.bad => AppColors.danger, TestMark.pending => Theme.of(c).colorScheme.onSurfaceVariant };
    IconData ic(TestMark m) => switch (m) { TestMark.ok => Icons.check_circle, TestMark.warn => Icons.error_outline, TestMark.bad => Icons.cancel, TestMark.pending => Icons.more_horiz };
    return ListenableBuilder(
        listenable: crewLinkListenable(),
        builder: (c, _) => Scaffold(
            appBar: bar('Team Link test'),
            bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.m), child: Row(children: [
              Expanded(child: SecondaryButton('Export log', key: const Key('tl_export2'), icon: Icons.ios_share, onPressed: () => exportTeamLinkLog(c))),
              const SizedBox(width: Space.s),
              Expanded(child: PrimaryButton(running ? 'Testing…' : 'Run again', key: const Key('tl_run'), icon: Icons.play_arrow, onPressed: running ? null : _run)),
            ]))),
            body: ListView(key: const Key('tl_test'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
              HeroHeader(eyebrow: 'Team', title: 'Team Link test', subtitle: 'Open this on both phones at the same time, side by side', icon: Icons.network_check, color: const Color(0xFF26A69A), stats: [
                HeroStat('fine', value: lines.where((l) => l.mark == TestMark.ok).length),
                HeroStat('warnings', value: lines.where((l) => l.mark == TestMark.warn).length),
                HeroStat('problems', value: lines.where((l) => l.mark == TestMark.bad).length),
              ]),
              SectionCard(icon: Icons.checklist, title: 'Checks', accent: const Color(0xFF26A69A), children: [
                for (final l in lines)
                  ListTile(key: Key('${l.key}_${l.mark.name}'), leading: Icon(ic(l.mark), color: col(l.mark)), title: Text(l.label), subtitle: l.detail.isEmpty && l.fix.isEmpty ? null : Text([if (l.detail.isNotEmpty) l.detail, if (l.fix.isNotEmpty) l.fix].join('\n')),
                      trailing: l.key == 't_perms' && l.mark != TestMark.ok ? TextButton(key: const Key('tl_battery'), onPressed: () => TlPlatform.openBattery(), child: const Text('Battery')) : null),
              ]),
              const Padding(padding: EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m), child: Text('The round trip sends random bytes only. Nothing about your team, jobs or vault is sent.', style: TextStyle(fontSize: 12))),
            ])));
  }
}

/// Test seam: where the exported text goes (the share sheet in the app).
Future<void> Function(String name, String text) shareDebugLog = (name, text) async {
  await SharePlus.instance.share(ShareParams(files: [XFile.fromData(utf8.encode(text), name: name, mimeType: 'text/plain')], fileNameOverrides: [name], subject: 'Black Book Team Link log'));
};

/// The user taps Export: the log goes to the share sheet and they choose where (nothing is sent automatically).
Future<void> exportTeamLinkLog(BuildContext c) async {
  final t = DateTime.now();
  final name = 'blackbook-teamlink-${t.year}${t.month.toString().padLeft(2, '0')}${t.day.toString().padLeft(2, '0')}-${t.hour.toString().padLeft(2, '0')}${t.minute.toString().padLeft(2, '0')}.txt';
  await shareDebugLog(name, await TeamLinkLog.exportText());
}
