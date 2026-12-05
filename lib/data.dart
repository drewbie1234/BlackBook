import 'dart:convert';
import 'safety.dart';
import 'parts.dart' show PartRec;
import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'add_content.dart' show ContentItem;
import 'photo_io.dart' if (dart.library.js_interop) 'photo_io_web.dart';

// DEMO data only – synthetic placeholders, nothing ships with the app.
class Asset {
  final String id;
  String name, make, control, area, rs, model, serial;
  /// v2.9.1: the visible asset ID / tag (e.g. 'DEMO-C3G1'). Editable and clearable; [id] stays the internal key for links.
  String tag;
  final Map<String, String> custom;
  Photo? photo;
  Asset(this.id, this.name, this.make, this.control, this.area, this.rs, {this.model = '', this.serial = '', String? tag, Map<String, String>? custom, this.photo}) : tag = tag ?? id, custom = custom ?? {};
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'make': make, 'control': control, 'area': area, 'rs': rs, 'model': model, 'serial': serial, 'tag': tag, 'custom': custom};
  void apply(Map m) {
    name = m['name'] ?? name; make = m['make'] ?? make; control = m['control'] ?? control; area = m['area'] ?? area; rs = m['rs'] ?? rs;
    model = m['model'] ?? model; serial = m['serial'] ?? serial; tag = m['tag'] ?? tag;
    if (m['custom'] is Map) custom..clear()..addAll(Map<String, String>.from(m['custom']));
  }
}

/// SOP title -> linked asset ids (multi-select on the SOP).
final sopLinks = <String, Set<String>>{
  'Replace EDM ceramic guide': {'DEMO-A002', 'DEMO-E2', 'DEMO-E3'},
  'Grinding wheel change': {'DEMO-A101', 'DEMO-A102'},
};

// DEMO equipment: seven areas at the top level. Area = the group the asset starts in.
final assets = <Asset>[..._cell1, ..._cell('2', 3, 3, 2), ..._cell('3', 3, 3, 2, robot: 'DEMO-A003'), ..._cell('4', 3, 3, 2, robot: 'C4R1'), ..._grind, ..._edm, ..._laser];

const _sin = 'SINUMERIK 840D sl', _mc = 'MCOSMOS (example)', _s7 = 'SIMATIC S7-1200';
final _cell1 = <Asset>[
  Asset('DEMO-A101', 'CNC grinder #1', 'Demo', _sin, 'Cell 1', '123-4567'),
  Asset('DEMO-A102', 'CNC grinder #2', 'Demo', _sin, 'Cell 1', '123-4567'),
  Asset('DEMO-A103', 'CMM #1', 'Mitutoyo', _mc, 'Cell 1', '112-1314'),
  Asset('DEMO-A104', 'CMM #2', 'Mitutoyo', _mc, 'Cell 1', '112-1314'),
  Asset('DEMO-A105', 'Wash station #1', 'Generic (DEMO)', _s7, 'Cell 1', '135-7911'),
  Asset('DEMO-A106', 'Wash station #2', 'Generic (DEMO)', _s7, 'Cell 1', '135-7911'),
  Asset('DEMO-A107', 'Cell robot', 'FANUC', 'R-30iB Plus', 'Cell 1', '246-8101'),
];
List<Asset> _cell(String n, int g, int m, int w, {String? robot}) => [
      for (var i = 1; i <= g; i++) Asset('DEMO-C${n}G$i', 'CNC grinder #$i', 'Demo', _sin, 'Cell $n', ''),
      for (var i = 1; i <= m; i++) Asset(n == '2' && i == 1 ? 'DEMO-A005' : 'DEMO-C${n}M$i', 'CMM #$i', 'Mitutoyo', _mc, 'Cell $n', ''),
      for (var i = 1; i <= w; i++) Asset('DEMO-C${n}W$i', 'Wash station #$i', 'Generic (DEMO)', _s7, 'Cell $n', ''),
      if (robot != null) Asset(robot.startsWith('DEMO') ? robot : 'DEMO-$robot', 'Gantry robot', 'Demo', 'SIMATIC S7-1500 / TIA Portal', 'Cell $n', ''),
    ];
