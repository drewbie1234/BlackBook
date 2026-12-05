// v2.39.3: choose what to restore. Every row of the Import screen's Contents card is a tick box (Machines, Groups, Jobs, Steps,
// Photos, Videos, Voice notes, Parts, Procedures, Documents, Vault, Projects, Shift, Settings, Arcade games / saves / states, Safety,
// Crew, Team, Profile, Inbox). Everything starts ticked. Only ticked categories are restored; with everything ticked the restore is
// exactly what it was before (a Full backup replaces the whole phone). With a partial selection a Full backup replaces just the ticked
// categories and leaves the rest of the phone alone, and a section / group share is merged in (never a replace).
//
// Dependencies: Steps go with their jobs and Machines go with their groups (ticking one ticks the other, unticking the parent
// unticks the child, with a short note). Photos, videos and voice notes belong to what holds them (steps, parts, machines, procedures,
// vault); with none of those ticked there is nothing to attach them to, so they are skipped and the row says so.
import 'dart:convert';

import 'package:flutter/material.dart';

import 'ds.dart';
import 'selection.dart' show SelectTick, selectedTint;
import 'share_bundle.dart';
import 'storage_scan.dart' show fmtBytes;

class RestoreCat {
  final String id, label;
  final int count;
  final String detail, tail;
  final IconData icon;
  const RestoreCat(
    this.id,
    this.label,
    this.count,
    this.icon, {
    this.detail = '',
    this.tail = '',
  });
}

const _mediaOwners = {
  'photos': ['steps', 'parts', 'machines', 'sops', 'vault'],
  'videos': ['steps', 'machines', 'sops', 'vault'],
  'voice': ['steps', 'sops', 'vault'],
};

/// The categories a bundle holds, in screen order. Empty ones are left out.
List<RestoreCat> restoreCatsOf(Bundle b) {
  final p = previewOf(b);
  int n(String k) => p.counts[k] ?? 0;
  final out = <RestoreCat>[];
  void add(
    String id,
    String label,
    int count,
    IconData icon, {
    String detail = '',
    String tail = '',
    bool force = false,
  }) {
    if (count > 0 || force) {
      out.add(RestoreCat(id, label, count, icon, detail: detail, tail: tail));
    }
  }

  add('machines', 'Machines', b.assetsJ.length, Icons.precision_manufacturing);
  add('groups', 'Groups', b.groups.length, Icons.folder);
  add('jobs', 'Jobs', b.jobs.length, Icons.build);
  add('steps', 'Steps', n('steps'), Icons.format_list_numbered);
  add('photos', 'Photos', n('photos'), Icons.photo);
  add('videos', 'Videos', n('videos'), Icons.videocam);
  add('voice', 'Voice notes', n('voice notes'), Icons.mic);
  add('parts', 'Parts', b.parts.length, Icons.inventory_2);
  add('sops', 'Procedures (become jobs)', b.sops.length, Icons.auto_stories);
  add('docs', 'Documents', b.docs.length, Icons.picture_as_pdf);
  final sealed = b.json['vaultSealed'];
  add(
    'vault',
    'Vault',
    sealed is Map ? ((sealed['count'] as num?)?.toInt() ?? 1) : b.vault.length,
    Icons.lock,
    detail: sealed is Map ? 'Asks for the vault passcode' : 'logins',
    tail: sealed is Map
        ? '${(sealed['count'] as num?)?.toInt() ?? 0} login${sealed['count'] == 1 ? '' : 's'} (locked)'
        : '',
  );
  final proj = b.json['projects'];
  add('projects', 'Projects', proj is List ? proj.length : 0, Icons.list_alt);
  add(
    'shift',
    'Shift pattern & leave',
    b.json['shift'] is Map ? 1 : 0,
    Icons.calendar_month,
  );
  final st = b.json['settings'];
  add('settings', 'Settings', st is Map ? st.length : 0, Icons.settings);
  final a = b.json['arcade'];
  if (a is Map) {
    final files = [
      for (final f in (a['files'] as List? ?? const []))
        if (f is Map) f,
    ];
    final old = [
      for (final s in (a['saves'] as List? ?? const []))
        if (s is Map) s,
    ];
    final roms = [
      for (final r in (a['roms'] as List? ?? const []))
        if (r is Map && r['of'] == null) r,
    ];
    int c(String r) => files.where((f) => f['role'] == r).length;
    final games = files.isNotEmpty ? roms.length : roms.length;
    final saves = files.isNotEmpty
        ? c('save') + c('extra')
        : old.where((s) => '${s['kind']}' == 'sav').length;
    final states = files.isNotEmpty
        ? c('state')
        : old.where((s) => '${s['kind']}'.startsWith('st')).length;
    final bytes = files
        .where((f) => f['role'] == 'rom')
        .fold<int>(0, (x, f) => x + ((f['size'] as num?)?.toInt() ?? 0));
    add(
      'arcade_games',
      'Arcade games',
      games,
      Icons.sports_esports,
      detail: bytes > 0
          ? fmtBytes(bytes)
          : files.isEmpty
          ? 'game list only (game files are not in this file)'
          : '',
    );
    add('arcade_saves', 'Arcade saves', saves, Icons.save);
    add(
      'arcade_states',
      'Arcade save states',
      states,
      Icons.history_toggle_off,
    );
  }
  add(
    'safety',
    'Safety library',
    b.json['safetyLib'] is Map ? 1 : 0,
    Icons.health_and_safety,
  );
  add('crew', 'Crew boards', b.json['crew'] is Map ? 1 : 0, Icons.groups);
  add('team', 'Team', b.json['team'] is Map ? 1 : 0, Icons.diversity_3);
  add(
    'profile',
    'Profile name',
    b.json['profile'] is Map ? 1 : 0,
    Icons.person,
  );
  final inbox =
      ((b.json['inbox'] as List?)?.length ?? 0) +
      ((b.json['inboxGroups'] as List?)?.length ?? 0);
  add('inbox', 'Inbox', inbox, Icons.inbox);
  return out;
}

