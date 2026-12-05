// v2.19 – Libretro core registry. The Arcade is a generic libretro host: a core is a native lib<id>.so
// (android/app/src/main/jniLibs/<abi>/) plus one EmuCore entry below. See docs/emulation.md.

/// libretro joypad ids (RETRO_DEVICE_ID_JOYPAD_*). Input masks are 1 << id.
abstract final class Pad {
  static const b = 0, y = 1, select = 2, start = 3, up = 4, down = 5, left = 6, right = 7, a = 8, x = 9, l = 10, r = 11, l2 = 12, r2 = 13, l3 = 14, r3 = 15;
}

/// One on-screen face button.
class PadKey {
  final String label;
  final int id;
  /// Position inside the face-button cluster, 0..1 from top-left.
  final double dx, dy;
  const PadKey(this.label, this.id, this.dx, this.dy);
}

/// Per-system on-screen layout: d-pad always; face buttons, shoulders and Start/Select as listed.
class ControlLayout {
  final List<PadKey> face;
  final List<PadKey> shoulders; // left-to-right, drawn at the top corners
  final List<PadKey> middle;    // Select / Start / Mode
  /// v2.23: an on-screen analogue stick (left stick) for DualShock games.
  final bool stick;
  const ControlLayout({required this.face, this.shoulders = const [], this.middle = const [], this.stick = false});
}

const gbaLayout = ControlLayout(
  face: [PadKey('B', Pad.b, 0.0, 0.5), PadKey('A', Pad.a, 0.55, 0.05)],
  shoulders: [PadKey('L', Pad.l, 0, 0), PadKey('R', Pad.r, 1, 0)],
  middle: [PadKey('SELECT', Pad.select, 0, 0), PadKey('START', Pad.start, 1, 0)],
);
const gbLayout = ControlLayout(
  face: [PadKey('B', Pad.b, 0.0, 0.5), PadKey('A', Pad.a, 0.55, 0.05)],
  middle: [PadKey('SELECT', Pad.select, 0, 0), PadKey('START', Pad.start, 1, 0)],
);
/// SNES (bsnes, v2.22): diamond of four.
const snesLayout = ControlLayout(
  face: [PadKey('X', Pad.x, 0.32, 0.0), PadKey('Y', Pad.y, 0.0, 0.32), PadKey('A', Pad.a, 0.64, 0.32), PadKey('B', Pad.b, 0.32, 0.64)],
  shoulders: [PadKey('L', Pad.l, 0, 0), PadKey('R', Pad.r, 1, 0)],
  middle: [PadKey('SELECT', Pad.select, 0, 0), PadKey('START', Pad.start, 1, 0)],
);

/// Mega Drive / Genesis (clownmdemu, v2.22). The core maps A/B/C to libretro Y/B/A and X/Y/Z to L/X/R; Mode is Select.
const mdLayout = ControlLayout(
  face: [PadKey('A', Pad.y, 0.0, 0.55), PadKey('B', Pad.b, 0.35, 0.45), PadKey('C', Pad.a, 0.70, 0.35),
         PadKey('X', Pad.l, 0.0, 0.2), PadKey('Y', Pad.x, 0.35, 0.1), PadKey('Z', Pad.r, 0.70, 0.0)],
  middle: [PadKey('MODE', Pad.select, 0, 0), PadKey('START', Pad.start, 1, 0)],
);

/// PlayStation DualShock (PCSX ReARMed, v2.23): libretro B = Cross, A = Circle, Y = Square, X = Triangle.
const psxLayout = ControlLayout(
  face: [PadKey('△', Pad.x, 0.32, 0.0), PadKey('□', Pad.y, 0.0, 0.32), PadKey('○', Pad.a, 0.64, 0.32), PadKey('✕', Pad.b, 0.32, 0.64)],
  shoulders: [PadKey('L2', Pad.l2, 0, 0), PadKey('L1', Pad.l, 0, 0), PadKey('R1', Pad.r, 0, 0), PadKey('R2', Pad.r2, 0, 0)],
  middle: [PadKey('SELECT', Pad.select, 0, 0), PadKey('START', Pad.start, 1, 0)],
  stick: true,
);

