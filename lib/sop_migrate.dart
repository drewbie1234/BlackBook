// v2.36: one feature, Jobs. Every SOP becomes a regular job (status "Not started"), keeping its steps,
// safety/torque, media, parts, machine links and information. A copy of the database is kept first.
import 'data.dart';
import 'dart:convert';
import 'package:crypto/crypto.dart' show sha256;
import 'sop_screens.dart' show jobStepFromSop;

/// Stable source identity, independent of JSON key order and ZIP media names.
/// Imported information is fingerprinted before it receives local file paths.
String sopFingerprint(Sop s, {Iterable<String>? machines, Object? sourceInfo, Map<String, List<int>>? media}) {
  Object? canonical(Object? value) {
    if (value is List) return [for (final v in value) canonical(v)];
    if (value is Map) {
      return {for (final k in (value.keys.cast<String>().toList()..sort()))
        k: k == 'm' && media != null && value[k] is String && media.containsKey(value[k])
            ? sha256.convert(media[value[k]]!).toString()
            : canonical(value[k])};
    }
    return value;
  }
  final linked = machines?.toSet() ?? {...?sopLinks[s.title], for (final a in assets) if (hubFor(a.id).sops.contains(s.title)) a.id};
  return sha256.convert(utf8.encode(jsonEncode(canonical({
    'sop': s.toJson(),
    'info': sourceInfo ?? [for (final c in s.info) c.toJson()],
    'machines': linked.toList()..sort(),
  })))).toString();
}

/// Converts one SOP into a job. Not saved: the caller saves.
Job sopToJob(Sop s, {Set<String>? machines, String? date, String? fingerprint}) {
  final ms = <String>{...?machines, ...?sopLinks[s.title], for (final a in assets) if (hubFor(a.id).sops.contains(s.title)) a.id};
  final d = date ?? dayText(DateTime.now());
  return Job(nextJobId(), ms.isEmpty ? '' : ms.first, s.title, '—', d, [for (final st in s.steps) _step(st)],
      status: 'new', machines: ms.toList(), info: [...s.info], notes: s.fromJob == null ? '' : 'Made from ${s.fromJob}')
    ..fromSop = s.title
    ..fromSopFingerprint = fingerprint ?? sopFingerprint(s, machines: ms);
}

/// Moves every SOP into Jobs, once. Returns how many were converted.
int migrateSopsToJobs() {
  final titles = allSopTitles();
  var n = 0;
  for (final t in titles) {
    if (deletedSops.contains(t) && !sops.containsKey(t)) continue;
    final j = sopToJob(sopFor(t));
    if (jobs.any((x) => x.fromSopFingerprint == j.fromSopFingerprint)) continue;
    // A title is not an identity: an unrelated open job may have the same name.
    // Clearing/tombstoning the source SOPs below makes migration idempotent.
    jobs.add(j);
    n++;
  }
  // nothing comes back: every old title is tombstoned, links and hub lists cleared
  deletedSops.addAll(titles);
  sops.clear();
  sopLinks.clear();
  for (final a in assets) { hubFor(a.id).sops.clear(); }
  for (final h in hubs.values) { h.sops.clear(); }
  sopsMigrated = true;
  return n;
}

JobStep _step(Map<String, String> st) {
  final j = jobStepFromSop(st);
  if (st['img'] != null) j.photos.insert(0, demo(st['img']!, st['t']));
  return j;
}
