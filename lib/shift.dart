// Black Book Shift: patterns, calendar, exceptions and leave register. Persisted with shared_preferences.
import 'share_menu.dart' show BarAction;
import 'me.dart' show SettingsScreen;
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'main.dart';
import 'ds.dart';

part 'shift_ui.dart';
part 'shift_wizard.dart';

int hm(String s) {
  final p = s.split(':');
  return int.parse(p[0]) * 60 + int.parse(p[1]);
}

String two(int n) => n.toString().padLeft(2, '0');
DateTime du(DateTime d) => DateTime.utc(d.year, d.month, d.day);
String dkey(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';
DateTime parseKey(String k) {
  final p = k.split('-');
  return DateTime.utc(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}

const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _moLong = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
String fmtD(DateTime d) => '${_wd[d.weekday - 1]} ${d.day} ${_mo[d.month - 1]}';
String fmtDY(DateTime d) => '${fmtD(d)} ${d.year}';
String fmtH(double h) => h == h.roundToDouble() ? '${h.toInt()} h' : '${h.toStringAsFixed(1)} h';

class ShiftType {
  String id, name, start, end;
  int color;
  bool off;
  ShiftType(this.id, this.name, this.color, this.start, this.end, {this.off = false});
  bool get crosses => !off && hm(end) <= hm(start);
  Color get c => Color(color);
  String get times => off ? 'Rest day' : '$start–$end${crosses ? ' (+1)' : ''}';
  double get nominalHours => off ? 0 : ((hm(end) - hm(start) + (crosses ? 1440 : 0)) / 60);
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'color': color, 'start': start, 'end': end, 'off': off};
  factory ShiftType.fromJson(Map j) => ShiftType(j['id'], j['name'], j['color'], j['start'], j['end'], off: j['off'] ?? false);

  /// Real start/end in local time (Europe/London on the phone). A shift belongs to the date it starts.
  /// Local DateTime arithmetic makes a night across a UK clock change 11 h or 13 h.
  (DateTime, DateTime)? span(DateTime day) {
    if (off) return null;
    final s = DateTime(day.year, day.month, day.day, hm(start) ~/ 60, hm(start) % 60);
    final e = DateTime(day.year, day.month, day.day + (crosses ? 1 : 0), hm(end) ~/ 60, hm(end) % 60);
    return (s, e);
  }
}

class Block {
  String type;
  int count;
  Block(this.type, this.count);
  Map<String, dynamic> toJson() => {'t': type, 'n': count};
}

class ShiftPattern {
  String name;
  int length;
  List<ShiftType> types;
  List<Block> blocks;
  DateTime anchor; // UTC date
  int anchorDay; // 1-based cycle day on the anchor date
  ShiftPattern(this.name, this.length, this.types, this.blocks, this.anchor, this.anchorDay);
  int get total => blocks.fold(0, (a, b) => a + b.count);
  List<String> get days => [for (final b in blocks) for (var i = 0; i < b.count; i++) b.type];
  ShiftType type(String id) => types.firstWhere((t) => t.id == id, orElse: () => types.firstWhere((t) => t.off, orElse: () => types.first));
  int cycleIndex(DateTime d, {int offset = 0}) => (du(d).difference(du(anchor)).inDays + anchorDay - 1 + offset) % length;
  ShiftType on(DateTime d, {int offset = 0}) {
    final ds = days;
    if (ds.length != length || ds.isEmpty) return types.last;
    return type(ds[cycleIndex(d, offset: offset)]);
  }
  String get summary => blocks.map((b) => '${b.count} ${type(b.type).name}').join(', ');
  double get cycleHours => days.fold(0.0, (a, id) => a + type(id).nominalHours);
  Map<String, dynamic> toJson() => {'name': name, 'length': length, 'types': types.map((t) => t.toJson()).toList(), 'blocks': blocks.map((b) => b.toJson()).toList(), 'anchor': dkey(anchor), 'anchorDay': anchorDay};
  factory ShiftPattern.fromJson(Map j) => ShiftPattern(j['name'], j['length'], [for (final t in j['types']) ShiftType.fromJson(t)], [for (final b in j['blocks']) Block(b['t'], b['n'])], parseKey(j['anchor']), j['anchorDay']);
  ShiftPattern copy() => ShiftPattern.fromJson(jsonDecode(jsonEncode(toJson())));
}

List<ShiftType> defaultTypes() => [
      ShiftType('D', 'Days', 0xFFFFB300, '06:00', '18:00'),
      ShiftType('N', 'Nights', 0xFF5C6BC0, '18:00', '06:00'),
      ShiftType('E', 'Earlies', 0xFF26A69A, '06:00', '14:00'),
      ShiftType('L', 'Lates', 0xFFEF6C00, '14:00', '22:00'),
      ShiftType('O', 'Off', 0xFF3A3A3A, '00:00', '00:00', off: true),
    ];

class Preset {
  final String name, info;
  final List<(String, int)> blocks;
  const Preset(this.name, this.info, this.blocks);
  int get length => blocks.fold(0, (a, b) => a + b.$2);
}

const presets = <Preset>[
  Preset('My 28-day (3-3-3-2-3-3-3-8)', '12 h days and nights, the user\'s example', [('D', 3), ('O', 3), ('N', 3), ('O', 2), ('D', 3), ('O', 3), ('N', 3), ('O', 8)]),
  Preset('4 on 4 off – days/nights', '16-day cycle, 12 h: 4 days, 4 off, 4 nights, 4 off', [('D', 4), ('O', 4), ('N', 4), ('O', 4)]),
  Preset('4 on 4 off – days only', '8-day cycle, 12 h', [('D', 4), ('O', 4)]),
  Preset('Continental 2-2-3 (days/nights)', '28-day cycle, 12 h, every other weekend off', [('D', 2), ('O', 2), ('D', 3), ('O', 2), ('D', 2), ('O', 3), ('N', 2), ('O', 2), ('N', 3), ('O', 2), ('N', 2), ('O', 3)]),
  Preset('Panama 2-2-3 (days)', '14-day cycle, 12 h', [('D', 2), ('O', 2), ('D', 3), ('O', 2), ('D', 2), ('O', 3)]),
  Preset('DuPont', '28-day cycle, 12 h, 7 days off in a row', [('N', 4), ('O', 3), ('D', 3), ('O', 1), ('N', 3), ('O', 3), ('D', 4), ('O', 7)]),
  Preset('3×8 rotating 2-2-2-2', '8-day cycle: 2 earlies, 2 lates, 2 nights, 2 off', [('E', 2), ('L', 2), ('N', 2), ('O', 2)]),
  Preset('Earlies / Lates / Nights weekly', '21-day cycle, 8 h, Mon–Fri each week', [('E', 5), ('O', 2), ('L', 5), ('O', 2), ('N', 5), ('O', 2)]),
  Preset('5-day days (Mon–Fri)', '7-day cycle; set day 1 on a Monday', [('D', 5), ('O', 2)]),
];

ShiftPattern fromPreset(Preset p, {DateTime? anchor}) {
  final t = defaultTypes();
  if (p.name.contains('3×8') || p.name.contains('weekly')) t[1] = ShiftType('N', 'Nights', 0xFF5C6BC0, '22:00', '06:00');
  if (p.name.startsWith('5-day')) t[0] = ShiftType('D', 'Days', 0xFFFFB300, '08:00', '16:30');
  return ShiftPattern(p.name, p.length, t, [for (final b in p.blocks) Block(b.$1, b.$2)], du(anchor ?? DateTime.now()), 1);
}

class Exc {
  String kind; // overtime holiday sick swap training lieu note
  double paid, lieu, hours;
  String? type;
  bool half;
  String note;
  Exc(this.kind, {this.paid = 0, this.lieu = 0, this.hours = 0, this.type, this.half = false, this.note = ''});
  Map<String, dynamic> toJson() => {'k': kind, 'p': paid, 'l': lieu, 'h': hours, 't': type, 'half': half, 'n': note};
  factory Exc.fromJson(Map j) => Exc(j['k'], paid: (j['p'] ?? 0).toDouble(), lieu: (j['l'] ?? 0).toDouble(), hours: (j['h'] ?? 0).toDouble(), type: j['t'], half: j['half'] ?? false, note: j['n'] ?? '');
}

class Kind {
  final String label;
  final IconData icon;
  final Color color;
  const Kind(this.label, this.icon, this.color);
}

const kinds = <String, Kind>{
  'overtime': Kind('Overtime', Icons.more_time, Color(0xFFFF9800)),
  'holiday': Kind('Holiday', Icons.beach_access, Color(0xFF26C6DA)),
  'sick': Kind('Sick', Icons.sick, Color(0xFFEF5350)),
  'swap': Kind('Swap / change', Icons.swap_horiz, Color(0xFFBA68C8)),
  'training': Kind('Training', Icons.school, Color(0xFF42A5F5)),
  'lieu': Kind('Lieu taken', Icons.event_available, Color(0xFF66BB6A)),
  'note': Kind('Note', Icons.sticky_note_2, Color(0xFFBDBDBD)),
};

class Team {
  String name;
  int offset;
  List<String> members;
  Team(this.name, this.offset, this.members);
  Map<String, dynamic> toJson() => {'name': name, 'offset': offset, 'members': members};
  factory Team.fromJson(Map j) => Team(j['name'], j['offset'], List<String>.from(j['members']));
}

class Adj {
  String date, note;
  double hours;
  Adj(this.date, this.hours, this.note);
  Map<String, dynamic> toJson() => {'d': date, 'h': hours, 'n': note};
}

class ShiftStore extends ChangeNotifier {
  static final i = ShiftStore();
  ShiftPattern? pattern;
  Map<String, List<Exc>> exc = {};
  List<Adj> adj = [];
  List<Team> teams = [];
  bool showTeams = true;
  double lieuRatio = 1.0;
  double dayHours = 12;
  double allowanceDays = 25;
  int leaveMonth = 4, leaveDay = 1;
  bool loaded = false;
  static const _k = 'fixit_shift_v1';

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString(_k);
      s == null ? _seed() : _from(jsonDecode(s));
    } catch (_) {
      _seed();
    }
    loaded = true;
    notifyListeners();
  }

  Future<void> save({bool strict = false}) async {
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      if (!await p.setString(_k, jsonEncode(_to())) && strict) throw StateError('Could not save shift data');
    } catch (_) { if (strict) rethrow; }
  }

  Map<String, dynamic> toJson() => _to();
  void fromJson(Map j) { _from(j); loaded = true; notifyListeners(); }
  Map<String, dynamic> _to() => {
        'pattern': pattern?.toJson(),
        'exc': exc.map((k, v) => MapEntry(k, v.map((e) => e.toJson()).toList())),
        'adj': adj.map((a) => a.toJson()).toList(),
        'teams': teams.map((t) => t.toJson()).toList(),
        'showTeams': showTeams, 'lieuRatio': lieuRatio, 'dayHours': dayHours, 'allowance': allowanceDays, 'lm': leaveMonth, 'ld': leaveDay,
      };

  void _from(Map j) {
    pattern = j['pattern'] == null ? null : ShiftPattern.fromJson(j['pattern']);
    exc = {for (final e in (j['exc'] as Map).entries) e.key as String: [for (final x in e.value) Exc.fromJson(x)]};
    adj = [for (final a in j['adj']) Adj(a['d'], (a['h']).toDouble(), a['n'])];
    teams = [for (final t in j['teams']) Team.fromJson(t)];
    showTeams = j['showTeams'] ?? true;
    lieuRatio = (j['lieuRatio'] ?? 1.0).toDouble();
    dayHours = (j['dayHours'] ?? 12).toDouble();
    allowanceDays = (j['allowance'] ?? 25).toDouble();
    leaveMonth = j['lm'] ?? 4;
    leaveDay = j['ld'] ?? 1;
  }

  /// DEMO seed: the user's 28-day pattern, day 1 on Mon 12 Oct 2026, plus example entries.
  void _seed() {
    pattern = fromPreset(presets.first, anchor: DateTime.utc(2026, 10, 12))..name = 'My 28-day rota';
    teams = [
      Team('Team A (me)', 0, ['Engineer 1', 'Engineer 2']),
      Team('Team B', 7, ['Engineer 3', 'Engineer 4']),
      Team('Team C', 14, ['Engineer 5', 'Engineer 6']),
      Team('Team D', 21, ['Engineer 7', 'Engineer 8']),
    ];
    exc = {
      '2026-10-06': [Exc('sick', half: true, hours: 4, note: 'DEMO: dentist')],
      '2026-10-13': [Exc('training', hours: 4, note: 'DEMO: SINUMERIK course')],
      '2026-10-16': [Exc('overtime', lieu: 12, type: 'D', note: 'DEMO: cover for Team C')],
      '2026-10-19': [Exc('note', note: 'DEMO: robot cell PM due on nights')],
      '2026-10-22': [Exc('overtime', paid: 6, lieu: 6, note: 'DEMO: split 6 paid / 6 lieu')],
      '2026-10-23': [Exc('holiday')],
      '2026-11-03': [Exc('lieu', hours: 12)],
    };
    adj = [Adj('2026-04-01', 24, 'DEMO: lieu carried over')];
  }

  List<Exc> on(DateTime d) => exc[dkey(d)] ?? [];
  void add(DateTime d, Exc e) {
    (exc[dkey(d)] ??= []).add(e);
    save();
  }
  void remove(DateTime d, Exc e) {
    exc[dkey(d)]?.remove(e);
    if (exc[dkey(d)]?.isEmpty ?? false) exc.remove(dkey(d));
    save();
  }
  void clearDemo() {
    for (final k in exc.keys.toList()) {
      exc[k]!.removeWhere((e) => e.note.startsWith('DEMO'));
      if (exc[k]!.isEmpty) exc.remove(k);
    }
    exc.remove('2026-10-23');
    exc.remove('2026-11-03');
    adj.removeWhere((a) => a.note.startsWith('DEMO'));
    save();
  }

  ShiftType? effective(DateTime d, {int offset = 0}) {
    final p = pattern;
    if (p == null) return null;
    final sw = on(d).where((e) => e.kind == 'swap' && e.type != null);
    return sw.isEmpty ? p.on(d, offset: offset) : p.type(sw.last.type!);
  }

  void setColour(String typeId, int col) {
    final p = pattern;
    if (p == null) return;
    for (final t in p.types) {
      if (t.id == typeId) t.color = col;
    }
    save();
  }

  bool absent(DateTime d) => on(d).any((e) => (e.kind == 'holiday' || e.kind == 'lieu' || e.kind == 'sick') && !e.half);

  DateTime leaveYearStart(DateTime d) {
    final s = DateTime.utc(d.year, leaveMonth, leaveDay);
    return du(d).isBefore(s) ? DateTime.utc(d.year - 1, leaveMonth, leaveDay) : s;
  }
}
