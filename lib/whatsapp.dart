// v2.33 Light WhatsApp: no Business account, no API, nothing sent automatically. Black Book only opens WhatsApp
// (wa.me) or the share sheet with the text already typed; the user picks the chat and taps Send there.
// Sensitive work data (vault, asset or job detail beyond a summary) should go by Crew Link (end-to-end, no server).
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'ds.dart';
import 'hub.dart' show askText;
import 'team.dart';

const waNote = 'WhatsApp is for quick chat. Send work files, vault items and anything sensitive by Team Link: it goes phone to phone, end to end, with no server.';

/// wa.me link: to a number (digits with country code) or, with none, WhatsApp asks which chat.
Uri waUri(String text, {String phone = ''}) {
  final p = cleanPhone(phone);
  return Uri.parse('https://wa.me/${p.isEmpty ? '' : p}?text=${Uri.encodeComponent(text)}');
}

/// Test hook: what would have been opened / shared.
Future<bool> Function(Uri u) waLaunch = (u) => launchUrl(u, mode: LaunchMode.externalApplication);
Future<void> Function(ShareParams p) waShare = (p) async { await SharePlus.instance.share(p); };

/// Opens WhatsApp with [text] typed in. Falls back to the share sheet (ACTION_SEND) if WhatsApp isn't there.
Future<void> openWhatsApp(BuildContext c, String text, {String phone = ''}) async {
  var ok = false;
  try { ok = await waLaunch(waUri(text, phone: phone)); } catch (_) {}
  if (!ok) await waShare(ShareParams(text: text));
}

/// Text plus an optional photo or PDF, through the share sheet (WhatsApp is one of the choices).
Future<void> shareSummary(String text, {List<XFile> files = const [], String? subject}) =>
    waShare(ShareParams(text: text, subject: subject, files: files.isEmpty ? null : files));

class QuickMsg { final String key, label, text; final IconData icon; const QuickMsg(this.key, this.label, this.icon, this.text); }
const quickMsgs = [
  QuickMsg('tea', 'Tea break', Icons.local_cafe, 'Tea break? Brew\'s on ☕'),
  QuickMsg('late', 'Running late', Icons.schedule, 'Running late, be there as soon as I can.'),
  QuickMsg('hand', 'Need a hand', Icons.back_hand, 'Need a hand when you\'re free.'),
  QuickMsg('game', 'Game invite', Icons.sports_esports, 'Up for a game? Open Black Book › Team › Game night.'),
];
String quickText(QuickMsg q, {String where = ''}) => where.isEmpty || q.key != 'hand' ? q.text : 'Need a hand at $where when you\'re free.';

// ── crew group link (Team settings) ──
const _kGroup = 'bb_wa_group_v233';
String groupLink = '';
Future<void> loadGroupLink() async { try { groupLink = (await SharedPreferences.getInstance()).getString(_kGroup) ?? ''; } catch (_) {} }
bool validGroupLink(String s) => RegExp(r'^https://chat\.whatsapp\.com/[A-Za-z0-9]{10,40}$').hasMatch(s.trim());
Future<void> setGroupLink(String s) async { groupLink = s.trim(); try { await (await SharedPreferences.getInstance()).setString(_kGroup, groupLink); } catch (_) {} }

/// Team settings row: set, open or clear the crew's WhatsApp group invite link (optional).
Future<void> editGroupLink(BuildContext c) async {
  final r = await askText(c, 'Team WhatsApp group link', hint: 'https://chat.whatsapp.com/…', initial: groupLink, ok: 'Save', label: 'From WhatsApp › group › Invite via link');
  if (r == null) return;
  if (r.trim().isNotEmpty && !validGroupLink(r)) { if (c.mounted) snack(c, 'That isn\'t a WhatsApp group invite link'); return; }
  await setGroupLink(r);
  if (c.mounted) snack(c, r.trim().isEmpty ? 'Group link removed' : 'Group link saved');
}

