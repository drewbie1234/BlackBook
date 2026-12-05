// v2.20 – Team centre data: crew members, scores and leaderboards, merged between phones with no server.
// Only crew profiles and scores are ever shared: never vault, asset, job or any other app data.
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'crewlink/link.dart' show LinkSec, LinkSession;
import 'crewsec/team2.dart';
import 'vault_crypto.dart' as vc;

const shiftChoices = ['Days', 'Nights', 'Lates', 'Earlies', 'A shift', 'B shift', 'C shift', 'D shift', 'Days/Nights 4on4off', 'Office hours', 'Other'];
const deptChoices = ['Maintenance', 'Electrical', 'Mechanical', 'Production', 'Engineering', 'Stores', 'Quality', 'Other'];
const roleChoices = ['Engineer', 'Technician', 'Apprentice', 'Team leader', 'Supervisor', 'Manager', 'Operator', 'Other'];

/// Every record carries its own id and an `updated` time (ms). Merging keeps the newer copy of each id, so
/// two phones can sync in any order, any number of times, and end up the same (conflict-safe, idempotent).
class Member {
  final String id;
  String name, dept, shift, role;
  int color;
  int updated;
  bool deleted;
  /// Demo crew made on first run: local only, never synced.
  final bool demo;
  /// v2.29 gamer profile (part of the crew profile): gamer tag, favourite game, main character, pads owned.
  String tag, fav, main, pads;
  /// v2.29 Free to play: until (ms, 0 = off), game (optional) and audience ('shift' or 'crew').
  int freeUntil;
  String freeGame, freeAud;
  /// v2.33 WhatsApp number (optional, digits with country code). Part of the crew profile, so it syncs to the crew.
  String phone;
  Member({required this.id, required this.name, this.dept = 'Maintenance', this.shift = 'Days', this.role = 'Engineer', this.color = 0, required this.updated, this.deleted = false, this.demo = false,
      this.tag = '', this.fav = '', this.main = '', this.pads = '', this.freeUntil = 0, this.freeGame = '', this.freeAud = 'crew', this.phone = ''});
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'dept': dept, 'shift': shift, 'role': role, 'c': color, 'u': updated, if (deleted) 'del': true, if (demo) 'demo': true,
        if (tag.isNotEmpty || fav.isNotEmpty || main.isNotEmpty || pads.isNotEmpty) 'g': {'t': tag, 'f': fav, 'm': main, 'p': pads},
        if (freeUntil > 0) 'f': {'u': freeUntil, 'g': freeGame, 'a': freeAud}, if (phone.isNotEmpty) 'ph': phone};
  factory Member.fromJson(Map j) {
    final g = j['g'] is Map ? j['g'] as Map : const {}, f = j['f'] is Map ? j['f'] as Map : const {};
    return Member(id: '${j['id']}', name: _clip(j['name'], 'Member'), dept: _clip(j['dept'], 'Other'), shift: _clip(j['shift'], 'Other'), role: _clip(j['role'], 'Other'),
      color: (j['c'] as num? ?? 0).toInt() % 8, updated: (j['u'] as num? ?? 0).toInt(), deleted: j['del'] == true, demo: j['demo'] == true,
      tag: _clip(g['t'], ''), fav: _clip(g['f'], ''), main: _clip(g['m'], ''), pads: _clip(g['p'], ''),
      freeUntil: (f['u'] as num? ?? 0).toInt(), freeGame: _clip(f['g'], ''), freeAud: f['a'] == 'shift' ? 'shift' : 'crew', phone: cleanPhone('${j['ph'] ?? ''}'));
  }
  bool freeAt(int now) => freeUntil > now;
  String get initials {
    final p = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (p.isEmpty) return '?';
    return (p.length == 1 ? p[0].substring(0, math.min(2, p[0].length)) : '${p.first[0]}${p.last[0]}').toUpperCase();
  }
}

/// Digits only (a leading + or 00 dropped), max 15: the wa.me form.
String cleanPhone(String v) { var d = v.replaceAll(RegExp(r'[^0-9]'), ''); if (d.startsWith('00')) d = d.substring(2); return d.length > 15 ? d.substring(0, 15) : d; }

String _clip(Object? v, String d) { final s = (v ?? '').toString().trim(); return s.isEmpty ? d : (s.length > 40 ? s.substring(0, 40) : s); }

/// Kinds of score. `lowerBetter` games rank by best (smallest) value; the rest add up.
class ScoreKind {
  final String id, label, unit;
  final bool lowerBetter, sum;
  const ScoreKind(this.id, this.label, this.unit, {this.lowerBetter = false, this.sum = true});
}
const kPoints = ScoreKind('points', 'Scoreboard points', 'pts');
const kReaction = ScoreKind('reaction', 'Reaction test', 'ms', lowerBetter: true, sum: false);
const kLink = ScoreKind('link', 'Link battle wins', 'wins');
const kDuelWins = ScoreKind('duel', 'Head-to-head wins', 'wins'); // v2.25 built-in duels
ScoreKind kindOf(String id) => id == 'points' ? kPoints : id == 'reaction' ? kReaction : id == 'link' ? kLink : id == 'duel' ? kDuelWins : ScoreKind(id, id.startsWith('game:') ? id.substring(5) : id, 'pts', sum: false);