final _grind = <Asset>[
  Asset('DEMO-A001', 'Cylindrical grinder #1', 'Demo', 'SINUMERIK 840D (older)', 'Conventional Grind', '123-4567'),
  Asset('DEMO-CG2', 'Surface grinder #2', 'Demo', 'SINUMERIK 810D', 'Conventional Grind', ''),
  Asset('DEMO-CG3', 'Creep-feed grinder #3', 'Demo', 'SINUMERIK 810D', 'Conventional Grind', ''),
  Asset('DEMO-CG4', 'Creep-feed grinder #4', 'Demo', 'Older CNC control', 'Conventional Grind', ''),
];
final _edm = <Asset>[
  Asset('DEMO-A002', 'EDM #1', 'Demo', 'CNC control (DEMO)', 'EDM', '765-4321'),
  Asset('DEMO-E2', 'EDM #2', 'Demo', 'CNC control (DEMO)', 'EDM', ''),
  Asset('DEMO-E3', 'EDM #3', 'Demo', 'CNC control (DEMO)', 'EDM', ''),
];
final _laser = <Asset>[
  Asset('DEMO-A004', 'Laser machine #1', 'Generic (DEMO)', 'SINUMERIK 840D sl', 'Laser Bay', ''),
  Asset('DEMO-L2', 'Laser machine #2', 'Generic (DEMO)', 'SINUMERIK 840D sl', 'Laser Bay', ''),
];

/// A photo: a bundled demo asset, or bytes from the camera / markup editor.
class Photo {
  final String? asset;
  final Uint8List? bytes;
  /// File in the app documents folder (set once the photo has been saved).
  final String? path;
  final String label;
  Photo({this.asset, this.bytes, this.path, this.label = ''});
  Photo copy() => Photo(asset: asset, bytes: bytes, path: path, label: label);
  ImageProvider get image => bytes != null ? MemoryImage(bytes!) : path != null ? fileImage(path!) : AssetImage(asset!) as ImageProvider;
  /// v2.9: small decode for list rows, grids and strips (keeps memory flat with large photo sets).
  ImageProvider get thumb => ResizeImage(image, width: 320);
  /// Medium decode for hero / cover images.
  ImageProvider get cover => ResizeImage(image, width: 1080);
}

Map<String, dynamic> photoToJson(Photo p) => {'a': p.asset, 'p': p.path, 'b': p.bytes == null ? null : base64Encode(p.bytes!), 'l': p.label};
Photo photoFromJson(Map j) => Photo(asset: j['a'], path: j['p'], bytes: j['b'] == null ? null : base64Decode(j['b']), label: j['l'] ?? '');

Photo demo(String name, [String? label]) => Photo(asset: 'assets/demo/$name.jpg', label: label ?? 'DEMO photo');
final _extraHubs = {
  'DEMO-C2G1': Hub(sops: ['Grinding wheel change'], manuals: ['CNC grinder manual (DEMO)']),
  'DEMO-C3G1': Hub(sops: ['Grinding wheel change', 'Coolant filter change'], manuals: ['CNC grinder manual (DEMO)'], photos: [demo('cnc_mill_old')]),
  'DEMO-C4G2': Hub(manuals: ['CNC grinder manual (DEMO)']),
  'DEMO-C3M2': Hub(sops: ['CMM probe calibration'], photos: [demo('cmm_room')]),
  'DEMO-CG2': Hub(sops: ['Dress grinding wheel'], photos: [demo('turret_mill')]),
  'DEMO-E2': Hub(sops: ['Replace EDM ceramic guide'], photos: [demo('edm_wire'), demo('cnc_handwheel')]),
  'DEMO-L2': Hub(sops: ['Laser cover slide change'], manuals: ['Laser safety rules (DEMO)'], photos: [demo('laser_machine'), demo('laser_cutting'), demo('control_panel')]),
};

