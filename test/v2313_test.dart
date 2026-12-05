import 'package:flutter_test/flutter_test.dart';
import 'package:fix_it/ext_emu.dart';

void main() {
  // Android's Uri.encode keeps  _-!.~'()*  and encodes ',' and spaces, as Dart's encodeComponent does.
  const mk = 'content://com.android.externalstorage.documents/tree/primary%3ABlackBook/document/primary%3ABlackBook%2FGames%2FGameCube%2FMario%20Kart%20Double%20Dash!!%20(Europe)%2C%20En.nkit.iso';
  test("'!!', '()' and ',' are encoded as Android (and Dolphin's folder scan) encode them", () {
    expect(dolphinTreeUri(mk), 'content://com.android.externalstorage.documents/tree/primary%3ABlackBook%2FGames%2FGameCube/document/primary%3ABlackBook%2FGames%2FGameCube%2FMario%20Kart%20Double%20Dash!!%20(Europe)%2C%20En.nkit.iso');
  });
  test('File path is the plain, unencoded path', () {
    expect(dolphinLaunchArgs('path', mk), ('path', '/storage/emulated/0/BlackBook/Games/GameCube/Mario Kart Double Dash!! (Europe), En.nkit.iso'));
  });
  test('ES-DE method and the launch log', () {
    expect(dolphinLaunchArgs('esde', mk).$1, 'esde');
    expect(kDolphinMethods.keys, ['auto', 'esde', 'saf', 'path', 'open']);
    LaunchLog.add('org.dolphinemu.dolphinemu', 'dolphin', 'ok', 'action=android.intent.action.MAIN\nextra AutoStartFile=x');
    expect(LaunchLog.text, contains('AutoStartFile=x'));
    expect(LaunchLog.text, contains('mode=dolphin result=ok'));
  });
}
