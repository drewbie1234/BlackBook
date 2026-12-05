import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fix_it/game_folders.dart';
import 'package:fix_it/ext_emu.dart';
import 'package:fix_it/emu_store.dart';

void main() {
  const base = 'content://com.android.externalstorage.documents/tree/primary%3ABlackBook/document/primary%3ABlackBook%2FGames%2FGameCube%2F';
  const bad = '${base}Mario%20Kart%20-%20Double%20Dash!!%20(USA).nkit.iso%20(1)';
  const good = '${base}Mario%20Kart%20-%20Double%20Dash!!%20(USA).nkit.iso';

  test('a clash suffix after the extension is recognised and removed', () {
    expect(unsuffixedName('Mario Kart - Double Dash!! (USA).nkit.iso (1)'), 'Mario Kart - Double Dash!! (USA).nkit.iso');
    expect(unsuffixedName('Game.rvz (12)'), 'Game.rvz');
    expect(unsuffixedName('Mario Kart - Double Dash!! (USA).nkit.iso'), isNull); // "(USA)" is part of the name
    expect(unsuffixedName('Game (Disc 1).iso'), isNull);
    expect(cleanGameName('Game.iso (2)'), 'Game.iso');
  });
  test('a new clash suffix goes before the whole extension', () {
    expect(suffixedName('Mario Kart (USA).nkit.iso', 1), 'Mario Kart (USA) (1).nkit.iso');
    expect(suffixedName('Game.rvz', 2), 'Game (2).rvz');
    expect(suffixedName('README', 1), 'README (1)');
    expect(unsuffixedName(suffixedName('Game.iso', 1)), isNull);
  });
  test('the real file name from a document link', () {
    expect(nameOfDoc(good), 'Mario Kart - Double Dash!! (USA).nkit.iso');
    expect(nameOfDoc(bad), 'Mario Kart - Double Dash!! (USA).nkit.iso (1)');
  });
  test('the one-time repair re-points stale entries and runs once', () async {
    SharedPreferences.setMockInitialValues({});
    ExtStore.i.persist = false;
    EmuStore.i.roms.clear();
    ExtStore.i.games..clear()..add(ExtGame(id: 'mk', app: 'dolphin', name: 'Mario Kart - Double Dash!! (USA).nkit.iso (1)', uri: bad, size: 491 * 1048576));
    final g = GameFolders.i..tree = 'content://com.android.externalstorage.documents/tree/primary%3ABlackBook';
    final moved = await g.repairOnce(force: true, hook: () async => [], resolveHook: (u, s) async => u == bad ? good : u);
    expect(moved, isEmpty);
    expect(ExtStore.i.games.single.uri, good);
    expect(ExtStore.i.games.single.name, 'Mario Kart - Double Dash!! (USA).nkit.iso');
    // files renamed on disk are re-pointed from the native list
    ExtStore.i.games[0] = ExtStore.i.games[0].copyWith(uri: bad);
    await g.repairOnce(force: true, hook: () async => [{'old': bad, 'new': good, 'name': 'x'}], resolveHook: (u, s) async => null);
    expect(ExtStore.i.games.single.uri, good);
    // without force it only runs once
    ExtStore.i.games[0] = ExtStore.i.games[0].copyWith(uri: bad);
    await g.repairOnce(hook: () async => [{'old': bad, 'new': good}]);
    expect(ExtStore.i.games.single.uri, bad);
  });
}