const demoPhotoNames = ['edm_machine', 'edm_wire', 'laser_machine', 'laser_cutting', 'pneumatic_cyl', 'relay_rack', 'cnc_machine', 'cnc_handwheel', 'milling_tapping', 'cmm_three', 'cmm_room', 'turret_mill', 'control_panel', 'robot_arm', 'cnc_mill_old'];

/// One recorded step of a job: any mix of media.
/// A video: master copy in app storage (or a bundled demo asset / web blob URL), thumbnail, duration and size.
/// [enc] = the file is AES-GCM encrypted with the vault key (vault videos).
class VideoClip {
  final String? path, asset, url;
  final Uint8List? thumb;
  final int ms, size;
  final String label;
  final bool enc;
  VideoClip({this.path, this.asset, this.url, this.thumb, this.ms = 0, this.size = 0, this.label = 'Video', this.enc = false});
  VideoClip copy() => VideoClip(path: path, asset: asset, url: url, thumb: thumb, ms: ms, size: size, label: label, enc: enc);
  ImageProvider? get thumbImage => thumb != null ? MemoryImage(thumb!) : asset != null ? AssetImage(asset!.replaceAll('.mp4', '_thumb.jpg')) as ImageProvider : null;
  String get duration => '${ms ~/ 60000}:${((ms ~/ 1000) % 60).toString().padLeft(2, '0')}';
  Map<String, dynamic> toJson() => {'p': path, 'a': asset, 'u': url, 't': thumb == null ? null : base64Encode(thumb!), 'ms': ms, 'sz': size, 'l': label, 'e': enc};
  factory VideoClip.fromJson(Map j) => VideoClip(path: j['p'], asset: j['a'], url: j['u'], thumb: j['t'] == null ? null : base64Decode(j['t']), ms: j['ms'] ?? 0, size: j['sz'] ?? 0, label: j['l'] ?? 'Video', enc: j['e'] == true);
}

/// A recorded voice note: master audio (m4a/AAC) in app storage, duration, size, editable transcript. [enc] = vault-encrypted.
class VoiceNote {
  final String? path, asset, url;
  final int ms, size;
  String transcript;
  final bool enc;
  VoiceNote({this.path, this.asset, this.url, this.ms = 0, this.size = 0, this.transcript = '', this.enc = false});
  VoiceNote copy() => VoiceNote(path: path, asset: asset, url: url, ms: ms, size: size, transcript: transcript, enc: enc);
  String get duration => '${ms ~/ 60000}:${((ms ~/ 1000) % 60).toString().padLeft(2, '0')}';
  Map<String, dynamic> toJson() => {'p': path, 'a': asset, 'u': url, 'ms': ms, 'sz': size, 't': transcript, 'e': enc};
  factory VoiceNote.fromJson(Map j) => VoiceNote(path: j['p'], asset: j['a'], url: j['u'], ms: j['ms'] ?? 0, size: j['sz'] ?? 0, transcript: j['t'] ?? '', enc: j['e'] == true);
}

VideoClip demoClip([String label = 'DEMO clip']) => VideoClip(asset: 'assets/demo/clip.mp4', ms: 6000, size: 160000, label: label);