/// What is ticked, with the dependency rules.
class RestorePick extends ChangeNotifier {
  final Bundle bundle;
  final List<RestoreCat> cats;
  final Set<String> chosen;

  /// A short plain note about the last automatic change (shown under the list).
  String note = '';
  RestorePick(this.bundle, {List<RestoreCat>? cats})
    : cats = cats ?? restoreCatsOf(bundle),
      chosen = {} {
    chosen.addAll([for (final c in this.cats) c.id]);
  }
  Set<String> get ids => {for (final c in cats) c.id};
  bool has(String id) => ids.contains(id);
  bool on(String id) => chosen.contains(id);
  String label(String id) => cats.firstWhere((c) => c.id == id).label;

  bool _mediaHasOwner(String m, Set<String> s) =>
      _mediaOwners[m]!.any((o) => has(o) && s.contains(o));

  /// Photos / videos / voice notes ticked with nothing to hold them: skipped.
  bool orphan(String id) =>
      _mediaOwners.containsKey(id) &&
      has(id) &&
      on(id) &&
      !_mediaHasOwner(id, chosen);

  /// What will really be restored: the ticked categories without orphaned media.
  Set<String> get effective => {
    for (final id in chosen)
      if (!orphan(id)) id,
  };
  int get count => effective.length;
  int get total => cats.length;
  bool get isAll => effective.length == cats.length;
  bool get isNone => effective.isEmpty;

  void toggle(String id) {
    note = '';
    if (chosen.contains(id)) {
      chosen.remove(id);
      if (id == 'jobs' && chosen.remove('steps')) {
        note = 'Steps go with their jobs, so Steps is unticked too.';
      }
      if (id == 'groups' && chosen.remove('machines')) {
        note = 'Machines go with their groups, so Machines is unticked too.';
      }
    } else {
      chosen.add(id);
      if (id == 'steps' && has('jobs') && chosen.add('jobs')) {
        note = 'Steps go with their jobs, so Jobs is ticked too.';
      }
      if (id == 'machines' && has('groups') && chosen.add('groups')) {
        note = 'Machines go with their groups, so Groups is ticked too.';
      }
    }
    if (_mediaOwners.containsKey(id) &&
        chosen.contains(id) &&
        !_mediaHasOwner(id, chosen)) {
      note =
          '${label(id)} are restored with the steps, parts or machines they belong to. Tick one of those too.';
    }
    notifyListeners();
  }

  void setAll(bool v) {
    note = '';
    chosen
      ..clear()
      ..addAll(v ? ids : const <String>{});
    notifyListeners();
  }

  /// Short names of what is restored, for the confirm text.
  String get names => [
    for (final c in cats)
      if (effective.contains(c.id)) c.label,
  ].join(', ');

