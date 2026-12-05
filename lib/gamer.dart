// v2.29 Gamer profile: part of the crew profile (gamer tag, colour, favourite game, main character, pads owned),
// plus a record worked out from crew scores: wins, losses, current streak and trophies.
import 'package:flutter/material.dart';
import 'ds.dart';
import 'seasons.dart';
import 'team.dart';
import 'tournament.dart';

class GamerRecord {
  final int wins, losses, trophies;
  final String streak; // 'W3', 'L1' or ''
  const GamerRecord(this.wins, this.losses, this.streak, this.trophies);
}

GamerRecord recordOf(String id, [TeamStore? st]) {
  final s = st ?? TeamStore.i;
  final games = [for (final e in s.scores.values) if (!e.off && (e.kind == 'duel' || e.kind == 'link') && (e.member == id || e.vs == id)) e]..sort((a, b) => b.at.compareTo(a.at));
  final w = games.where((e) => e.member == id).fold<int>(0, (a, e) => a + e.value.round());
  final l = games.where((e) => e.vs == id && e.member != id).length;
  var n = 0;
  final first = games.isEmpty ? null : games.first.member == id;
  for (final e in games) { if ((e.member == id) == first) { n++; } else { break; } }
  final m = s.members[id];
  final tr = (m == null ? 0 : Seasons(s).trophiesOf(m).length) + Tourneys(s).trophiesOf(id);
  return GamerRecord(w, l, first == null ? '' : '${first ? 'W' : 'L'}$n', tr);
}

class GamerSection extends StatelessWidget {
  final Member m;
  final VoidCallback? onChallenge;
  const GamerSection(this.m, {super.key, this.onChallenge});
  @override
  Widget build(BuildContext c) {
    final s = TeamStore.i;
    final me = m.id == s.selfId;
    final r = recordOf(m.id);
    final cs = Theme.of(c).colorScheme;
    Widget stat(String v, String l) => Expanded(child: Column(children: [Text(v, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)), Text(l, style: Theme.of(c).textTheme.bodySmall)]));
    Widget line(IconData i, String l, String v) => v.isEmpty ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(top: 4), child: Row(children: [Icon(i, size: 16, color: cs.onSurfaceVariant), const SizedBox(width: Space.s), Text('$l: ', style: Theme.of(c).textTheme.bodySmall), Expanded(child: Text(v, maxLines: 1, overflow: TextOverflow.ellipsis))]));
    return Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, 0),
        child: Container(
            key: const Key('gamer_card'),
            padding: const EdgeInsets.all(Space.m),
            decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(Radii.l)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.sports_esports, size: 20),
                const SizedBox(width: Space.s),
                Expanded(child: Text(m.tag.isEmpty ? 'Gamer profile' : m.tag, key: const Key('gamer_tag'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
                if (me) TextButton(key: const Key('gamer_edit'), onPressed: () => editGamer(c), child: const Text('Edit')),
                if (!me && onChallenge != null) FilledButton.tonalIcon(key: const Key('gamer_challenge'), onPressed: onChallenge, icon: const Icon(Icons.sports_kabaddi, size: 18), label: const Text('Challenge')),
              ]),
              const SizedBox(height: Space.s),
              Row(children: [stat('${r.wins}', 'wins'), stat('${r.losses}', 'losses'), stat(r.streak.isEmpty ? '–' : r.streak, 'streak'), stat('${r.trophies}', 'trophies')]),
              line(Icons.favorite_outline, 'Favourite game', m.fav),
              line(Icons.person_outline, 'Main', m.main),
              line(Icons.gamepad_outlined, 'Pads', m.pads),
              if (me && m.tag.isEmpty && m.fav.isEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Add a gamer tag, favourite game and pads with Edit.', style: Theme.of(c).textTheme.bodySmall)),
            ])));
  }
}

const _pal = [0xFFFFB300, 0xFF4FC3F7, 0xFF66BB6A, 0xFFF06292, 0xFFBA68C8, 0xFFFF8A65, 0xFF26C6DA, 0xFFD4E157];

Future<void> editGamer(BuildContext c) async {
  final s = TeamStore.i, m = s.me;
  final tag = TextEditingController(text: m.tag), fav = TextEditingController(text: m.fav), main = TextEditingController(text: m.main), pads = TextEditingController(text: m.pads);
  var col = m.color;
  final ok = await showPanel<bool>(context: c, title: 'Gamer profile', size: PanelSize.half, builder: (d) => StatefulBuilder(builder: (d, ss) => ListView(key: const Key('gamer_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        TextField(key: const Key('gamer_tag_f'), controller: tag, maxLength: 24, decoration: const InputDecoration(labelText: 'Gamer tag')),
        Text('Avatar colour', style: Theme.of(d).textTheme.titleSmall),
        Wrap(spacing: 8, children: [for (var i = 0; i < 8; i++) GestureDetector(onTap: () => ss(() => col = i), child: CircleAvatar(radius: 14, backgroundColor: Color(_pal[i]), child: col == i ? const Icon(Icons.check, size: 16, color: Colors.black) : null))]),
        TextField(key: const Key('gamer_fav_f'), controller: fav, maxLength: 40, decoration: const InputDecoration(labelText: 'Favourite game')),
        TextField(key: const Key('gamer_main_f'), controller: main, maxLength: 40, decoration: const InputDecoration(labelText: 'Main character')),
        TextField(key: const Key('gamer_pads_f'), controller: pads, maxLength: 40, decoration: const InputDecoration(labelText: 'Pads owned', hintText: 'e.g. 8BitDo Pro 2, Xbox pad')),
        FilledButton(key: const Key('gamer_save'), onPressed: () => Navigator.pop(d, true), child: const Text('Save')),
      ])));
  if (ok == true) s.updateMe(tag: tag.text.trim(), fav: fav.text.trim(), main: main.text.trim(), pads: pads.text.trim(), color: col);
}