class JobStep {
  String text;
  final List<VideoClip> clips;
  int get videos => clips.length;
  /// Recorded voice notes (audio + transcript). [voice] holds older text-only transcripts.
  final List<VoiceNote> audio;
  final List<Photo> photos;
  final List<String> voice, docs;
  /// Part id -> quantity used on this step.
  final Map<String, int> parts;
  /// v2.10: Information items filed onto the step (Quick photo groups). Stored as ContentItem JSON.
  final List<ContentItem> info;
  /// v2.34: PPE, de-energise, LOTO, torque (+ recorded actuals and ticks).
  StepSafety safety;
  /// v2.34: ticked complete in run mode.
  bool done;
  JobStep(this.text, {List<Photo>? photos, int videos = 0, List<VideoClip>? clips, List<VoiceNote>? audio, List<String>? voice, List<String>? docs, Map<String, int>? parts, List<ContentItem>? info, StepSafety? safety, this.done = false})
      : info = info ?? [], safety = safety ?? StepSafety(), clips = clips ?? [for (var i = 0; i < videos; i++) demoClip()], audio = audio ?? [], photos = photos ?? [], voice = voice ?? [], docs = docs ?? [], parts = parts ?? {};
}

class Job {
  final String id;
  String title, alarm, date, notes;
  /// v2.35.1: a job can cover several machines. [assetId] is the first one ('' = no machine), kept for old code and data.
  final List<String> machines;
  String get assetId => machines.isEmpty ? '' : machines.first;
  set assetId(String v) { machines.remove(v); if (v.isEmpty) { if (machines.isNotEmpty) machines.removeAt(0); } else { if (machines.isNotEmpty) machines.removeAt(0); machines.insert(0, v); } }
  /// True when this job is on machine [id].
  bool on(String id) => machines.contains(id);
  bool onAny(Iterable<String> ids) => machines.any(ids.contains);
  void setMachines(Iterable<String> ids) { machines..clear()..addAll({for (final i in ids) if (i.isNotEmpty) i}); }
  String? projectId; // set when started from a project part list
  /// Title of the SOP this job was converted from; a title alone is not an identity.
  String? fromSop;
  /// Fingerprint of the original procedure, information and machine links.
  /// Kept when the job is edited, so re-importing that same source is idempotent.
  String? fromSopFingerprint;
  final List<JobStep> steps;
  /// v2.8 Information extras (voice, video, photos, docs, extra notes); [notes] stays the first note.
  final List<ContentItem> info;
  /// v2.35: 'open', 'waiting' (waiting for parts) or 'done'. Older saved jobs are history, so they load as 'done'.
  String status;
  /// v2.35: when the job was finished (for "Done this week").
  DateTime? doneAt;
  Job(this.id, String assetId, this.title, this.alarm, this.date, this.steps, {this.notes = '', this.projectId, List<ContentItem>? info, this.status = 'done', this.doneAt, List<String>? machines}) : info = info ?? [], machines = [if (machines != null) ...{for (final m in machines) if (m.isNotEmpty) m} else if (assetId.isNotEmpty) assetId];
  /// The job date as a real date (dd/mm/yyyy text is kept for display and old data).
  DateTime? get day => parseDay(date);
  bool get isOpen => status != 'done';
  int get stepsDone => steps.where((s) => s.done).length;
  List<Photo> get photos => [for (final s in steps) ...s.photos];
}