/// A BIOS the user can import for a core (never bundled or downloaded). Files go in the core's system folder.
class BiosSpec {
  final String system;
  final List<String> knownNames;   // what the core looks for first
  final int size;                  // bytes, for a sanity check
  final bool required;             // false: the core has a built-in replacement (HLE)
  const BiosSpec(this.system, this.knownNames, this.size, {this.required = false});
}

enum SaveType { battery, states }

/// A game system shown in the library. One core can run several systems (mGBA: GBA, GB, GBC).
class EmuSystem {
  final String id, name, short;
  final List<String> extensions; // lower case, no dot
  final ControlLayout layout;
  final double aspect;           // display aspect if the core doesn't say
  final int color;
  const EmuSystem(this.id, this.name, this.short, this.extensions, this.layout, this.aspect, this.color);
}

class EmuCore {
  final String id;           // native lib name without 'lib' / '.so', e.g. mgba_libretro
  final String name, version, licence, licenceUrl, sourceUrl, notice;
  final List<EmuSystem> systems;
  final Set<SaveType> saves;
  /// Options set before a game loads (key → value); the user can change the rest in the core options panel.
  final Map<String, String> defaults;
  /// Options always set and hidden from the options panel (bsnes power-on randomness off, so netplay starts identical).
  final Map<String, String> fixed;
  /// v2.23: optional user-owned BIOS and the libretro controller type for ports 1–2 (1 = plain joypad).
  final BiosSpec? bios;
  final int portDevice;
  /// Whether this core has a link-cable/netplay path the host can route later (see rh_set_link_transport).
  final bool linkCapable;
  /// Two players over Crew Link with frame-input netplay (v2.22): every joypad core with save states.
  final bool netplay;
  /// How many controllers the core reads on one phone.
  final int players;
  const EmuCore({this.bios, this.portDevice = 1, this.fixed = const {}, this.netplay = false, this.players = 1, required this.id, required this.name, required this.version, required this.licence, required this.licenceUrl, required this.sourceUrl,
      required this.notice, required this.systems, this.saves = const {SaveType.battery, SaveType.states}, this.defaults = const {}, this.linkCapable = false});
  Set<String> get extensions => {for (final s in systems) ...s.extensions};
}

const sysGba = EmuSystem('gba', 'Game Boy Advance', 'GBA', ['gba'], gbaLayout, 3 / 2, 0xFF7E57C2);
const sysGbc = EmuSystem('gbc', 'Game Boy Color', 'GBC', ['gbc'], gbLayout, 10 / 9, 0xFF26A69A);
const sysGb = EmuSystem('gb', 'Game Boy', 'GB', ['gb'], gbLayout, 10 / 9, 0xFF9CCC65);

const mgbaCore = EmuCore(
  id: 'mgba_libretro',
  name: 'mGBA',
  version: '0.11-dev (libretro)',
  licence: 'Mozilla Public License 2.0',
  licenceUrl: 'https://www.mozilla.org/MPL/2.0/',
  sourceUrl: 'https://github.com/mgba-emu/mgba',
  notice: 'mGBA © 2013–2026 Jeffrey Pfau and contributors. Used as a libretro core under the Mozilla Public License 2.0, with the Black Book link-cable extension added (source in tool/mgba_link). '
      'Its source code is available at github.com/mgba-emu/mgba. libretro.h © RetroArch team, MIT licence. '
      'mGBA uses its built-in BIOS replacement; no Nintendo BIOS or games are included.',
  systems: [sysGba, sysGbc, sysGb],
  defaults: {'mgba_skip_bios': 'ON', 'mgba_solar_sensor_level': '0'},
  linkCapable: true,
);

const sysSnes = EmuSystem('snes', 'Super Nintendo', 'SNES', ['sfc', 'smc'], snesLayout, 8 / 7, 0xFF5C6BC0);
const sysMd = EmuSystem('md', 'Mega Drive / Genesis', 'MD', ['md', 'gen', 'smd'], mdLayout, 10 / 7, 0xFFEF5350);

const bsnesCore = EmuCore(
  id: 'bsnes_libretro',
  name: 'bsnes',
  version: '115 (libretro)',
  licence: 'GNU General Public License v3',
  licenceUrl: 'https://www.gnu.org/licenses/gpl-3.0.html',
  sourceUrl: 'https://github.com/libretro/bsnes-libretro',
  notice: 'bsnes © 2004–2020 byuu (Near) and contributors, libretro port by the libretro team. GNU GPL v3 (libco/nall: ISC; SameBoy parts: MIT). '
      'Black Book changes one line so netplay starts the same on both phones; the patch is in tool/bsnes_netplay/ and the source is at github.com/libretro/bsnes-libretro. '
      'No Nintendo BIOS, firmware or games are included.',
  systems: [sysSnes],
  fixed: {'bsnes_entropy': 'None', 'bsnes_run_ahead_frames': 'OFF'},
  netplay: true,
  players: 2,
);

