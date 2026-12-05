import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/ext_emu.dart';

void main() {
  const ours = 'content://com.android.externalstorage.documents/tree/primary%3ABlackBook/document/primary%3ABlackBook%2FGames%2FGameCube%2FMy%20Game.rvz';
  test('re-roots a Black Book link under the GameCube folder tree Dolphin was given', () {
    expect(dolphinTreeUri(ours), 'content://com.android.externalstorage.documents/tree/primary%3ABlackBook%2FGames%2FGameCube/document/primary%3ABlackBook%2FGames%2FGameCube%2FMy%20Game.rvz');
  });
  test('multi-disc folders and Wii keep the console folder as the tree', () {
    const wii = 'content://com.android.externalstorage.documents/tree/primary%3ABlackBook/document/primary%3ABlackBook%2FGames%2FWii%2FGame%2Fdisc1.iso';
    expect(dolphinTreeUri(wii), startsWith('content://com.android.externalstorage.documents/tree/primary%3ABlackBook%2FGames%2FWii/document/'));
  });
  test('other folders use the file\'s own folder; other providers are left alone', () {
    const dl = 'content://com.android.externalstorage.documents/document/primary%3ADownload%2Fx.iso';
    expect(dolphinTreeUri(dl), 'content://com.android.externalstorage.documents/tree/primary%3ADownload/document/primary%3ADownload%2Fx.iso');
    expect(dolphinTreeUri('content://com.android.providers.downloads.documents/document/12'), isNull);
  });
  test('launch methods', () {
    expect(dolphinLaunchArgs('auto', ours).$1, 'esde');
    expect(dolphinLaunchArgs('saf', ours).$2, dolphinTreeUri(ours));
    expect(dolphinLaunchArgs('path', ours), ('path', '/storage/emulated/0/BlackBook/Games/GameCube/My Game.rvz'));
    expect(dolphinLaunchArgs('open', ours).$1, 'open');
    expect(kDolphinMethods.keys, contains('saf'));
  });
}
