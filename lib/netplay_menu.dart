// v2.33 Game night › Dolphin netplay: host one of your GameCube / Wii games, send the host code, or paste an invite.
import 'package:flutter/material.dart';
import 'dolphin_netplay.dart';
import 'ds.dart';
import 'emu_store.dart' show titleOf;
import 'ext_emu.dart';

Future<void> netplayMenu(BuildContext c) async {
  // Crew Link is only needed for the Crew Link invite; WhatsApp and paste work without it
  if (!c.mounted) return;
  final games = ExtStore.i.games.where((g) => g.app == 'dolphin').toList();
  final hosting = DolphinNetplay.i.hosting;
  await showPanel(context: c, title: 'Dolphin netplay', builder: (d) => SingleChildScrollView(key: const Key('np_menu'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text('Black Book fills in Dolphin\'s Netplay screen for you and checks both phones have the same game and Dolphin.', style: Theme.of(d).textTheme.bodySmall),
        if (hosting != null) ListTile(key: const Key('np_send_code'), contentPadding: EdgeInsets.zero, leading: const Icon(Icons.send), title: const Text('Send host code'), subtitle: Text('You\'re hosting ${titleOf(hosting.game.name)}'), onTap: () { Navigator.pop(d); sendHostCode(c); }),
        ListTile(key: const Key('np_paste'), contentPadding: EdgeInsets.zero, leading: const Icon(Icons.content_paste), title: const Text('Paste an invite'), subtitle: const Text('From WhatsApp or a message'), onTap: () { Navigator.pop(d); pasteNetplayInvite(c); }),
        const Padding(padding: EdgeInsets.only(top: Space.s), child: Text('HOST ONE OF YOUR GAMES', style: AppText.section)),
        if (games.isEmpty) Text('No GameCube or Wii games yet. Add them in Arcade.', style: Theme.of(d).textTheme.bodySmall),
        for (final g in games) ListTile(key: Key('np_game_${g.id}'), contentPadding: EdgeInsets.zero, dense: true, leading: const Icon(Icons.videogame_asset), title: Text(titleOf(g.name)), onTap: () { Navigator.pop(d); hostNetplay(c, g); }),
      ])));
}