const clownCore = EmuCore(
  id: 'clownmdemu_libretro',
  name: 'clownmdemu',
  version: '1.x (libretro)',
  licence: 'GNU Affero General Public License v3',
  licenceUrl: 'https://www.gnu.org/licenses/agpl-3.0.html',
  sourceUrl: 'https://github.com/Clownacy/clownmdemu-libretro',
  notice: 'clownmdemu © Clownacy and contributors. GNU AGPL v3 (clowncd: 0BSD), used unmodified; source at github.com/Clownacy/clownmdemu-libretro. '
      'No Sega BIOS, firmware or games are included.',
  systems: [sysMd],
  netplay: true,
  players: 2,
);

const sysPsx = EmuSystem('psx', 'PlayStation', 'PS1', ['cue', 'bin', 'img', 'iso', 'chd', 'pbp', 'm3u', 'ecm', 'mdf', 'ccd', 'cbn', 'exe'], psxLayout, 4 / 3, 0xFF78909C);

const pcsxCore = EmuCore(
  id: 'pcsx_rearmed_libretro',
  name: 'PCSX ReARMed',
  version: 'r25 (libretro)',
  licence: 'GNU General Public License v2',
  licenceUrl: 'https://www.gnu.org/licenses/old-licenses/gpl-2.0.html',
  sourceUrl: 'https://github.com/libretro/pcsx_rearmed',
  notice: 'PCSX ReARMed © PCSX team, notaz and contributors. GNU GPL v2, used unmodified; source at github.com/libretro/pcsx_rearmed (see tool/pcsx_rearmed). '
      'Includes lightrec / GNU lightning (LGPL), libchdr (BSD). No Sony BIOS or games are included: it uses its built-in BIOS replacement '
      'unless you import your own BIOS file.',
  systems: [sysPsx],
  fixed: {'pcsx_rearmed_drc_thread': 'disabled', 'pcsx_rearmed_gpu_thread_rendering': 'disabled', 'pcsx_rearmed_spu_thread': 'disabled'},
  bios: BiosSpec('psx', ['scph5501.bin', 'scph1001.bin', 'scph7001.bin', 'scph5500.bin', 'scph5502.bin', 'scph101.bin'], 512 * 1024),
  portDevice: 0x205, // RETRO_DEVICE_ANALOG subclass 1: DualShock
  netplay: true,
  players: 2,
);

/// The registry. To add a core: drop `lib<id>.so` into jniLibs and add an entry here.
const kCores = <EmuCore>[mgbaCore, bsnesCore, clownCore, pcsxCore];

EmuCore? coreById(String id) => kCores.where((c) => c.id == id).firstOrNull;

String extOf(String name) {
  final i = name.lastIndexOf('.');
  return i < 0 ? '' : name.substring(i + 1).toLowerCase();
}

/// Auto-detect by file extension: first core + system that claims it.
(EmuCore, EmuSystem)? detect(String fileName, {List<EmuCore> cores = kCores}) {
  final e = extOf(fileName);
  for (final c in cores) {
    for (final s in c.systems) {
      if (s.extensions.contains(e)) return (c, s);
    }
  }
  return null;
}

EmuSystem? systemById(String id) {
  for (final c in kCores) {
    for (final s in c.systems) {
      if (s.id == id) return s;
    }
  }
  return null;
}

EmuCore? coreForSystem(String id) {
  for (final c in kCores) {
    if (c.systems.any((s) => s.id == id)) return c;
  }
  return null;
}

/// Systems two phones can play together over frame-input netplay.
List<EmuSystem> get netplaySystems => [for (final c in kCores) if (c.netplay) ...c.systems];

Set<String> get allExtensions => {for (final c in kCores) ...c.extensions};

/// Map a key-press mask from on-screen buttons and pads into one libretro mask.
int maskOf(Iterable<int> ids) => ids.fold(0, (m, id) => m | (1 << id));