  /// The bundle to import: the original when everything is ticked, else a copy holding just the ticked categories.
  Bundle get result => isAll ? bundle : restrictBundle(bundle, effective);
}

dynamic _copy(dynamic o) => jsonDecode(jsonEncode(o));

/// A copy of [b] (same attachments, same file) holding only the categories in [cats]; [Bundle.only] is set so a Full restore
/// replaces just those on the phone. Removing a category removes the attachments only it referenced, so they are never copied.
Bundle restrictBundle(Bundle b, Set<String> cats) {
  final j = Map<String, dynamic>.from(_copy(b.json) as Map);
  bool on(String c) => cats.contains(c);
  final keepPhotos = on('photos'),
      keepVideos = on('videos'),
      keepVoice = on('voice');
  List content(List? l) => [
    for (final c in l ?? const [])
      if (c is Map &&
          !((c['k'] == 'photo' || c['k'] == 'group') && !keepPhotos) &&
          !(c['k'] == 'video' && !keepVideos) &&
          !(c['k'] == 'voice' && !keepVoice))
        c,
  ];
  List<dynamic> photos(List? l) => keepPhotos ? [...?l] : [];

  // machines and groups
  if (!on('machines')) {
    j['assets'] = [];
  } else {
    for (final a in j['assets'] as List? ?? const []) {
      a as Map;
      if (!keepPhotos) a['photo'] = null;
      final h = a['hub'];
      if (h is Map) {
        h['photos'] = photos(h['photos'] as List?);
        if (h['info'] is List) h['info'] = content(h['info'] as List);
      }
    }
  }
  if (!on('groups')) {
    j['groups'] = [];
    j.remove('assetGroup');
  }
  // jobs and steps
  if (!on('jobs')) {
    j['jobs'] = [];
  } else {
    for (final x in j['jobs'] as List? ?? const []) {
      x as Map;
      if (x['info'] is List) x['info'] = content(x['info'] as List);
      if (!on('steps')) {
        x['steps'] = [];
        continue;
      }
      for (final s in x['steps'] as List? ?? const []) {
        s as Map;
        s['photos'] = photos(s['photos'] as List?);
        if (!keepVideos) s['clips'] = [];
        if (!keepVoice) s['audio'] = [];
        if (s['info'] is List) s['info'] = content(s['info'] as List);
      }
    }
  }
  if (!on('parts')) {
    j['parts'] = [];
  } else {
    for (final x in j['parts'] as List? ?? const []) {
      x as Map;
      x['photos'] = photos(x['photos'] as List?);
      if (x['info'] is List) x['info'] = content(x['info'] as List);
    }
  }
  if (!on('sops')) {
    j['sops'] = {};
    j['sopInfo'] = {};
    j['sopLinks'] = {};
  } else if (j['sopInfo'] is Map) {
    for (final e in (j['sopInfo'] as Map).entries.toList()) {
      (j['sopInfo'] as Map)[e.key] = content(e.value as List?);
    }
  }
  if (!on('docs')) j['docs'] = [];
  if (!on('vault')) {
    j['vault'] = [];
    j.remove('vaultSealed');
  } else {
    for (final e in j['vault'] as List? ?? const []) {
      (e as Map)['content'] = content(e['content'] as List?);
    }
  }
  if (!on('projects')) j.remove('projects');
  if (!on('shift')) j.remove('shift');
  if (!on('settings')) j.remove('settings');
  if (!on('safety')) j.remove('safetyLib');
  if (!on('crew')) j.remove('crew');
  if (!on('team')) j.remove('team');
  if (!on('profile')) j.remove('profile');
  if (!on('inbox')) {
    j.remove('inbox');
    j.remove('inboxGroups');
  }
  // Arcade: games (records, game files, options, cue sheets), saves (battery saves and other per-game files), save states
  final a = j['arcade'];
  if (a is Map) {
    final games = on('arcade_games'),
        saves = on('arcade_saves'),
        states = on('arcade_states');
    if (!games && !saves && !states) {
      j.remove('arcade');
    } else {
      bool roleOk(String r) => r == 'rom'
          ? games
          : r == 'state'
          ? states
          : saves;
      final files = [
        for (final f in (a['files'] as List? ?? const []))
          if (f is Map && roleOk('${f['role']}')) f,
      ];
      final oldSaves = [
        for (final s in (a['saves'] as List? ?? const []))
          if (s is Map && ('${s['kind']}'.startsWith('st') ? states : saves)) s,
      ];
      final used = {
        for (final f in files)
          if (f['rom'] != null) '${f['rom']}',
        for (final s in oldSaves) '${s['rom']}',
      };
      a['files'] = files;
      if (a.containsKey('saves')) a['saves'] = oldSaves;
      a['roms'] = [
        for (final r in (a['roms'] as List? ?? const []))
          if (r is Map &&
              (games ||
                  used.contains('${r['id']}') ||
                  ((r['discs'] as List?) ?? const []).any(
                    (d) => used.contains('$d'),
                  )))
            r,
      ];
      if (!games) {
        a.remove('options');
        a['cues'] = {};
      }
      if (a['summary'] is Map) a.remove('summary');
    }
  }
  final out = Bundle(j, b.media, b.stats, b.items, b.refs)
    ..hasMediaFn = b.hasMediaFn
    ..readMediaFn = b.readMediaFn
    ..extractMediaFn = b.extractMediaFn
    ..stageMediaFn = b.stageMediaFn
    ..closeFn = b.closeFn
    ..vaultKey = b.vaultKey
    ..packedMediaBytes = b.packedMediaBytes
    ..packedMediaCount = b.packedMediaCount
    ..only = {...cats, if (cats.any((c) => c.startsWith('arcade_'))) 'arcade'};
  return out;
}