final jobs = <Job>[
  Job('J-0147', 'DEMO-A003', 'Gantry Z axis following error', 'F-0712 (DEMO)', '06/10/2026', [
    JobStep('Checked Z belt tension and brake release', photos: [demo('robot_arm', 'Gantry head')]),
  ], status: 'open'),
  Job('J-0146', 'DEMO-L2', 'Laser power low on pierce cycle', 'LAS-031 (DEMO)', '05/10/2026', [
    JobStep('Cleaned cover slide, power back to spec', photos: [demo('laser_cutting', 'Beam path'), demo('control_panel', 'Laser cabinet')]),
  ], status: 'waiting'),
  Job('J-0145', 'DEMO-C3M2', 'Probe crash recovery', 'MC-0042 (DEMO)', '02/10/2026', [
    JobStep('Re-qualified probe tip, ran master ball check', photos: [demo('cmm_three')]),
  ]),
  Job('J-0140', 'DEMO-CG3', 'Coolant pump tripping', 'OL-3 (DEMO)', '01/10/2026', [
    JobStep('Overload set too low, re-set to motor FLC'),
  ]),
  Job('J-0144', 'DEMO-A107', 'Gripper not confirming part present', 'SRVO-062 (DEMO)', '09/10/2026', [
    JobStep('Checked gripper sensor LED – no change on part', parts: {'P011': 1}, photos: [demo('robot_arm', 'Cell robot gripper'), demo('pneumatic_cyl', 'Gripper cylinder')]),
    JobStep('Re-seated M8 sensor connector, confirmed I/O on pendant'),
  ]),
  Job('J-0143', 'DEMO-A101', 'Wheel balance alarm after dressing', '700123 (DEMO)', '08/10/2026', [
    JobStep('Ran balancing cycle, vibration high at 35 m/s', photos: [demo('cnc_mill_old', 'Grinder guard open')]),
    JobStep('Cleaned coolant nozzle, re-dressed and re-balanced', parts: {'P006': 1}, photos: [demo('turret_mill')]),
  ]),
  Job('J-0142', 'DEMO-A002', 'Electrode guide wear, holes oversize', 'TBC-E17', '10/10/2026', [
    JobStep('Checked guide bore with pin gauge – 0.05 mm oversize', photos: [demo('edm_machine', 'EDM work area'), demo('cnc_machine'), demo('cnc_handwheel')]),
    JobStep('Replaced ceramic guide (DEMO part)', parts: {'P030': 2, 'P031': 1}, photos: [demo('milling_tapping'), demo('edm_wire', 'Guide fitted')], voice: ['Transcript (placeholder): guide was cracked on the entry side.'], docs: ['EDM operator guide (DEMO) p.1']),
    JobStep('Test burn: holes in tolerance', videos: 1),
  ]),
  Job('J-0141', 'DEMO-A001', 'Spindle drive fault on start-up', '207016', '09/10/2026', [
    JobStep('Read alarm history', docs: ['SINUMERIK diagnostics manual (DEMO) p.4']),
    JobStep('Checked encoder cable connector', parts: {'P020': 1}, photos: [demo('control_panel'), demo('relay_rack', 'Relay rack')]),
    JobStep('Reseated DRIVE-CLiQ cable, fault cleared'),
  ]),
  Job('J-0139', 'DEMO-A107', 'Gripper not confirming closed', 'SRVO-062', '07/10/2026', [
    JobStep('Cleaned proximity sensor', photos: [demo('robot_arm')]),
    JobStep('Replaced pulse-coder battery', voice: ['Transcript (placeholder): battery pack replaced with power on.']),
    JobStep('Mastering checked'),
  ]),
];

class Part {
  final String name, source;
  int qty;
  Part(this.name, this.source, this.qty);
}

/// What the user has built up by hand on each asset page.
class Hub {
  final List<String> sops, manuals, notes, logins;
  final List<Part> parts;
  final List<List<String>> links; // [label, url]
  final List<Photo> photos;
  final List<ContentItem> info;
  Hub({List<ContentItem>? info, List<String>? sops, List<String>? manuals, List<String>? notes, List<String>? logins, List<Part>? parts, List<List<String>>? links, List<Photo>? photos})
      : info = info ?? [], sops = sops ?? [], manuals = manuals ?? [], notes = notes ?? [], logins = logins ?? [], parts = parts ?? [], links = links ?? [], photos = photos ?? [];
}

