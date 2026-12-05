import 'dart:async';
// v2.33 wires Send to crew, game night and WhatsApp into the app (kept apart so the stores stay UI-free).
import 'package:flutter/material.dart';
import 'crew_drop.dart';
import 'crew_link_switch.dart' show needCrewLink;
import 'data.dart';
import 'game_night.dart';
import 'quick_photo.dart' show persistPhoto;
import 'share_bundle.dart';
import 'share_ui.dart' show PreviewScreen;
import 'file_share.dart' show FileShare, openBundleHook;
import 'dart:io';
import 'add_content.dart' show quickGroups;
import 'team_screen.dart' show showTeamPanel;
import 'transfer_progress.dart' show restoreReceived;
import 'whatsapp.dart';

Future<void> installCrewShare() async {
  ensureDropHub = (c) async { await needCrewLink(c, 'Send to team'); };
  openTeam = (c) => showTeamPanel(c);
  Future<String> toPreview(BuildContext? c, DropIn x) async {
    final b = unzipBundle(x.data);
    if (c != null && c.mounted) await Navigator.push(c, MaterialPageRoute(builder: (_) => PreviewScreen(bundle: b)));
    return sectionLabel[b.section] ?? 'Received';
  }
  CrewDrop.i.landers['bundle'] = toPreview;
  CrewDrop.i.landers['vault'] = toPreview;
  FileShare.i.bundleHook = (t, p) async {};
  openBundleHook = (c, t) async {
    // v2.38.4: Restore from a received backup (preview, PIN prompt, checks), from the real .blackbook file
    final path = t.finalPath ?? t.savedAt;
    if (path == null) return;
    await restoreReceived(c, File(path));
  };
  unawaited(FileShare.i.cleanStale());
  wireDefaultLanders(quickGroups, (b) => persistPhoto(Photo(bytes: b, label: 'From team')));
  await Future.wait([CrewDrop.i.load(), GameNight.i.load(), loadGroupLink()]);
}
