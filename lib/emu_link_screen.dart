// v2.21 Link cable screen: Arcade › Head to head › Link cable, and the game's pause panel › Link with crew mate.
// Step 1: connect to a crew mate (Crew Link, 4-digit code). Step 2: host a game, or join their invitation
// with your own copy. Each phone plays its own game file; only link signals go between the phones.
import 'package:flutter/material.dart';
import 'crew_link_switch.dart' show needCrewLink;
import 'crewlink/link.dart';
import 'crewlink/sync.dart';
import 'ds.dart';
import 'emu_cores.dart';
import 'emu_link.dart';
import 'emu_screen.dart' show PlayScreen, arcadeColor;
import 'emu_store.dart';
import 'main.dart';

const linkNote = 'Each phone plays its own copy of the game. Only the link-cable signals travel between the phones, '
    'encrypted with your team key. No game files, saves or titles are sent. Pausing pauses your team mate\'s game too.';
const linkTips = 'Pokémon Red/Blue/Yellow, Gold/Silver/Crystal: go to the Cable Club in a Pokémon Centre on both phones. '
    'FireRed/LeafGreen, Ruby/Sapphire/Emerald: use the Cable Club / Colosseum with the link cable (the wireless adapter isn\'t supported). '
    'It runs slower than a real cable over a slow connection.';

const netNote = 'Each phone plays its own copy of the game. Only button presses travel between the phones, encrypted with your team key. '
    'No game files, saves or titles are sent. Both games start from power-on and your own save is never changed.';
const netTips = 'Both phones need the same game (your own copies). The host is player 1, the other phone is player 2. '
    'Pick a two-player mode in the game. Save states, fast forward and reset are off while you play together. '
    'Over a slow connection the game waits for the other phone instead of going out of step.';

class LinkCableScreen extends StatefulWidget {
  /// Opened from a running game: host that game.
  final Rom? hostRom;
  /// Screenshot mode: 'host' or 'join'.
  final String? demo;
  /// v2.22: two-player netplay for SNES / Mega Drive (frame inputs) instead of the Game Boy link cable.
  final bool netplay;
  /// v2.28 Link up: the game picked from My games (hosting offers only this one).
  final Rom? pick;
  const LinkCableScreen({super.key, this.hostRom, this.demo, this.netplay = false, this.pick});
  @override
  State<LinkCableScreen> createState() => _CableState();
}

class _CableState extends State<LinkCableScreen> {
  CableLink get cl => CableLink.i;
  String status = '';
  bool searching = false;
  static const _demoPeer = PeerInfo('d1', 'Alex Reed', 'nearby');

  @override
  void initState() {
    super.initState();
    cl.addListener(_ch);
    if (widget.demo == null && cl.hub != null) searching = cl.hub!.running;
  }

  void _ch() { if (mounted) setState(() {}); }

  @override
  void dispose() {
    cl.removeListener(_ch);
    cl.hub?.removeListener(_ch); // v2.33.1: Crew Link stays as the user set it (on/off is the Crew Link button)
    super.dispose();
  }

  Future<void> _search() async {
    if (!CrewLinkService.supported) { setState(() => status = 'The link cable works on the phone.'); return; }
    if (!await needCrewLink(context, 'The link cable')) return; // v2.33.1: the shared Crew Link, turned on here if it's off
    cl.hub?.addListener(_ch);
    if (!mounted) return;
    setState(() { searching = true; status = 'Looking for your team…'; });
  }

  LinkSession? get _open => cl.hub?.sessions.where((s) => s.state == SessionState.open).firstOrNull ?? cl.session;

  Future<void> _connect(PeerInfo p) async {
    setState(() => status = 'Connecting to ${p.name}…');
    try { final s = await cl.hub!.connect(p); await s.opened; if (mounted) setState(() => status = 'Connected to ${p.name}'); }
    catch (e) { if (mounted) setState(() => status = '$e'); }
  }