final hubs = <String, Hub>{
  'DEMO-A001': Hub(sops: ['Dress grinding wheel'], manuals: ['SINUMERIK diagnostics manual (DEMO)', 'Grinder operator manual (DEMO)'], notes: ['Coolant pump noisy at start – monitor'],
      parts: [Part('Grinding wheel 400×50 (DEMO)', 'Stores CSV', 1), Part('Coolant filter (DEMO)', 'Manual', 2)], links: [['RS 123-4567', 'https://uk.rs-online.com/web/c/?searchTerm=123-4567']], photos: [demo('turret_mill'), demo('control_panel')]),
  'DEMO-A002': Hub(sops: ['Replace EDM ceramic guide'], manuals: ['EDM operator guide (DEMO)'], notes: ['Scheduled guide inspection (DEMO)'],
      parts: [Part('Ceramic guide (DEMO)', 'Stores CSV', 2), Part('Brass tube electrode 0.5 mm (DEMO)', 'Manual', 50)], links: [['RS 765-4321', 'https://uk.rs-online.com/web/c/?searchTerm=765-4321']], photos: [demo('edm_machine'), demo('edm_wire'), demo('cnc_machine'), demo('cnc_handwheel')]),
  'DEMO-A003': Hub(sops: ['Gantry axis homing'], manuals: ['Gantry robot manual (DEMO)'], parts: [Part('Pulse-coder battery pack (DEMO)', 'Manual', 1)], photos: [demo('robot_arm')]),
  'DEMO-A004': Hub(manuals: ['Cell electrical drawings (DEMO)'], photos: [demo('laser_machine'), demo('laser_cutting')]),
  'DEMO-A005': Hub(manuals: ['Mitutoyo CMM quick guide (DEMO)'], notes: ['Calibration due 08/10/2026'], photos: [demo('cmm_room')]),
  'DEMO-A101': Hub(sops: ['Grinding wheel change'], manuals: ['CNC grinder manual (DEMO)', 'SINUMERIK diagnostics manual (DEMO)'], photos: [demo('cnc_mill_old')]),
  'DEMO-A102': Hub(manuals: ['CNC grinder manual (DEMO)']),
  'DEMO-A103': Hub(sops: ['CMM probe calibration'], manuals: ['Mitutoyo CMM quick guide (DEMO)'], photos: [demo('cmm_three')]),
  'DEMO-A104': Hub(manuals: ['Mitutoyo CMM quick guide (DEMO)'], photos: [demo('cmm_three')]),
  'DEMO-A105': Hub(notes: ['Check filter bag weekly']),
  'DEMO-A107': Hub(sops: ['Robot gripper finger change'], manuals: ['FANUC alarm list (DEMO)'], photos: [demo('robot_arm')]),
};
Hub hubFor(String id) => hubs.putIfAbsent(id, () { final h = _extraHubs[id] ?? Hub(); h.sops.removeWhere(deletedSops.contains); return h; });

/// v2.35.1: titles of deleted SOPs, so built-in demo SOPs don't come back from machine pages.
final deletedSops = <String>{};
/// v2.36: true once every SOP has been moved into Jobs.
bool sopsMigrated = false;

const sopSteps = <Map<String, String>>[
  {'img': 'control_panel', 't': 'Isolate machine', 'd': 'Isolate main isolator and pneumatic supply. Apply personal lock.', 'ppe': 'Gloves, glasses', 'loto': 'Main isolator Q1, air valve V3 (DEMO)', 'tq': ''},
  {'img': 'milling_tapping', 't': 'Remove guide housing', 'd': 'Remove 4 × M6 cap screws, support the housing.', 'ppe': 'Gloves', 'loto': '', 'tq': ''},
  {'img': 'cnc_handwheel', 't': 'Fit new ceramic guide', 'd': 'Clean seat, fit guide, check for burrs.', 'ppe': 'Gloves', 'loto': '', 'tq': ''},
  {'img': 'cnc_mill_old', 't': 'Refit housing', 'd': 'Refit 4 × M6 cap screws in a cross pattern.', 'ppe': 'Gloves', 'loto': '', 'tq': '10 Nm (8.8, indicative)'},
  {'img': 'cnc_machine', 't': 'Remove locks and test', 'd': 'Restore supplies per site procedure, run test burn.', 'ppe': 'Glasses', 'loto': 'Remove personal lock', 'tq': ''},
];