/// The Contents card as tick boxes: a header with the count and Select all / none, one row per category, and the note.
class RestorePicker extends StatelessWidget {
  final RestorePick pick;
  final Color color;
  const RestorePicker({super.key, required this.pick, required this.color});

  @override
  Widget build(BuildContext c) {
    final tt = Theme.of(c).textTheme;
    return ListenableBuilder(
      listenable: pick,
      builder: (c, _) => Column(
        key: const Key('restore_picker'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, 0),
            child: Text(
              pick.isNone
                  ? 'Nothing ticked'
                  : pick.isAll
                  ? 'Everything ticked · ${pick.total} of ${pick.total}'
                  : '${pick.count} of ${pick.total} ticked',
              key: const Key('restore_count'),
              style: tt.titleSmall,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.s),
            child: Wrap(
              children: [
                TextButton(
                  key: const Key('restore_all'),
                  onPressed: pick.chosen.length == pick.total
                      ? null
                      : () => pick.setAll(true),
                  child: const Text('Select all'),
                ),
                TextButton(
                  key: const Key('restore_none'),
                  onPressed: pick.chosen.isEmpty
                      ? null
                      : () => pick.setAll(false),
                  child: const Text('Select none'),
                ),
              ],
            ),
          ),
          for (final cat in pick.cats) _row(c, cat, tt),
          if (pick.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, 0),
              child: Text(
                pick.note,
                key: const Key('restore_note'),
                style: tt.bodySmall,
              ),
            ),
          const SizedBox(height: Space.s),
        ],
      ),
    );
  }

  Widget _row(BuildContext c, RestoreCat cat, TextTheme tt) {
    final on = pick.on(cat.id), orphan = pick.orphan(cat.id);
    final sub = orphan
        ? 'Skipped: nothing ticked to attach them to'
        : cat.detail;
    return InkWell(
      key: Key('cat_${cat.id}'),
      onTap: () => pick.toggle(cat.id),
      child: Container(
        color: on && !orphan ? selectedTint(c) : null,
        padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: 6),
        child: Row(
          children: [
            SelectTick(on && !orphan),
            Icon(cat.icon, color: color, size: 20),
            const SizedBox(width: Space.s),
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    cat.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: tt.bodyMedium,
                  ),
                  if (sub.isNotEmpty)
                    Text(
                      sub,
                      key: Key('cat_sub_${cat.id}'),
                      style: tt.bodySmall,
                    ),
                ],
              ),
            ),
            const SizedBox(width: Space.s),
            Flexible(
              flex: cat.tail.isNotEmpty ? 2 : 1,
              child: Text(
                cat.tail.isNotEmpty
                    ? cat.tail
                    : cat.id == 'shift' ||
                          (cat.count == 1 &&
                              const {
                                'settings',
                                'safety',
                                'crew',
                                'team',
                                'profile',
                              }.contains(cat.id))
                    ? ''
                    : '${cat.count}',
                key: cat.id == 'vault' && cat.tail.isNotEmpty
                    ? const Key('import_vault_sealed')
                    : null,
                textAlign: TextAlign.end,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: cat.tail.isNotEmpty ? 14 : 16,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