  Future<void> _host(LinkSession s, Rom r) async {
    await cl.host(s, linkFamily(r.system));
    if (!mounted) return;
    if (widget.hostRom != null) { Navigator.pop(context); } else { Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => PlayScreen(rom: r))); }
  }

  Future<void> _join(Rom r) async {
    await cl.accept();
    if (mounted) Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => PlayScreen(rom: r)));
  }

  Widget _sec(String t, [String? n]) => Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.xs),
      child: Row(children: [Text(t.toUpperCase(), style: AppText.section), const Spacer(), if (n != null) Text(n, style: Theme.of(context).textTheme.bodySmall)]));

  Widget _game(Rom r, VoidCallback onTap, String verb) {
    final sys = systemById(r.system) ?? sysGba;
    return ListTile(
        key: Key('cable_rom_${r.id}'),
        leading: CircleAvatar(backgroundColor: Color(sys.color).withValues(alpha: .18), child: Text(sys.short, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(sys.color)))),
        title: Text(r.name), subtitle: Text(sys.name), trailing: FilledButton.tonal(onPressed: onTap, child: Text(verb)), onTap: onTap);
  }

  @override
  Widget build(BuildContext c) {
    final demo = widget.demo;
    final store = EmuStore.i;
    final net = widget.netplay;
    final ok = net ? {for (final x in netplaySystems) x.id} : const {'gb', 'gbc', 'gba'};
    final roms = (demo != null ? (net ? _demoNetRoms : _demoRoms) : store.roms.where((r) => r.present).toList()).where((r) => ok.contains(r.system)).toList();
    final what = net ? 'Two players' : 'Link cable';
    final session = demo != null ? null : _open;
    final peerName = demo != null ? 'Alex Reed' : session?.peerName;
    final invite = demo == 'join' ? null : cl.invite;
    final inviteFam = demo == 'join' ? (net ? 'snes' : 'gba') : invite?.family;
    final peers = demo != null ? const [_demoPeer] : (cl.hub?.peers.values.toList() ?? const <PeerInfo>[]);
    final hostList = widget.hostRom != null ? [widget.hostRom!] : widget.pick != null ? [widget.pick!] : roms;
    final title = cl.linked && demo == null ? 'Linked with ${cl.peerName}' : peerName != null ? 'Connected to $peerName' : what;
    final sub = demo == 'host' ? 'Pick a game to host. Alex picks his own copy.' : demo == 'join' ? (net ? 'Alex Reed wants a two-player Super Nintendo game' : 'Alex Reed wants to link a Game Boy Advance game')
        : (cl.status.isNotEmpty ? cl.status : status.isNotEmpty ? status
            : net ? 'Play Super Nintendo, Mega Drive and PlayStation games you both own as player 1 and 2. Connect to a team mate first.' : 'Battle and trade in Game Boy games you both own. Connect to a team mate first.');
    final linkTxt = inviteFam != null ? _short(inviteFam) : widget.hostRom != null ? _short(linkFamily(widget.hostRom!.system)) : (net ? '2P' : 'cable');
    return Scaffold(
        appBar: bar(what),
        body: ListView(key: const Key('cable_list'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
          HeroHeader(section: true, heroKey: const Key('cable_hero'), eyebrow: 'Versus · Team Link', title: title, subtitle: sub, icon: net ? Icons.sports_esports : Icons.cable, color: arcadeColor,
              stats: [HeroStat('team mate', text: peerName ?? '—'), HeroStat('your games', value: roms.length), HeroStat(net ? 'mode' : 'link', text: linkTxt)],
              quick: [
                if (peerName == null) HeroQuick(searching ? 'Searching…' : 'Find team mate', Icons.radar, searching ? () {} : _search, key: const Key('cable_search')),
                if (cl.linked && demo == null) HeroQuick('Unlink', Icons.link_off, () => cl.unlink(), key: const Key('cable_unlink')),
              ]),
          if (inviteFam != null) ...[
            _sec('Join ${demo != null ? 'Alex' : invite!.from.peerName}\'s link'),
            Padding(padding: const EdgeInsets.symmetric(horizontal: Space.l), child: Text('Pick your own ${familyName(inviteFam)} game:', style: Theme.of(c).textTheme.bodyMedium)),
            for (final r in roms.where((r) => linkFamily(r.system) == inviteFam)) _game(r, demo != null ? () {} : () => _join(r), 'Join'),
            if (!roms.any((r) => linkFamily(r.system) == inviteFam)) const Padding(padding: EdgeInsets.all(Space.l), child: Text('You have no game of that type. Add your own copy in Arcade › My games first.')),
            if (demo == null) Padding(padding: const EdgeInsets.symmetric(horizontal: Space.l), child: Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => cl.decline(), child: const Text('No thanks')))),
          ] else if (peerName != null) ...[
            _sec('Host a game', '${hostList.length}'),
            for (final r in hostList) _game(r, demo != null ? () {} : () => _host(session!, r), 'Host'),
            if (hostList.isEmpty) const Padding(padding: EdgeInsets.all(Space.l), child: Text('Add a game you own in Arcade › My games first.')),
          ] else ...[
            _sec('Team phones nearby', '${peers.length}'),
            for (final p in peers)
              ListTile(key: Key('cable_peer_${p.id}'), leading: Icon(p.transport == 'wifi' ? Icons.wifi : Icons.bluetooth), title: Text(p.name), subtitle: Text(p.transport == 'wifi' ? 'Same Wi-Fi / hotspot' : 'Nearby (Bluetooth)'), trailing: const Icon(Icons.link), onTap: () => _connect(p)),
            if (peers.isEmpty) const Padding(padding: EdgeInsets.symmetric(horizontal: Space.l), child: Text('Tap Find team mate on both phones. You must be in the same team (scan their team QR first).')),
          ],
          _sec('How it works'),
          Padding(padding: const EdgeInsets.symmetric(horizontal: Space.l), child: Text(net ? netTips : linkTips, style: Theme.of(c).textTheme.bodySmall)),
          Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, 0),
              child: Row(key: const Key('cable_note'), crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.lock_outline, size: 16, color: Theme.of(c).colorScheme.onSurfaceVariant),
                const SizedBox(width: Space.s),
                Expanded(child: Text(net ? netNote : linkNote, style: Theme.of(c).textTheme.bodySmall)),
              ])),
        ]));
  }
}