// Metric coarse ISO threads – values from freely published data, indicative only.
// size, pitch, tap drill (mm), tensile stress area (mm²)
const threads = <List<dynamic>>[
  ['M3', 0.5, 2.5, 5.03], ['M4', 0.7, 3.3, 8.78], ['M5', 0.8, 4.2, 14.2], ['M6', 1.0, 5.0, 20.1],
  ['M8', 1.25, 6.8, 36.6], ['M10', 1.5, 8.5, 58.0], ['M12', 1.75, 10.2, 84.3], ['M16', 2.0, 14.0, 157.0],
  ['M20', 2.5, 17.5, 245.0], ['M24', 3.0, 21.0, 353.0],
];
const imperial = <List<dynamic>>[
  ['1/4-20 UNC', 20, '#7 (5.1 mm)'], ['5/16-18 UNC', 18, 'F (6.5 mm)'], ['3/8-16 UNC', 16, '5/16 (7.9 mm)'],
  ['1/4-28 UNF', 28, '#3 (5.4 mm)'], ['3/8-24 UNF', 24, 'Q (8.4 mm)'],
];
// Wire size, indicative current (A), clipped direct, PVC, 30 °C – check BS 7671 / maker's data.
const wires = <List<dynamic>>[
  ['1.0 mm²', 15], ['1.5 mm²', 19.5], ['2.5 mm²', 27], ['4 mm²', 36], ['6 mm²', 46], ['10 mm²', 63], ['16 mm²', 85],
];
const colours = ['Black', 'Brown', 'Red', 'Orange', 'Yellow', 'Green', 'Blue', 'Violet', 'Grey', 'White'];

/// A saved revision of an SOP (snapshot of its steps).
class SopRev {
  final int version;
  final String date, note;
  final List<Map<String, String>> steps;
  SopRev(this.version, this.date, this.note, this.steps);
  Map<String, dynamic> toJson() => {'v': version, 'date': date, 'note': note, 'steps': steps};
  factory SopRev.fromJson(Map j) => SopRev(j['v'] ?? 1, j['date'] ?? '', j['note'] ?? '', [for (final s in (j['steps'] ?? []) as List) Map<String, String>.from(s)]);
}

/// SOP: title, steps (t, d, ppe, loto, tq, img), current version and saved revisions. Linked machines live in [sopLinks].
class Sop {
  String title;
  final List<Map<String, String>> steps;
  int version;
  final List<SopRev> revisions;
  String? fromJob;
  /// v2.8 Information section (persisted separately: store 'sopInfo', bundles pack media).
  final List<ContentItem> info;
  Sop(this.title, {List<Map<String, String>>? steps, this.version = 1, List<SopRev>? revisions, this.fromJob, List<ContentItem>? info}) : steps = steps ?? [], revisions = revisions ?? [], info = info ?? [];
  /// v2.8: parts used across all steps (part id -> qty).
  Map<String, int> get parts { final m = <String, int>{}; for (final s in steps) { sopStepParts(s).forEach((k, v) => m[k] = (m[k] ?? 0) + v); } return m; }
  Map<String, dynamic> toJson() => {'title': title, 'steps': steps, 'version': version, 'revisions': [for (final r in revisions) r.toJson()], 'fromJob': fromJob};
  factory Sop.fromJson(Map j) => Sop(j['title'], steps: [for (final s in (j['steps'] ?? []) as List) Map<String, String>.from(s)], version: j['version'] ?? 1,
      revisions: [for (final r in (j['revisions'] ?? []) as List) SopRev.fromJson(r)], fromJob: j['fromJob']);
}

/// v2.8: SOP step parts live in the step map as 'parts': 'P001:2,P020:1' (so revisions/exports/bundles carry them unchanged).
Map<String, int> sopStepParts(Map<String, String> s) => {
      for (final e in (s['parts'] ?? '').split(',').where((x) => x.contains(':')))
        e.substring(0, e.lastIndexOf(':')): int.tryParse(e.substring(e.lastIndexOf(':') + 1)) ?? 1
    };
