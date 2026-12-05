import 'package:fix_it/presets.dart';
import 'package:flutter_test/flutter_test.dart';

const userIni = '[Analytics]\nID = 3603951136028a5371ee3e5546e8b5fb\nEnabled = False\nPermissionAsked = True\n[General]\nISOPath0 = content://com.android.externalstorage.documents/tree/primary%3ABlackBook%2FGames%2FGameCube\nISOPaths = 2\nRecursiveISOPaths = True\nISOPath1 = content://com.android.externalstorage.documents/tree/primary%3ABlackBook%2FGames%2FWii\nWirelessMac = 00:17:ab:d3:97:68\n[Android]\nLastPlatformTab = 1\nEmulationOrientation = 0\nShowInputOverlay = False\n[DSP]\nDSPThread = True\n';

void main() {
  test('defaults merge key by key and keep everything else', () {
    const ini = '[Analytics]\nID = abc\nEnabled = True\n[General]\nISOPaths = 0\nWirelessMac = 11:22\n[Android]\nShowInputOverlay = True\nLastPlatformTab = 2\n[Core]\nCPUThread = True\n';
    final o = mergeDolphinDefaults(ini);
    for (final (s, k, v) in kDolphinDefaults) { expect(iniGet(o, s, k), v, reason: '$s/$k'); }
    expect(iniGet(o, 'Analytics', 'ID'), 'abc');
    expect(iniGet(o, 'General', 'WirelessMac'), '11:22');
    expect(iniGet(o, 'Android', 'LastPlatformTab'), '2');
    expect(iniGet(o, 'Core', 'CPUThread'), 'True');
    expect(iniGet(o, 'General', 'ISOPaths'), '0'); // folders are never written
    expect(mergeDolphinDefaults(o), o); // running it again changes nothing
    expect(iniGet(mergeDolphinDefaults(''), 'DSP', 'DSPThread'), 'True');
  });

  test('nothing device-specific or private is bundled', () {
    final keys = kDolphinDefaults.map((e) => e.$2).toSet();
    for (final bad in ['ID', 'WirelessMac', 'ISOPaths', 'ISOPath0', 'ISOPath1']) { expect(keys.contains(bad), false, reason: bad); }
    final vals = kDolphinDefaults.map((e) => e.$3).join(' ');
    for (final bad in ['3603951136', '00:17:ab', 'content://']) { expect(vals.contains(bad), false, reason: bad); }
  });

  test('game folders: only what Dolphin added itself counts', () {
    expect(dolphinMissingFolders(userIni), isEmpty);
    expect(dolphinMissingFolders('[General]\nISOPaths = 0\n'), ['GameCube', 'Wii']);
    expect(dolphinMissingFolders('[General]\nISOPaths = 1\nISOPath0 = content://com.android.externalstorage.documents/tree/primary%3ABlackBook%2FGames%2FGameCube\n'), ['Wii']);
    expect(dolphinMissingFolders(''), ['GameCube', 'Wii']);
  });
}