String _short(String fam) => const {'gba': 'GBA', 'gb': 'GB', 'snes': 'SNES', 'md': 'MD', 'psx': 'PS1'}[fam] ?? fam.toUpperCase();

final _demoNetRoms = [
  Rom(id: 'demo_sk', name: 'My Super Kart', core: 'bsnes_libretro', system: 'snes', ext: 'sfc', bytes: 1 << 20, added: DateTime(2026, 10, 1)),
  Rom(id: 'demo_st', name: 'Street brawler', core: 'clownmdemu_libretro', system: 'md', ext: 'md', bytes: 2 << 20, added: DateTime(2026, 10, 1)),
  Rom(id: 'demo_ps', name: 'My racing disc', core: 'pcsx_rearmed_libretro', system: 'psx', ext: 'chd', bytes: 380 << 20, added: DateTime(2026, 10, 1)),
  Rom(id: 'demo_hp', name: 'Homebrew pong', core: 'bsnes_libretro', system: 'snes', ext: 'sfc', bytes: 256 << 10, added: DateTime(2026, 10, 1)),
];

final _demoRoms = [
  Rom(id: 'demo_fr', name: 'My FireRed', core: 'mgba_libretro', system: 'gba', ext: 'gba', bytes: 16 << 20, added: DateTime(2026, 10, 1)),
  Rom(id: 'demo_em', name: 'Emerald', core: 'mgba_libretro', system: 'gba', ext: 'gba', bytes: 16 << 20, added: DateTime(2026, 10, 1)),
  Rom(id: 'demo_cr', name: 'Crystal', core: 'mgba_libretro', system: 'gbc', ext: 'gbc', bytes: 2 << 20, added: DateTime(2026, 10, 1)),
];