void setSopStepParts(Map<String, String> s, Map<String, int> m) => m.isEmpty ? s.remove('parts') : s['parts'] = [for (final e in m.entries) '${e.key}:${e.value}'].join(',');

Map<String, String> sopStep(String t, [String d = '']) => {'t': t, 'd': d, 'ppe': '', 'loto': '', 'tq': ''};

/// All SOPs by title. Demo SOPs are created on first use from the hub titles.
final sops = <String, Sop>{};
Sop sopFor(String title) => sops.putIfAbsent(title, () {
      if (title == 'Replace EDM ceramic guide') {
        return Sop(title, steps: [for (final s in sopSteps) Map.of(s)], version: 3, revisions: [
          SopRev(1, '02/06/2026', 'First draft from job J-0098', [for (final s in sopSteps.take(3)) Map.of(s)]),
          SopRev(2, '14/08/2026', 'Added torque and isolation detail', [for (final s in sopSteps.take(4)) Map.of(s)]),
        ]);
      }
      return Sop(title, steps: [sopStep('Isolate the machine', 'Follow the site isolation procedure. Apply your personal lock.'), sopStep(title, 'Describe the task here.'), sopStep('Remove locks and test', 'Restore supplies per site procedure.')]);
    });
/// Every SOP title known to the app (store, asset hubs, links).
List<String> allSopTitles() => {...sops.keys, for (final a in assets) ...hubFor(a.id).sops, ...sopLinks.keys}.where((t) => !deletedSops.contains(t) || sops.containsKey(t)).toList()..sort();


/// v2.35: dd/mm/yyyy → date (null if it isn't a real date, e.g. 31/02/2026).
DateTime? parseDay(String s) {
  final m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(s.trim());
  if (m == null) return null;
  final d = int.parse(m[1]!), mo = int.parse(m[2]!), y = int.parse(m[3]!);
  final t = DateTime(y, mo, d);
  return t.year == y && t.month == mo && t.day == d ? t : null;
}

String dayText(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// v2.35: next free job number (never reuses a number, even after deletes).
String nextJobId() {
  var n = 150;
  for (final j in [...jobs, ...Trash.i.items.map((t) => t.job).whereType<Job>()]) {
    final v = int.tryParse(j.id.replaceAll(RegExp(r'\D'), ''));
    if (v != null && v >= n) n = v + 1;
  }
  return 'J-${n.toString().padLeft(4, '0')}';
}

const jobStatusLabel = {'new': 'Not started', 'open': 'Open', 'waiting': 'Waiting parts', 'done': 'Done'};

/// v2.35 Recently deleted: jobs and parts kept for 7 days, restorable from Settings.
class TrashItem {
  final DateTime at;
  final Job? job;
  final PartRec? part;
  /// v2.35.1 other kinds: 'sop', 'asset', 'group', 'step' (a job or SOP step). [data] is plain JSON; [step] is a job step.
  final String? kind;
  final Map<String, dynamic> data;
  final JobStep? step;
  final String label;
  TrashItem(this.at, {this.job, this.part, this.kind, Map<String, dynamic>? data, this.step, this.label = ''}) : data = data ?? {};
  String get what => job != null ? 'Job' : part != null ? 'Part' : const {'sop': 'SOP', 'asset': 'Machine', 'group': 'Group', 'step': 'Step'}[kind] ?? 'Item';
  String get id => job?.id ?? part?.id ?? '${kind}_${data['id'] ?? label}';
  String get title => job != null ? '${job!.id} ${job!.title}' : part != null ? '${part!.partNo} ${part!.desc}' : label;
}

class Trash extends ChangeNotifier {
  static final i = Trash();
  final items = <TrashItem>[];
  static const keep = Duration(days: 7);
  void add(TrashItem t) { items.insert(0, t); prune(); notifyListeners(); }
  void prune() => items.removeWhere((t) => DateTime.now().difference(t.at) > keep);
  void remove(TrashItem t) { items.remove(t); notifyListeners(); }
}