class ScoreEntry {
  final String id, member, kind;
  final String note;  // e.g. board name or game title
  final num value;
  final int at;
  int updated;
  bool deleted;
  final bool demo;
  /// v2.28 result status: '' confirmed (or a normal score), 'unconfirmed' (logged on one phone only, still counts),
  /// 'pending' (waiting for the other phone to agree) and 'disputed' (the other phone disagreed). The last two don't count.
  String status;
  /// v2.29 the other player (for win/loss records), '' if unknown.
  final String vs;
  ScoreEntry({required this.id, required this.member, required this.kind, required this.value, required this.at, this.note = '', int? updated, this.deleted = false, this.demo = false, this.status = '', this.vs = ''}) : updated = updated ?? at;
  /// Left out of leaderboards and seasons.
  bool get off => deleted || status == 'pending' || status == 'disputed';
  Map<String, dynamic> toJson() => {'id': id, 'm': member, 'k': kind, 'v': value, 'at': at, if (note.isNotEmpty) 'n': note, 'u': updated, if (deleted) 'del': true, if (demo) 'demo': true, if (status.isNotEmpty) 'st': status, if (vs.isNotEmpty) 'vs': vs};
  factory ScoreEntry.fromJson(Map j) => ScoreEntry(id: '${j['id']}', member: '${j['m']}', kind: _clip(j['k'], 'points'), value: (j['v'] as num? ?? 0), at: (j['at'] as num? ?? 0).toInt(),
      note: (j['n'] ?? '').toString(), updated: (j['u'] as num?)?.toInt(), deleted: j['del'] == true, demo: j['demo'] == true, status: const {'unconfirmed', 'pending', 'disputed'}.contains(j['st']) ? '${j['st']}' : '', vs: _clip(j['vs'], ''));
}

/// Trackers: tea round fairness, kitty, "days since". The definition is last-writer-wins; what happens on it is a
/// list of events (union-merged), so two phones logging at the same time never lose anything.
enum TrackerType { tea, kitty, since }

class Tracker {
  final String id;
  final TrackerType type;
  String name;
  int updated;
  bool deleted;
  final bool demo;
  Tracker({required this.id, required this.type, required this.name, required this.updated, this.deleted = false, this.demo = false});
  Map<String, dynamic> toJson() => {'id': id, 'type': type.name, 'name': name, 'u': updated, if (deleted) 'del': true, if (demo) 'demo': true};
  factory Tracker.fromJson(Map j) => Tracker(id: '${j['id']}', type: TrackerType.values.firstWhere((t) => t.name == j['type'], orElse: () => TrackerType.since), name: _clip(j['name'], 'Tracker'),
      updated: (j['u'] as num? ?? 0).toInt(), deleted: j['del'] == true, demo: j['demo'] == true);
}

/// tea: [member] made a round for [value] people. kitty: [value] pence in (+) or out (−). since: a reset.
class TrackEvent {
  final String id, tracker, member, note;
  final num value;
  final int at;
  int updated;
  bool deleted;
  final bool demo;
  TrackEvent({required this.id, required this.tracker, this.member = '', this.value = 0, required this.at, this.note = '', int? updated, this.deleted = false, this.demo = false}) : updated = updated ?? at;
  Map<String, dynamic> toJson() => {'id': id, 'tr': tracker, 'm': member, 'v': value, 'at': at, if (note.isNotEmpty) 'n': note, 'u': updated, if (deleted) 'del': true, if (demo) 'demo': true};
  factory TrackEvent.fromJson(Map j) => TrackEvent(id: '${j['id']}', tracker: '${j['tr']}', member: '${j['m'] ?? ''}', value: (j['v'] as num? ?? 0), at: (j['at'] as num? ?? 0).toInt(),
      note: _clip(j['n'], ''), updated: (j['u'] as num?)?.toInt(), deleted: j['del'] == true, demo: j['demo'] == true);
}

enum Period { week, all }
enum Grouping { people, shifts, depts }

class LbRow {
  final String key, label, sub;
  final num value;
  final bool mine; // you, or your shift / department
  final int color;
  const LbRow(this.key, this.label, this.sub, this.value, this.mine, this.color);
}

DateTime weekStart(DateTime now) { final d = DateTime(now.year, now.month, now.day); return d.subtract(Duration(days: d.weekday - 1)); }