/// The quick message panel: one tap opens WhatsApp with the message typed; you pick the chat and tap Send.
Future<void> quickMessagePanel(BuildContext c, {Member? to}) => showPanel(context: c, title: to == null ? 'Quick message' : 'Message ${to.name}', builder: (d) => SingleChildScrollView(
    key: const Key('wa_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text(to == null ? 'Opens WhatsApp with the message typed. You pick the chat or group and tap Send.' : 'Opens your WhatsApp chat with ${to.name}. You tap Send.', style: Theme.of(d).textTheme.bodySmall),
      for (final q in quickMsgs) ListTile(key: Key('wa_${q.key}'), contentPadding: EdgeInsets.zero, leading: Icon(q.icon, color: const Color(0xFF25D366)), title: Text(q.label), subtitle: Text(q.text, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () { Navigator.pop(d); openWhatsApp(c, q.text, phone: to?.phone ?? ''); }),
      ListTile(key: const Key('wa_own'), contentPadding: EdgeInsets.zero, leading: const Icon(Icons.edit_note, color: Color(0xFF25D366)), title: const Text('Type your own'), onTap: () async {
        Navigator.pop(d);
        final t = await askText(c, 'Message', ok: 'Open WhatsApp');
        if (t != null && t.trim().isNotEmpty && c.mounted) await openWhatsApp(c, t.trim(), phone: to?.phone ?? '');
      }),
      if (to == null && groupLink.isNotEmpty) ListTile(key: const Key('wa_group'), contentPadding: EdgeInsets.zero, leading: const Icon(Icons.groups, color: Color(0xFF25D366)), title: const Text('Open the team group'), onTap: () { Navigator.pop(d); waLaunch(Uri.parse(groupLink)); }),
      const Divider(),
      Row(children: [const Icon(Icons.lock_outline, size: 16), const SizedBox(width: Space.s), Expanded(child: Text(waNote, key: const Key('wa_note'), style: Theme.of(d).textTheme.bodySmall))]),
    ])));

// ── shift-end reminder ──
/// The shift just ended (within the last [window]): returns the prefilled handover message, or null.
String? shiftEndPrompt(DateTime now, DateTime? end, {String name = '', Duration window = const Duration(hours: 1)}) {
  if (end == null || now.isBefore(end) || now.difference(end) > window) return null;
  return 'Shift done${name.isEmpty ? '' : ' ($name)'}. Handover: ';
}

// ── leaderboard brag image ──
/// A small PNG (no photos, just names and points) to share anywhere. Plain built-in font.
Uint8List bragImage(String title, List<(String, String)> rows, {String footer = 'Black Book · Team'}) {
  const w = 720, rowH = 64;
  final h = 150 + rows.take(5).length * rowH + 60;
  final im = img.Image(width: w, height: h);
  img.fill(im, color: img.ColorRgb8(18, 20, 24));
  img.fillRect(im, x1: 0, y1: 0, x2: w, y2: 8, color: img.ColorRgb8(255, 179, 0));
  img.drawString(im, title, font: img.arial48, x: 32, y: 40, color: img.ColorRgb8(255, 255, 255));
  const medal = [(255, 202, 40), (200, 200, 210), (205, 127, 50)];
  for (final (i, (n, v)) in rows.take(5).indexed) {
    final y = 140 + i * rowH;
    final m = i < 3 ? medal[i] : (120, 120, 130);
    img.fillCircle(im, x: 56, y: y + 22, radius: 20, color: img.ColorRgb8(m.$1, m.$2, m.$3));
    img.drawString(im, '${i + 1}', font: img.arial24, x: 49, y: y + 10, color: img.ColorRgb8(18, 20, 24));
    img.drawString(im, n.length > 22 ? '${n.substring(0, 22)}…' : n, font: img.arial24, x: 96, y: y + 10, color: img.ColorRgb8(255, 255, 255));
    img.drawString(im, v, font: img.arial24, x: w - 32 - v.length * 13, y: y + 10, color: img.ColorRgb8(255, 179, 0));
  }
  img.drawString(im, footer, font: img.arial14, x: 32, y: h - 40, color: img.ColorRgb8(150, 150, 160));
  return img.encodePng(im);
}

Future<void> shareBrag(String title, List<(String, String)> rows) => shareSummary('$title 🏆', files: [XFile.fromData(bragImage(title, rows), name: 'leaderboard.png', mimeType: 'image/png')]);
