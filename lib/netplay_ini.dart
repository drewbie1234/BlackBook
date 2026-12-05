// v2.33 Dolphin netplay settings, written into the user's own Dolphin.ini (Config/Dolphin.ini, through the folder
// the user connected) so Dolphin's Netplay screen is already filled in. Only [NetPlay] keys are touched, plus a
// read of [Core] CPUThread (Dual Core) for the pre-flight check. Never the analytics ID, MAC or paths.
// Key names from Dolphin Source/Core/Core/Config/NetplaySettings.cpp.
import 'dart:convert';
import 'presets.dart' show iniSet, iniGet;

const kNpSection = 'NetPlay';

class NetplaySetup {
  final String nick;
  /// 'direct' (same Wi-Fi / hotspot, IP and port) or 'traversal' (over the internet, a host code).
  final String traversal;
  final int port, buffer;
  final bool syncSaves, syncCodes;
  /// 'fixeddelay' (Dolphin's default), 'hostinputauthority' or 'golf'.
  final String mode;
  const NetplaySetup({required this.nick, this.traversal = 'direct', this.port = 2626, this.buffer = 5, this.syncSaves = true, this.syncCodes = true, this.mode = 'fixeddelay'});
}

String _b(bool v) => v ? 'True' : 'False';
String _nick(String n) { final s = n.replaceAll(RegExp(r'[\r\n=\[\]]'), '').trim(); return s.isEmpty ? 'Player' : (s.length > 30 ? s.substring(0, 30) : s); }

/// Host: nickname, mode, buffer, sync saves / codes, traversal choice and host port.
String netplayHostIni(String ini, NetplaySetup s) {
  var t = ini;
  for (final (k, v) in [('Nickname', _nick(s.nick)), ('NetworkMode', s.mode), ('BufferSize', '${s.buffer.clamp(0, 64)}'), ('SyncSaves', _b(s.syncSaves)), ('SyncCodes', _b(s.syncCodes)),
      ('TraversalChoice', s.traversal == 'traversal' ? 'traversal' : 'direct'), ('HostPort', '${s.port}')]) { t = iniSet(t, kNpSection, k, v); }
  return t;
}

/// Guest: nickname, traversal choice, and either Address + ConnectPort (direct) or HostCode (traversal).
String netplayGuestIni(String ini, String nick, {String? address, int port = 2626, String? hostCode}) {
  var t = iniSet(ini, kNpSection, 'Nickname', _nick(nick));
  if (hostCode != null && hostCode.isNotEmpty) {
    t = iniSet(t, kNpSection, 'TraversalChoice', 'traversal');
    t = iniSet(t, kNpSection, 'HostCode', hostCode.replaceAll(RegExp(r'[^0-9A-Za-z]'), ''));
  } else {
    t = iniSet(t, kNpSection, 'TraversalChoice', 'direct');
    t = iniSet(t, kNpSection, 'Address', (address ?? '').replaceAll(RegExp(r'[^0-9A-Za-z.:-]'), ''));
    t = iniSet(t, kNpSection, 'ConnectPort', '$port');
  }
  return t;
}

/// Dual Core ([Core] CPUThread) is on unless set False. It often desyncs netplay, so both phones should turn it off.
bool dualCoreOn(String ini) => (iniGet(ini, 'Core', 'CPUThread') ?? 'True').toLowerCase() != 'false';

/// A netplay invite as text (WhatsApp or paste): `BBNP1:` then base64 JSON. No address unless direct mode.
class NetplayCode {
  final String game, sha, ver, address, hostCode;
  final int port;
  const NetplayCode({required this.game, required this.sha, required this.ver, this.address = '', this.port = 2626, this.hostCode = ''});
  String encode() => 'BBNP1:${base64Url.encode(utf8.encode(jsonEncode({'g': game, 'h': sha, 'v': ver, if (address.isNotEmpty) 'a': address, 'p': port, if (hostCode.isNotEmpty) 'c': hostCode})))}';
  static NetplayCode? parse(String s) {
    final m = RegExp(r'BBNP1:([A-Za-z0-9_=-]+)').firstMatch(s);
    if (m == null) return null;
    try {
      final j = jsonDecode(utf8.decode(base64Url.decode(m.group(1)!))) as Map;
      return NetplayCode(game: '${j['g'] ?? ''}', sha: '${j['h'] ?? ''}', ver: '${j['v'] ?? ''}', address: '${j['a'] ?? ''}', port: (j['p'] as num? ?? 2626).toInt(), hostCode: '${j['c'] ?? ''}');
    } catch (_) { return null; }
  }
  /// The WhatsApp message: plain words first, the code for Black Book at the end.
  String message() => 'Netplay: $game on Dolphin $ver. ${hostCode.isNotEmpty ? 'Host code $hostCode.' : 'Same Wi-Fi: $address port $port.'} '
      'In Black Book: Team › Game night › Paste an invite, or copy this whole message.\n${encode()}';
}

/// Pre-flight: plain problems between my phone and theirs (empty = good to go).
List<String> preflight({required String? mySha, required String theirSha, required String? myVer, required String theirVer, required bool myDualCore, bool? theirDualCore}) => [
  if (mySha == null) 'You don\'t have this exact game (its fingerprint doesn\'t match). Add your own copy first.'
  else if (mySha != theirSha) 'Your copy of the game is different (fingerprints don\'t match), so netplay will go out of step.',
  if (myVer != null && theirVer.isNotEmpty && myVer != theirVer) 'Different Dolphin versions ($myVer and $theirVer). Update both to the same one.',
  if (myDualCore || theirDualCore == true) 'Dual Core is on${theirDualCore == true && !myDualCore ? ' on their phone' : myDualCore && theirDualCore == true ? ' on both phones' : ' on your phone'}. Turn it off in Dolphin › Settings › Config › General for smoother netplay.',
];