/// v2.37: where this phone can be reached right now (Team Link sets it), put in new invite QRs.
List<String> Function() inviteHints = () => const [];

class TeamStore extends ChangeNotifier {
  static final i = TeamStore();
  static const _k = 'bb_team_v220';
  String selfId = '';
  String teamName = 'My team';
  /// v2.35.1: true after Leave: you're in no team until you join or start one.
  bool noTeam = false;
  /// v2.33.3: team photo (base64 JPEG) or '' for the initials badge. From the signed team log when upgraded.
  String teamPhoto = '';
  String teamId = '';
  Uint8List key = Uint8List(0); // shared team key (from the QR): encrypts every sync
  final members = <String, Member>{};
  final scores = <String, ScoreEntry>{};
  final trackers = <String, Tracker>{};
  final events = <String, TrackEvent>{};
  /// v2.29 tournaments and their matches: raw records {id, u, ...}, newest `u` wins per id (see tournament.dart).
  final tourneys = <String, Map<String, dynamic>>{};
  final tmatches = <String, Map<String, dynamic>>{};
  /// False in tests: no SharedPreferences.
  bool persist = true;
  int lastSync = 0;
  int _seq = 0;
  static int Function() now = () => DateTime.now().millisecondsSinceEpoch;

  Member get me { if (members[selfId] == null) _init('Me'); return members[selfId]!; }
  List<Member> get active => members.values.where((m) => !m.deleted).toList()..sort((a, b) => a.id == selfId ? -1 : b.id == selfId ? 1 : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  String newId(String p) => '$p${selfId.substring(0, math.min(6, selfId.length))}${now().toRadixString(36)}${(_seq++).toRadixString(36)}';

  String get _frag => selfId.length > 1 ? selfId.substring(1, math.min(7, selfId.length)) : 'x';
  void _init(String myName) {
    selfId = 'M${base64Url.encode(vc.randomBytes(9))}';
    teamId = 'T${base64Url.encode(vc.randomBytes(6))}';
    key = vc.randomBytes(32);
    members[selfId] = Member(id: selfId, name: myName, updated: now());
  }

  Future<void> load({required String myName, bool demo = true}) async {
    try {
      final s = (await SharedPreferences.getInstance()).getString(_k);
      if (s != null) { fromJson(jsonDecode(s), restore: true); notifyListeners(); return; }
    } catch (_) {}
    _init(myName);
    if (demo) seedDemo();
    await save();
  }

  Future<void> save({bool strict = false}) async {
    if (persist) {
      try {
        if (!await (await SharedPreferences.getInstance()).setString(_k, jsonEncode(toJson()))) throw StateError('Could not save team data');
      } catch (_) { if (strict) rethrow; }
    }
    notifyListeners();
  }

  // ── v2.32 team security (see lib/crewsec/team2.dart) ──
  LinkSec? sec;
  SecretStore secrets = KeystoreSecrets();
  static const _k2 = 'bb_team2_v232';
  /// Push a changed log to linked phones (set by the Crew Link service).
  Future<void> Function()? pushLog;
  Team2? get team2 => sec?.team;
  bool get upgraded => team2?.joined ?? false;
  bool get isAdmin => team2?.amAdmin ?? false;
  /// The v2.20 crew key is still kept (old-app phones can link) until someone is removed or the key is reset.
  bool get legacyKey => key.length == 32;

  /// Load (or make, once) this phone's keys and its v2 team.
  Future<void> initSec({SecretStore? store}) async {
    if (store != null) secrets = store;
    try {
      final dev = await DeviceKeys.loadOrCreate(secrets);
      final l = LinkSec(dev, await dev.card(selfId, me.name));
      final j = await secrets.read(_k2);
      if (j != null) { final t = await Team2.fromJson(jsonDecode(j), dev); if (t.joined) l.team = t; }
      l.changed = _saveSec;
      l.adopt = _adopt;
      l.removed = _removed;
      sec = l;
      if (upgraded) { teamId = l.team!.teamId; teamName = l.team!.name; teamPhoto = l.team!.photo; }
      notifyListeners();
    } catch (e) { debugPrint('team keys: $e'); }
  }
  Future<void> _saveSec() async {
    final t = sec?.team;
    if (t != null && t.joined) { teamName = t.name; teamPhoto = t.photo; if (t.hasRevocations && !_legacyDropped) { _legacyDropped = true; key = Uint8List(0); } }
    if (sec != null) { try { await secrets.write(_k2, t == null ? null : jsonEncode(t.toJson())); } catch (e) { debugPrint('team keys: $e'); } }
    await save();
  }
  bool _legacyDropped = false;
  Future<void> saveSecPublic() => _saveSec();

  /// v2.33.3: Edit team (admin only). On an upgraded team the change is a signed team entry, so it reaches every
  /// phone the next time they link over Crew Link. Returns false if this phone can't change it.
  Future<bool> editTeam({String? name, String? photo}) async {
    if (!canManage) return false;
    final t = sec?.team;
    if (upgraded && t != null) {
      if (name != null && name.trim().isNotEmpty && name.trim() != t.name) await t.rename(name.trim());
      if (photo != null && photo != t.photo) await t.setPhoto(photo);
      teamName = t.name; teamPhoto = t.photo;
      await _saveSec();
    } else {
      if (name != null && name.trim().isNotEmpty) teamName = name.trim();
      if (photo != null) teamPhoto = photo;
      await save();
    }
    notifyListeners();
    return true;
  }
  /// Names of the admins (for "ask X to change it").
  List<String> get adminNames => [for (final m in sec?.team?.members.values ?? const <Mem>[]) if (m.admin) m.card.name.isEmpty ? 'an admin' : m.card.name];
  /// Refresh my card (name changes) without changing keys.
  Future<void> _card() async { final s = sec; if (s == null) return; final l = LinkSec(s.dev, await s.dev.card(selfId, me.name))..team = s.team..joining = s.joining..changed = s.changed..adopt = s.adopt..removed = s.removed; sec = l; }

  /// One tap: move this crew to the v2.32 team format, with this phone as admin. Same crew id, so phones still
  /// on the old format link as before and are moved over automatically the next time they link with this one.
  Future<void> upgrade() async {
    final s = sec; if (s == null) throw 'Keys aren\'t ready yet';
    if (upgraded) return;
    await _card();
    sec!.team = await Team2.create(teamId, teamName, s.dev, sec!.card);
    await _saveSec();
  }

  /// A new team with only me in it (v2 format).
  Future<void> createTeam(String name) async {
    final s = sec; if (s == null) throw 'Keys aren\'t ready yet';
    leaveLocal();
    teamName = name.trim().isEmpty ? 'My team' : name.trim();
    noTeam = false;
    key = Uint8List(0);
    await _card();
    sec!.team = await Team2.create(teamId, teamName, s.dev, sec!.card);
    await _saveSec();
  }

  /// Admin: a one-time invite QR (no team key in it), good for 15 minutes.
  Future<String> newInvite() async { final t = team2; if (t == null) throw 'Upgrade the team first'; final c = await t.newInvite(hints: inviteHints()); await _saveSec(); return c; }

  /// Scanned a v2 invite: link with the admin's phone to finish joining.
  void startJoin(String code) {
    final inv = Invite.parse(code);
    if (inv.expired()) throw 'That invite has run out. Ask for a new one';
    if (inv.adminDev == sec?.dev.id) throw 'That\'s your own invite';
    sec!.joining = inv;
    notifyListeners();
  }
  Invite? get joining => sec?.joining;
  void cancelJoin() { sec?.joining = null; notifyListeners(); }

  /// The link brought a team: an approved join, or my old crew was upgraded by its admin.
  Future<bool> _adopt(Team2 t, LinkSession s) async {
    final joiningNew = sec?.joining != null && t.teamId != teamId;
    if (joiningNew) {
      // A new team's first sync must not forward the previous team's contacts or history.
      _clearTeamData();
      key = Uint8List(0);
      _legacyDropped = false;
    }
    teamId = t.teamId; teamName = t.name; noTeam = false;
    return true;
  }
  Future<void> _removed() async { leaveLocal(); sec?.team = null; await _saveSec(); }

  /// Crew id the link uses for discovery (the invite's team while joining).
  String get linkCrewId => sec?.joining?.teamId ?? teamId;
  Uint8List get linkKey => sec?.joining != null ? Uint8List(0) : key;


  Map<String, dynamic> toJson() => {'self': selfId, 'team': teamId, 'name': teamName, 'photo': teamPhoto, 'key': base64.encode(key), 'last': lastSync, if (noTeam) 'none': true, ..._data()};
  Map<String, dynamic> _data() => {'members': [for (final m in members.values) m.toJson()], 'scores': [for (final s in scores.values) s.toJson()],
      'trackers': [for (final t in trackers.values) t.toJson()], 'events': [for (final e in events.values) e.toJson()], 'tourneys': tourneys.values.toList(), 'tmatches': tmatches.values.toList()};

  /// What goes to other phones: crew profiles, scores, trackers. Never demo data, never anything else in the app.
  Map<String, dynamic> shareable() => {
        'members': [for (final m in members.values) if (!m.demo) m.toJson()],
        'scores': [for (final s in scores.values) if (!s.demo && !(members[s.member]?.demo ?? false)) s.toJson()],
        'trackers': [for (final t in trackers.values) if (!t.demo) t.toJson()],
        'events': [for (final e in events.values) if (!e.demo && !(trackers[e.tracker]?.demo ?? false)) e.toJson()],
        'tourneys': [for (final t in tourneys.values) if (t['demo'] != true) t],
        'tmatches': [for (final m in tmatches.values) if (tourneys[m['t']]?['demo'] != true) m],
      };

  void fromJson(Map j, {bool restore = false}) {
    if (restore) {
      selfId = j['self'] ?? ''; teamId = j['team'] ?? ''; teamName = j['name'] ?? 'My team'; teamPhoto = j['photo'] ?? ''; lastSync = j['last'] ?? 0; noTeam = j['none'] == true;
      key = base64.decode(j['key'] ?? ''); members.clear(); scores.clear(); trackers.clear(); events.clear(); tourneys.clear(); tmatches.clear();
    }
    merge(j);
    if (!members.containsKey(selfId) || selfId.isEmpty) _init('Me');
  }

  /// Merge another phone's (or a backup's) members and scores. Newer `updated` wins per id. Returns changes.
  int merge(Map j) {
    var n = 0;
    for (final r in (j['members'] as List? ?? [])) {
      final m = Member.fromJson(r);
      final old = members[m.id];
      if (old == null || m.updated > old.updated) { members[m.id] = m; n++; }
    }
    for (final r in (j['scores'] as List? ?? [])) {
      final s = ScoreEntry.fromJson(r);
      final old = scores[s.id];
      if (old == null || s.updated > old.updated) { scores[s.id] = s; n++; }
    }
    for (final r in (j['trackers'] as List? ?? [])) {
      final t = Tracker.fromJson(r);
      final old = trackers[t.id];
      if (old == null || t.updated > old.updated) { trackers[t.id] = t; n++; }
    }
    for (final r in (j['events'] as List? ?? [])) {
      final e = TrackEvent.fromJson(r);
      final old = events[e.id];
      if (old == null || e.updated > old.updated) { events[e.id] = e; n++; }
    }
    for (final (key, into) in [('tourneys', tourneys), ('tmatches', tmatches)]) {
      for (final r in (j[key] as List? ?? [])) {
        if (r is! Map || r['id'] == null) continue;
        final id = '${r['id']}';
        final old = into[id];
        if (old == null || ((r['u'] as num?) ?? 0) > ((old['u'] as num?) ?? 0)) { into[id] = Map<String, dynamic>.from(r); n++; }
      }
    }
    return n;
  }

  // ── edits ──
  void updateMe({String? name, String? dept, String? shift, String? role, int? color, String? tag, String? fav, String? main, String? pads, int? freeUntil, String? freeGame, String? freeAud, String? phone}) {
    final m = me;
    if (phone != null) m.phone = cleanPhone(phone);
    if (name != null) m.name = name; if (dept != null) m.dept = dept; if (shift != null) m.shift = shift; if (role != null) m.role = role; if (color != null) m.color = color;
    if (tag != null) m.tag = tag; if (fav != null) m.fav = fav; if (main != null) m.main = main; if (pads != null) m.pads = pads;
    if (freeUntil != null) m.freeUntil = freeUntil; if (freeGame != null) m.freeGame = freeGame; if (freeAud != null) m.freeAud = freeAud;
    m.updated = now(); m.deleted = false;
    save();
  }

  Member addMember(String name, {String dept = 'Maintenance', String shift = 'Days', String role = 'Engineer'}) {
    final m = Member(id: newId('M'), name: name, dept: dept, shift: shift, role: role, color: members.length % 8, updated: now());
    members[m.id] = m; save(); return m;
  }

  void editMember(Member m) { m.updated = now(); save(); }

  /// Removal travels to other phones as a tombstone (with its time), so it isn't undone by the next sync.
  void removeMember(String id) {
    if (id == selfId) return;
    _removeV2(id);
    final m = members[id]; if (m == null) return;
    m.deleted = true; m.updated = now();
    for (final s in scores.values.where((s) => s.member == id)) { s.deleted = true; s.updated = now(); }
    save();
  }

  /// Leave the team: forget everyone else and their scores, start a fresh team (new key).
  /// Leave the crew: forget everyone else, their scores and shared trackers; new crew id and key, so old
  /// codes stop working for this phone.
  void leave() => leaveTeam();
  /// Leave: in a v2 team a signed leave entry goes to any linked teammates first (an admin then makes a new key).
  Future<void> leaveTeam() async {
    final t = team2;
    if (t != null && t.joined) { try { await t.leave(); await _saveSec(); await pushLog?.call(); } catch (_) {} }
    sec?.team = null; sec?.joining = null;
    leaveLocal();
    // v2.35.1: you're in NO team now (was: a new one-person team). The Crew page offers Join a team / Start a team.
    noTeam = true;
    teamName = 'No team';
    save();
    await _saveSec();
  }

  /// v2.33 Team › Start a new team: leaves the current team if anyone else is in it, then names and resets your
  /// own one-person team (new id and key, you're the admin). The caller shows an invite next.
  Future<void> startNewTeam(String name) async {
    if (active.length > 1 || (team2?.members.length ?? 1) > 1) await leaveTeam();
    await createTeam(name);
  }
  bool get solo => active.length <= 1;
  bool get inTeam => !noTeam;
  /// Admins control the team name and settings. A team that isn't upgraded yet has no admins: anyone may.
  bool get canManage => !upgraded || isAdmin;
  /// v2: an admin removing someone signs it and makes a new team key for everyone left.
  Future<void> _removeV2(String memberId) async {
    final t = team2;
    if (t == null || !t.amAdmin) return;
    for (final m in [...t.members.values]) {
      if (m.card.mid == memberId && m.card.dev != t.me.id) { try { await t.remove(m.card.dev); } catch (_) {} }
    }
    await _saveSec();
    await pushLog?.call();
  }
  void leaveLocal() {
    _clearTeamData();
    teamName = 'My team';
    _newKey();
    save();
  }
  void _clearTeamData() {
    final mine = me;
    members..clear()..[selfId] = (mine..updated = now());
    scores.removeWhere((_, s) => s.member != selfId);
    trackers.clear(); events.clear(); tourneys.clear(); tmatches.clear();
    teamPhoto = '';
  }

  /// Rotate the crew key (e.g. a phone was lost). Everyone keeps their lists; each teammate scans the new code once.
  void resetKey() {
    final t = team2;
    if (t != null && t.joined) {
      // v2: a new team key sealed to every member (no rescans); the old v2.20 crew key is dropped
      if (t.amAdmin) { key = Uint8List(0); _legacyDropped = true; t.rotate().then((_) => _saveSec()).then((_) => pushLog?.call()); }
      return;
    }
    _newKey(keepId: false); save();
  }
  void _newKey({bool keepId = false}) { if (!keepId) teamId = 'T${base64Url.encode(vc.randomBytes(6))}'; key = vc.randomBytes(32); keyChanged = now(); }
  int keyChanged = 0;


  void addScore(String member, String kind, num value, {String note = '', int? at, String status = '', String vs = ''}) {
    final t = at ?? now();
    final s = ScoreEntry(id: newId('S'), member: member, kind: kind, value: value, at: t, note: note, status: status, vs: vs);
    scores[s.id] = s;
    save();
  }

  /// v2.28 agreed results: both phones write the same id, so the entry merges into one. A later status wins.
  ScoreEntry putResult(String id, String member, String kind, {required String note, required String status, int? at, String vs = '', num value = 1}) {
    final old = scores[id];
    final e = ScoreEntry(id: id, member: member, kind: kind, value: value, at: old?.at ?? at ?? now(), note: note, status: status, updated: math.max(now(), (old?.updated ?? 0) + 1), vs: vs.isEmpty ? (old?.vs ?? '') : vs);
    scores[id] = e;
    save();
    return e;
  }

  /// Crew scoreboard hook: points go to the crew members the board's players are *linked* to (by member id,
  /// chosen in the board's player picker). Unlinked players score on the board only.
  void creditBoard(String board, Map<String, String> links, List<String> players, int delta) {
    var hit = false;
    for (final p in players) {
      final m = members[links[p] ?? ''];
      if (m == null || m.deleted) continue;
      final id = newId('S');
      scores[id] = ScoreEntry(id: id, member: m.id, kind: 'points', value: delta, at: now(), note: board);
      hit = true;
    }
    if (hit) save();
  }

  /// Name match, offered only as a suggestion in the picker.
  Member? suggest(String player) {
    final n = player.trim().toLowerCase();
    if (n.isEmpty) return null;
    return active.where((m) => m.name.toLowerCase() == n).firstOrNull ?? active.where((m) => m.name.toLowerCase().split(' ').first == n.split(' ').first).firstOrNull;
  }

  Set<String> get kinds => {'points', 'reaction', for (final s in scores.values) if (!s.off) s.kind};

  // ── leaderboards ──
  List<LbRow> board(String kindId, Period p, Grouping g, {DateTime? at}) {
    final k = kindOf(kindId);
    final from = p == Period.week ? weekStart(at ?? DateTime.fromMillisecondsSinceEpoch(now())).millisecondsSinceEpoch : 0;
    final live = {for (final m in active) m.id: m};
    final per = <String, num>{};
    for (final s in scores.values) {
      if (s.off || s.kind != kindId || s.at < from || !live.containsKey(s.member)) continue;
      final cur = per[s.member];
      per[s.member] = cur == null ? s.value : k.sum ? cur + s.value : (k.lowerBetter ? math.min(cur, s.value) : math.max(cur, s.value));
    }
    final rows = <LbRow>[];
    if (g == Grouping.people) {
      for (final e in per.entries) {
        final m = live[e.key]!;
        rows.add(LbRow(m.id, m.name, '', e.value, m.id == selfId, m.color));
      }
    } else {
      final grp = <String, List<num>>{};
      final cnt = <String, int>{};
      for (final e in per.entries) {
        final m = live[e.key]!;
        final key = g == Grouping.shifts ? m.shift : m.dept;
        (grp[key] ??= []).add(e.value);
        cnt[key] = (cnt[key] ?? 0) + 1;
      }
      final mineKey = g == Grouping.shifts ? me.shift : me.dept;
      for (final e in grp.entries) {
        final v = k.sum ? e.value.fold<num>(0, (a, b) => a + b) : (k.lowerBetter ? e.value.reduce(math.min) : e.value.reduce(math.max));
        rows.add(LbRow(e.key, e.key, '${cnt[e.key]} ${cnt[e.key] == 1 ? 'person' : 'people'}${e.key == mineKey ? (g == Grouping.shifts ? ' · your shift' : ' · your department') : ''}', v, e.key == mineKey, e.key.hashCode % 8));
      }
    }
    rows.sort((a, b) => k.lowerBetter ? a.value.compareTo(b.value) : b.value.compareTo(a.value));
    return rows;
  }

  num? bestOf(String member, String kindId) {
    final k = kindOf(kindId);
    final v = [for (final s in scores.values) if (!s.off && s.member == member && s.kind == kindId) s.value];
    if (v.isEmpty) return null;
    return k.sum ? v.fold<num>(0, (a, b) => a + b) : (k.lowerBetter ? v.reduce(math.min) : v.reduce(math.max));
  }

  // ── connect & sync payloads ──
  /// QR / code card: my profile + the team key. Crew contact/config only.
  String inviteCode() => 'BBTEAM1:${base64Url.encode(utf8.encode(jsonEncode({'t': teamId, 'n': teamName, 'k': base64.encode(key), 'm': me.toJson()})))}';

  /// Scan result → (team name, member). Throws a plain message for anything else.
  ({String team, String teamId, Uint8List key, Member member}) parseInvite(String code) {
    final c = code.trim();
    if (!c.startsWith('BBTEAM1:')) throw 'That isn\'t a Black Book team code';
    final j = jsonDecode(utf8.decode(base64Url.decode(c.substring(8)))) as Map;
    final k = base64.decode(j['k'] ?? '');
    if (k.length != 32) throw 'That team code is damaged';
    return (team: _clip(j['n'], 'Team'), teamId: '${j['t']}', key: Uint8List.fromList(k), member: Member.fromJson(j['m'] ?? {}));
  }

  /// Join the scanner's team (adopt its key) and add the person who showed the code.
  void acceptInvite(String code, {bool join = true}) {
    final inv = parseInvite(code);
    if (join && inv.teamId != teamId) {
      _clearTeamData();
      teamId = inv.teamId; key = inv.key; teamName = inv.team; noTeam = false;
      sec?.team = null; sec?.joining = null; _legacyDropped = false;
      _saveSec();
    }
    if (inv.member.id != selfId) merge({'members': [inv.member.toJson()]});
    save();
  }

  /// Apply what another phone sent (via the Crew Link 'sync' channel). My own profile is only edited here.
  int applyRemote(Map j) {
    final mine = me.toJson();
    final n = merge(j);
    members[selfId] = Member.fromJson(mine);
    lastSync = now();
    save();
    return n;
  }

  // ── trackers ──
  Tracker addTracker(TrackerType t, String name) { final x = Tracker(id: newId('K'), type: t, name: name, updated: now()); trackers[x.id] = x; save(); return x; }
  void removeTracker(String id) { final t = trackers[id]; if (t == null) return; t..deleted = true..updated = now(); save(); }
  void track(String tracker, {String member = '', num value = 0, String note = ''}) { final e = TrackEvent(id: newId('E'), tracker: tracker, member: member, value: value, at: now(), note: note); events[e.id] = e; save(); }
  void undo(TrackEvent e) { e..deleted = true..updated = now(); save(); }
  List<Tracker> get activeTrackers => trackers.values.where((t) => !t.deleted).toList()..sort((a, b) => a.name.compareTo(b.name));
  List<TrackEvent> eventsOf(String t) => events.values.where((e) => e.tracker == t && !e.deleted).toList()..sort((a, b) => b.at.compareTo(a.at));
  /// Tea round: rounds made per member (active members only, zero included). Fewest = next up.
  Map<String, int> teaCounts(String t) { final m = {for (final x in active) x.id: 0}; for (final e in eventsOf(t)) { if (m.containsKey(e.member)) m[e.member] = m[e.member]! + 1; } return m; }
  String? teaNext(String t) { final c = teaCounts(t); if (c.isEmpty) return null; final l = c.entries.toList()..sort((a, b) => a.value != b.value ? a.value.compareTo(b.value) : (members[a.key]!.name).compareTo(members[b.key]!.name)); return l.first.key; }
  num kitty(String t) => eventsOf(t).fold<num>(0, (a, e) => a + e.value);
  int? daysSince(String t, {DateTime? at}) { final l = eventsOf(t); if (l.isEmpty) return null; final d = DateTime.fromMillisecondsSinceEpoch(l.first.at); final n = at ?? DateTime.fromMillisecondsSinceEpoch(now()); return DateTime(n.year, n.month, n.day).difference(DateTime(d.year, d.month, d.day)).inDays; }

  void _put(ScoreEntry e) => scores[e.id] = e;

  void seedDemo() {
    final t = now();
    const day = 86400000;
    final people = [
      ('Alex Reed', 'Electrical', 'Nights', 'Engineer'), ('Jordan Cole', 'Maintenance', 'Days', 'Team leader'), ('Morgan Blake', 'Mechanical', 'Days', 'Technician'),
      ('Riley Nash', 'Maintenance', 'Nights', 'Engineer'), ('Casey Quinn', 'Production', 'Lates', 'Supervisor'), ('Taylor Brooks', 'Electrical', 'Days', 'Apprentice'),
    ];
    final ids = <String>[];
    for (final (i, p) in people.indexed) {
      final m = Member(id: 'Mdemo$i', name: p.$1, dept: p.$2, shift: p.$3, role: p.$4, color: (i + 1) % 8, updated: t - day * 10, demo: true);
      members[m.id] = m; ids.add(m.id);
    }
    final rnd = math.Random(7);
    var n = 0;
    for (final id in [...ids, selfId]) {
      for (var k = 0; k < 6; k++) {
        final ws = weekStart(DateTime.fromMillisecondsSinceEpoch(t)).millisecondsSinceEpoch;
        final at = k < 2 ? math.max(ws, t - rnd.nextInt(t - ws + 1)) : t - rnd.nextInt(20) * day; // v2.21: two goes this week each, so every shift shows on 'this week'
        _put(ScoreEntry(id: 'Sd$_frag${n++}', member: id, kind: 'points', value: 1 + rnd.nextInt(6), at: at, note: k.isEven ? 'Pool league' : 'Quiz Friday', demo: true));
      }
      _put(ScoreEntry(id: 'Sd$_frag${n++}', member: id, kind: 'reaction', value: 190 + rnd.nextInt(140), at: t - rnd.nextInt(12) * day, demo: true));
    }
    // v2.27: last month's season, so the trophy cabinet has something to show on first run.
    final last = DateTime(DateTime.fromMillisecondsSinceEpoch(t).year, DateTime.fromMillisecondsSinceEpoch(t).month - 1, 10, 12).millisecondsSinceEpoch;
    for (final (k, id) in [ids[3], ids[0], selfId, ids[1], ids[3], ids[0], selfId, ids[3], ids[2]].indexed) {
      _put(ScoreEntry(id: 'Sd$_frag${n++}', member: id, kind: k.isEven ? 'points' : 'duel', value: k.isEven ? 4 + k : 1, at: last + k * day, note: k.isEven ? 'Pool league' : 'Duels', demo: true));
    }
    _put(ScoreEntry(id: 'Sd$_frag${n++}', member: ids[0], kind: 'game:Block puzzle', value: 48200, at: t - day * 2, note: 'Arcade', demo: true));
    _put(ScoreEntry(id: 'Sd$_frag${n++}', member: ids[2], kind: 'game:Block puzzle', value: 51900, at: t - day * 5, note: 'Arcade', demo: true));
    final tea = Tracker(id: 'Kdemo_tea', type: TrackerType.tea, name: 'Tea round', updated: t - day * 10, demo: true);
    final kit = Tracker(id: 'Kdemo_kitty', type: TrackerType.kitty, name: 'Brew kitty', updated: t - day * 10, demo: true);
    final since = Tracker(id: 'Kdemo_since', type: TrackerType.since, name: 'Days since a tripped breaker', updated: t - day * 10, demo: true);
    for (final k in [tea, kit, since]) { trackers[k.id] = k; }
    var e = 0;
    void ev(String tr, String m, num v, int ago, [String note = '']) { final x = TrackEvent(id: 'Ed$_frag${e++}', tracker: tr, member: m, value: v, at: t - ago, note: note, demo: true); events[x.id] = x; }
    for (final (k, m) in [ids[1], ids[1], ids[3], selfId, ids[1], ids[0], ids[3], ids[2]].indexed) { ev(tea.id, m, 4, day * k + 3600000 * k); }
    ev(kit.id, ids[1], 1000, day * 9, 'Jordan put in'); ev(kit.id, selfId, 500, day * 6, 'Me'); ev(kit.id, '', -640, day * 2, 'Milk and biscuits');
    ev(since.id, '', 0, day * 12, 'Line 3 main breaker');
  }
}

