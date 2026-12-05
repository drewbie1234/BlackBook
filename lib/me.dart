// v2.1 – Me (personal hub) and Settings (pure configuration, one grouped list).
import 'app_log.dart' show exportAppLog;
import 'export_ui.dart' show EmailPresets, editEmailPresets;
import 'package:flutter/material.dart';
import 'clock_dot.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'ds.dart';
import 'emu_cores.dart' show kCores;
import 'emu_screen.dart' show showCores;
import 'team.dart' show TeamStore;
import 'team_screen.dart' show editMember;
import 'gallery.dart';
import 'hub.dart' show askText, confirm;
import 'add_content.dart' show quickGroups;
import 'quick_photo.dart' show QuickInboxScreen;
import 'onboarding.dart';
import 'main.dart' show bar, go, dark, glove, metric, aiTidy, quickInbox;
import 'media_export.dart' show saveToGallery;
import 'projects.dart';
import 'reference.dart' show tableZoom, setTableZoom;
import 'reset_ui.dart';
import 'backups.dart';
import 'storage_ui.dart';
import 'screens.dart' show ImportScreen, ViewCustomiserScreen, LinkEditorScreen;
import 'share_bundle.dart';
import 'share_ui.dart';
import 'shift.dart';
import 'store.dart';
import 'trash.dart' show restoreTrash, canRestore;
import 'vault.dart';
import 'video.dart' show videoMaxSeconds, videoLimits, compressVideos;
import 'voice.dart' show transcribeVoice;

final meName = ValueNotifier<String>('Engineer 1');
final lastBackup = ValueNotifier<DateTime?>(null);

Future<void> loadMe() async {
  profileRef = () => {'name': meName.value};
  restoreProfile = (j) async {
    if (j['name'] is String && (j['name'] as String).isNotEmpty) {
      meName.value = j['name'];
      final ok = await (await SharedPreferences.getInstance()).setString('fixit_me_name', meName.value);
      if (!ok) throw StateError('Could not save the restored profile');
    }
  };
  final p = await SharedPreferences.getInstance();
  meName.value = p.getString('fixit_me_name') ?? 'Engineer 1';
  final b = p.getString('fixit_last_backup');
  lastBackup.value = b == null ? null : DateTime.tryParse(b);
}

Future<void> markBackup() async {
  lastBackup.value = DateTime.now();
  (await SharedPreferences.getInstance()).setString('fixit_last_backup', lastBackup.value!.toIso8601String());
}

String _ago(DateTime? d) {
  if (d == null) return 'Never';
  final x = DateTime.now().difference(d);
  return x.inDays > 0 ? '${x.inDays} d ago' : x.inHours > 0 ? '${x.inHours} h ago' : '${x.inMinutes} min ago';
}

String _initials(String n) {
  final w = n.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
  if (w.isEmpty) return '?';
  return (w.length == 1 ? w.first.substring(0, w.first.length.clamp(1, 2)) : '${w.first[0]}${w.last[0]}').toUpperCase();
}

/// One row style everywhere: icon badge · title · one-line description · chevron / switch / value.
class SettingRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title, desc;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool danger;
  const SettingRow({super.key, required this.icon, required this.title, required this.desc, this.color = AppColors.me, this.trailing, this.onTap, this.danger = false});
  factory SettingRow.toggle({Key? key, required IconData icon, required String title, required String desc, required bool value, required ValueChanged<bool> onChanged, Color color = AppColors.me}) =>
      SettingRow(key: key, icon: icon, title: title, desc: desc, color: color, trailing: Switch(value: value, onChanged: onChanged), onTap: () => onChanged(!value));
  @override
  Widget build(BuildContext c) {
    final col = danger ? AppColors.danger : color;
    return InkWell(
        onTap: onTap,
        child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s),
                child: Row(children: [
                  IconBadge(icon, col, size: 38),
                  const SizedBox(width: Space.m),
                  Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: danger ? AppColors.danger : null)),
                    Text(desc, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: Theme.of(c).colorScheme.onSurfaceVariant)),
                  ])),
                  const SizedBox(width: Space.s),
                  trailing ?? Icon(Icons.chevron_right, color: Theme.of(c).colorScheme.onSurfaceVariant),
                ]))));
  }
}

class SettingGroup extends StatelessWidget {
  final String title;
  final List<Widget> rows;
  final Color? border;
  const SettingGroup(this.title, this.rows, {super.key, this.border});
  @override
  Widget build(BuildContext c) => Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(left: Space.xs, bottom: Space.xs), child: Text(title.toUpperCase(), style: AppText.section.copyWith(color: border ?? AppText.section.color))),
        Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.l), side: border == null ? BorderSide.none : BorderSide(color: border!.withValues(alpha: 0.6))),
            child: Column(children: [for (var i = 0; i < rows.length; i++) ...[if (i > 0) const Divider(height: 1, indent: 66), rows[i]]])),
      ]));
}

// ───────────────────────── Me ─────────────────────────
class MeScreen extends StatelessWidget {
  const MeScreen({super.key});
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: Listenable.merge([meName, lastBackup, ShiftStore.i, VaultStore.i, ProjectStore.i]),
      builder: (c, _) {
        final ns = ShiftStore.i.loaded ? nextShift(ShiftStore.i) : null;
        String two(int n) => n.toString().padLeft(2, '0');
        final shift = ns == null ? 'No shift pattern yet' : '${ns.t.name} · ${['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][ns.day.weekday - 1]} ${ns.day.day} · ${two(ns.start.hour)}:${two(ns.start.minute)}–${two(ns.end.hour)}:${two(ns.end.minute)}';
        Widget r(IconData i, Color col, String t, String d, Widget to, {Key? key}) => SettingRow(key: key, icon: i, color: col, title: t, desc: d, onTap: () => go(c, to));
        return Scaffold(
            appBar: AppBar(
                leading: IconButton(key: const Key('me_close'), tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => Navigator.of(c, rootNavigator: true).pop()),
                title: const Text('Me'),
                ),
            body: ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0),
                  child: Material(
                      borderRadius: BorderRadius.circular(Radii.hero),
                      clipBehavior: Clip.antiAlias,
                      child: Container(
                          decoration: BoxDecoration(gradient: LinearGradient(colors: [AppColors.me.withValues(alpha: 0.55), AppColors.me.withValues(alpha: 0.18)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
                          padding: const EdgeInsets.all(Space.l),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              CircleAvatar(radius: 30, backgroundColor: Colors.white24, child: Text(_initials(meName.value), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Colors.white))),
                              const SizedBox(width: Space.m),
                              Expanded(child: Text(meName.value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Colors.white))),
                              IconButton(key: const Key('me_name'), tooltip: 'Edit name', color: Colors.white, icon: const Icon(Icons.edit), onPressed: () async {
                                final n = await askText(c, 'Your name', hint: meName.value);
                                if (n != null && n.trim().isNotEmpty) {
                                  meName.value = n.trim();
                                  (await SharedPreferences.getInstance()).setString('fixit_me_name', meName.value);
                                  if (TeamStore.i.selfId.isNotEmpty) TeamStore.i.updateMe(name: meName.value); // v2.20
                                }
                              }),
                            ]),
                            const SizedBox(height: Space.m),
                            Row(children: [const Icon(Icons.schedule, color: Colors.white70, size: 18), const SizedBox(width: 6), Expanded(child: Text('Next shift: $shift', style: const TextStyle(color: Colors.white)))]),
                            const SizedBox(height: Space.s),
                            Wrap(spacing: 6, runSpacing: 6, children: [
                              for (final x in ['${jobs.length} jobs', '${ProjectStore.i.projects.length} projects', '${quickInbox.length} in inbox', VaultStore.i.isSetUp ? '${VaultStore.i.count} login${VaultStore.i.count == 1 ? '' : 's'}' : 'Vault not set up'])
                                Chip(label: Text(x, style: const TextStyle(color: Colors.white, fontSize: 12)), backgroundColor: Colors.white12, side: BorderSide.none, visualDensity: VisualDensity.compact),
                            ]),
                          ])))),
              const SectionLabel('Storage & backups', icon: Icons.sd_storage),
              const StorageBackupCard(),
              SettingGroup('My stuff', [
                SettingRow(key: const Key('me_crew'), icon: Icons.badge_outlined, color: AppColors.accent, title: 'Team profile', desc: TeamStore.i.selfId.isEmpty ? 'Name, colour and WhatsApp' : TeamStore.i.me.name, onTap: () => editMember(c, TeamStore.i.me)),
                r(Icons.inbox, AppColors.accent, 'Quick photo inbox', '${quickGroups.length} waiting to be filed', const QuickInboxScreen(), key: const Key('me_quick_inbox')),
                r(Icons.photo_library, AppColors.section['Photos']!, 'Gallery', 'All photos and videos', const GalleryScreen(), key: const Key('me_gallery')),
                r(Icons.list_alt, AppColors.parts, 'Projects', 'Part lists, order status, linked jobs', const ProjectsScreen(), key: const Key('me_projects')),
                r(Icons.lock, AppColors.vault, 'Vault', 'Equipment logins, encrypted', const VaultScreen(), key: const Key('me_vault')),
                r(Icons.beach_access, AppColors.shift, 'Leave register', 'Lieu, annual leave, sick, overtime', const LeaveScreen(), key: const Key('me_leave')),
              ]),
              SettingGroup('Share & transfer', [
                r(Icons.download_for_offline, AppColors.sops, 'Receive from a phone', 'Nearby: Bluetooth / Wi-Fi Direct, no internet', const ReceiveScreen(), key: const Key('me_receive')),
                r(Icons.file_open, AppColors.sops, 'Import .blackbook file', 'From Downloads, Drive or email (PIN)', const ImportFixitScreen()),
                r(Icons.phone_android, AppColors.sops, 'Full transfer to new phone', 'Send a backup to another phone', const FullTransferScreen(), key: const Key('me_transfer')),
              ]),
              Padding(
                  padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, 0),
                  child: SecondaryButton('Settings', key: const Key('me_settings'), icon: Icons.settings, onPressed: () => go(c, const SettingsScreen()))),
            ]));
      });
}

class ImportFixitScreen extends StatelessWidget {
  const ImportFixitScreen({super.key});
  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: bar('Import .blackbook file'),
      body: ListView(children: [
        const HeroHeader(eyebrow: 'Share & transfer', title: 'Import a .blackbook file', subtitle: 'Backups and shares (Downloads › Black Book or anywhere). Shows what the file holds (app, section, group or item), then Merge or Replace', icon: Icons.file_open, color: AppColors.sops),
        Padding(padding: const EdgeInsets.all(Space.l), child: PrimaryButton('Choose .blackbook file', key: const Key('pick_fixit'), icon: Icons.folder_open, onPressed: () => importFixitFile(c))),
      ]));
}

// ───────────────────────── Settings ─────────────────────────
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

Future<double?> _askNumber(BuildContext c, String title, double v, {String? suffix}) async {
  final t = TextEditingController(text: v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString());
  final r = await showPanelDialog<String>(
      context: c,
      builder: (d) => PanelDialog(
              title: Text(title),
              content: TextField(controller: t, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(suffixText: suffix)),
              actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, t.text), child: const Text('Save'))]));
  return r == null ? null : double.tryParse(r.trim());
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: Listenable.merge([dark, glove, metric, aiTidy, tableZoom, saveToGallery, videoMaxSeconds, compressVideos, transcribeVoice, VaultStore.i, hidePasswords, ShiftStore.i]),
      builder: (c, _) {
        final v = VaultStore.i, s = ShiftStore.i;
        final m = AppColors.section['Photos']!;
        const a = AppColors.ref, vc = AppColors.vault, d = AppColors.parts, sh = AppColors.shift, x = AppColors.calcs, ab = AppColors.me;
        return Scaffold(
            appBar: bar('Settings'),
            body: ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
              SettingGroup('Appearance', [
                SettingRow.toggle(key: const Key('dark'), icon: Icons.dark_mode, color: a, title: 'Dark mode', desc: 'Dark-first theme, easier on the eyes', value: dark.value, onChanged: (b) => dark.value = b),
                SettingRow.toggle(key: const Key('glove'), icon: Icons.back_hand, color: a, title: 'Glove mode', desc: 'Bigger text and tap targets', value: glove.value, onChanged: (b) => glove.value = b),
                SettingRow.toggle(icon: Icons.straighten, color: a, title: 'Metric units', desc: 'Imperial still available on demand', value: metric.value, onChanged: (b) => metric.value = b),
                SettingRow(
                    icon: Icons.zoom_in,
                    color: a,
                    title: 'Table zoom default',
                    desc: 'Reference tables open at this size',
                    trailing: DropdownButton<double>(key: const Key('zoom_default'), underline: const SizedBox(), value: ([0.6, 0.8, 1.0, 1.2, 1.4, 1.6].contains(tableZoom.value) ? tableZoom.value : 1.0), items: [for (final z in [0.6, 0.8, 1.0, 1.2, 1.4, 1.6]) DropdownMenuItem(value: z, child: Text('${(z * 100).round()}%'))], onChanged: (z) => setTableZoom(z ?? 1))),
                // v2.17.2: today's clock dot in the Home hero's 14-day strip.
                ValueListenableBuilder<int>(
                    valueListenable: todayDotStyle,
                    builder: (_, d, _) => SettingRow(
                        key: const Key('today_dot_style'),
                        icon: Icons.schedule,
                        color: a,
                        title: "Today's dot on Home",
                        desc: todayDotNames[d],
                        onTap: () => showAppSheet(
                            context: c,
                            title: "Today's dot",
                            builder: (x) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
                                  for (var i = 0; i < todayDotNames.length; i++)
                                    ListCard(
                                        key: Key('dot_$i'),
                                        leading: SizedBox(width: 40, child: Center(child: ClockDot(clock: const DayClock(.58, start: .25, end: .75, hasShift: true), color: AppColors.accent, size: 30, style: i))),
                                        color: a,
                                        title: todayDotNames[i] + (i == kTodayDotStyle ? ' (default)' : ''),
                                        subtitle: todayDotHints[i],
                                        trailing: Icon(i == d ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: a),
                                        onTap: () { setTodayDot(i); Navigator.pop(x); }),
                                ])))),
                // v2.15 exploratory layout drafts: a preview, not the default.
                ValueListenableBuilder<int>(
                    valueListenable: heroDraft,
                    builder: (_, d, _) => SettingRow(
                        key: const Key('layout_preview'),
                        icon: Icons.dashboard_customize,
                        color: a,
                        title: 'Layout preview',
                        desc: '${heroDraftNames[d]}${d == kDefaultDraft ? '' : ' (preview)'} · try how sections could look',
                        onTap: () => showAppSheet(
                            context: c,
                            title: 'Layout preview',
                            builder: (x) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
                                  const Padding(padding: EdgeInsets.only(bottom: Space.s), child: Text('Drafts for how the section pages could look. Standard is the normal design; the others are previews and may change.')),
                                  for (var i = 0; i < heroDraftNames.length; i++)
                                    ListCard(
                                        key: Key('draft_$i'),
                                        icon: i == d ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                                        color: a,
                                        title: heroDraftNames[i] + (i == kDefaultDraft ? ' (default)' : ''),
                                        subtitle: heroDraftHints[i],
                                        trailing: const SizedBox(),
                                        onTap: () { setHeroDraft(i); Navigator.pop(x); }),
                                ])))),
              ]),
              SettingGroup('Capture & media', [
                SettingRow.toggle(key: const Key('save_gallery'), icon: Icons.add_photo_alternate, color: m, title: 'Also save to phone gallery', desc: 'Copies new photos/videos to a "Black Book" album (never vault)', value: saveToGallery.value, onChanged: (b) => saveToGallery.value = b),
                SettingRow(icon: Icons.timer, color: m, title: 'Max video length', desc: 'For camera recordings', trailing: DropdownButton<int>(key: const Key('video_max'), underline: const SizedBox(), value: videoMaxSeconds.value, items: [for (final t in videoLimits) DropdownMenuItem(value: t, child: Text(t < 60 ? '$t s' : '${t ~/ 60} min'))], onChanged: (n) => videoMaxSeconds.value = n ?? 60)),
                SettingRow.toggle(key: const Key('compress_videos'), icon: Icons.compress, color: m, title: 'Compress videos', desc: 'About 720p, smaller files', value: compressVideos.value, onChanged: (b) => compressVideos.value = b),
                SettingRow.toggle(key: const Key('transcribe'), icon: Icons.record_voice_over, color: m, title: 'Transcribe voice notes', desc: 'Offline speech recogniser, nothing sent online', value: transcribeVoice.value, onChanged: (b) => transcribeVoice.value = b),
              ]),
              SettingGroup('Vault & security', [
                SettingRow.toggle(key: const Key('hide_pw'), icon: Icons.visibility_off, color: vc, title: 'Hide passwords until revealed', desc: 'Off: shown in plain text when an entry is open', value: hidePasswords.value, onChanged: v.setHide),
                SettingRow(icon: Icons.lock_clock, color: vc, title: 'Auto-lock', desc: 'Lock the vault after inactivity', trailing: DropdownButton<int>(underline: const SizedBox(), value: v.timeout, items: [for (final t in vaultTimeouts) DropdownMenuItem(value: t, child: Text(fmtTimeout(t)))], onChanged: (t) => t == null ? null : v.setTimeout(t))),
                SettingRow.toggle(
                    icon: Icons.fingerprint,
                    color: vc,
                    title: 'Fingerprint / face unlock',
                    desc: !v.isSetUp ? 'Set up the vault first' : v.bioAvailable ? 'Unlock the vault with biometrics' : 'Not available on this device',
                    value: v.bioEnabled,
                    onChanged: (on) async { if (v.isSetUp && v.bioAvailable && await ensureVault(c)) await v.setBiometric(on); }),
                SettingRow(icon: Icons.pin, color: vc, title: 'Change passcode', desc: v.isSetUp ? 'Needs the current passcode' : 'Set up the vault first', onTap: v.isSetUp ? () => openChangePin(c) : () => go(c, const VaultScreen())),
                SettingRow(icon: Icons.delete_forever, color: vc, danger: true, title: 'Reset vault', desc: 'Erases every vault entry', onTap: !v.isSetUp ? null : () async {
                  if (await confirm(c, 'Reset the vault?', 'This erases every vault entry on this phone. It can\'t be undone.', 'Erase vault')) await v.reset();
                }),
              ]),
              SettingGroup('Data', [
                ListenableBuilder(listenable: Trash.i, builder: (_, _) => SettingRow(key: const Key('recently_deleted'), icon: Icons.restore_from_trash, color: d, title: 'Recently deleted', desc: Trash.i.items.isEmpty ? 'Deleted jobs, steps, parts, machines and groups are kept here for 7 days' : '${Trash.i.items.length} item${Trash.i.items.length == 1 ? '' : 's'} · restore within 7 days', onTap: () => go(c, const TrashScreen()))),
                SettingRow(icon: Icons.upload_file, color: d, title: 'CSV import', desc: 'Build lists from your own headers', onTap: () => go(c, const ImportScreen())),
                SettingRow(icon: Icons.link, color: d, title: 'Link templates & Search RS', desc: 'Turn part numbers into links', onTap: () => go(c, const LinkEditorScreen())),
                SettingRow(icon: Icons.tune, color: d, title: 'View customiser', desc: 'Fields, order and highlights', onTap: () => go(c, const ViewCustomiserScreen())),
                ValueListenableBuilder(valueListenable: EmailPresets.value, builder: (_, l, _) => SettingRow(key: const Key('quick_email_setting'), icon: Icons.forward_to_inbox, color: d, title: 'Quick email addresses', desc: l.isEmpty ? 'Not set · used by Quick email on jobs and part lists' : l.join(', '), onTap: () => editEmailPresets(c))),
                SettingRow(key: const Key('storage_status'), icon: Icons.save, color: d, title: 'Save now', desc: AppDb.i.lastSaved == null ? 'Auto-saves every few seconds and on close' : 'Last saved ${_ago(AppDb.i.lastSaved)}', onTap: () async { await AppDb.i.save(); if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('Saved'))); }),
              ]),
              SettingGroup('Shift & leave', [
                SettingRow(icon: Icons.balance, color: sh, title: 'Lieu ratio', desc: 'Lieu hours per overtime hour', trailing: Text('${s.lieuRatio}×', style: const TextStyle(fontWeight: FontWeight.w800)), onTap: () async { final n = await _askNumber(c, 'Lieu hours per OT hour', s.lieuRatio, suffix: '×'); if (n != null && n > 0) { s.lieuRatio = n; s.save(); } }),
                SettingRow(icon: Icons.hourglass_bottom, color: sh, title: 'Hours per day', desc: 'For day equivalents', trailing: Text('${s.dayHours.toStringAsFixed(s.dayHours % 1 == 0 ? 0 : 1)} h', style: const TextStyle(fontWeight: FontWeight.w800)), onTap: () async { final n = await _askNumber(c, 'Hours in one day', s.dayHours, suffix: 'h'); if (n != null && n > 0) { s.dayHours = n; s.save(); } }),
                SettingRow(icon: Icons.beach_access, color: sh, title: 'Annual leave allowance', desc: 'Days per leave year', trailing: Text('${s.allowanceDays.toStringAsFixed(s.allowanceDays % 1 == 0 ? 0 : 1)} d', style: const TextStyle(fontWeight: FontWeight.w800)), onTap: () async { final n = await _askNumber(c, 'Annual leave allowance', s.allowanceDays, suffix: 'days'); if (n != null && n >= 0) { s.allowanceDays = n; s.save(); } }),
                SettingRow(icon: Icons.event, color: sh, title: 'Leave year starts', desc: 'Resets allowance and sick count', trailing: Text('${s.leaveDay} ${_months[s.leaveMonth - 1]}', style: const TextStyle(fontWeight: FontWeight.w800)), onTap: () async {
                  final dt = await showDatePicker(context: c, initialDate: DateTime(2026, s.leaveMonth, s.leaveDay), firstDate: DateTime(2026), lastDate: DateTime(2026, 12, 31), helpText: 'Leave year start (day and month)');
                  if (dt != null) { s.leaveMonth = dt.month; s.leaveDay = dt.day.clamp(1, 28); s.save(); }
                }),
                SettingRow.toggle(icon: Icons.groups, color: sh, title: 'Show other teams', desc: 'Team B–D offsets of your pattern', value: s.showTeams, onChanged: (b) { s.showTeams = b; s.save(); }),
              ]),
              SettingGroup('Experimental', [
                SettingRow.toggle(key: const Key('ai'), icon: Icons.auto_awesome, color: x, title: 'AI tidy-up for jobs', desc: 'Off. Shows exactly what would be sent first', value: aiTidy.value, onChanged: (b) => aiTidy.value = b),
              ]),
              SettingGroup('Help & tour', [
                SettingRow(key: const Key('help_tour'), icon: Icons.tour, color: AppColors.accent, title: 'Replay the full tour', desc: 'About a minute: tabs, top bar, a job, the vault', onTap: () => startTour()),
                SettingRow(key: const Key('help_welcome'), icon: Icons.waving_hand, color: AppColors.accent, title: 'Show the welcome cards', desc: 'What Black Book is, privacy and backups', onTap: () => Navigator.of(c, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const WelcomeScreen(upgrade: true)))),
                SettingRow(key: const Key('help_tips'), icon: Icons.lightbulb, color: AppColors.accent, title: 'Reset section tips', desc: 'Show each tab\'s tips again on its next visit', onTap: () async { await Onboarding.i.resetTips(); if (c.mounted) snack(c, 'Section tips will show again'); }),
                SettingRow(key: const Key('help_guide'), icon: Icons.menu_book, color: AppColors.accent, title: 'User guide', desc: 'The full guide, offline (same as the README)', onTap: () => go(c, const GuideScreen())),
              ]),
              SettingGroup('About', [
                const SettingRow(icon: Icons.info, color: ab, title: 'Black Book', desc: 'Version $appVersion', trailing: SizedBox()),
                SettingRow(icon: Icons.science, color: ab, title: 'BETA notes', desc: 'What a prototype means for your data', onTap: () => _info(c, 'BETA notes', 'Black Book is a prototype. Everything stays on this phone: no cloud, no analytics, crash logs stay local. Back up with Data › Back up / export everything before reinstalling. Demo items are marked DEMO. Job exports are uncontrolled personal drafts.')),
                SettingRow(key: const Key('emu_licences'), icon: Icons.videogame_asset, color: ab, title: 'Arcade cores', desc: kCores.map((k) => '${k.name} · ${k.licence}').join('\n'), onTap: () => showCores(c)),
                SettingRow(key: const Key('app_debug_log'), icon: Icons.bug_report, color: ab, title: 'App debug log', desc: 'Share a .txt of import, restore and backup steps and errors (no personal data)', onTap: () => exportAppLog(c)),
                SettingRow(icon: Icons.photo_camera_back, color: ab, title: 'Image credits', desc: 'Demo photos from Wikimedia Commons', onTap: () => _info(c, 'Image credits', 'Demo photos (bearings, contactors, fuses, filters, sensors, valves, belts, machines) come from Wikimedia Commons and are public domain or CC0. The full list with authors and links is in docs/demo-image-credits.md in the project repository.')),
              ]),
              SettingGroup('Danger zone', [
                SettingRow(key: const Key('reset_app'), icon: Icons.restart_alt, danger: true, title: 'Reset app', desc: 'Delete ALL Black Book data on this phone', onTap: () => showResetSheet(c)),
              ], border: AppColors.danger),
            ]));
      });
}

void _info(BuildContext c, String t, String b) => showPanelDialog(context: c, builder: (d) => PanelDialog(title: Text(t), content: Text(b), actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Close'))]));


/// v2.35 Recently deleted: restore jobs and parts for 7 days after deleting.
class TrashScreen extends StatelessWidget {
  const TrashScreen({super.key});
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: Trash.i,
      builder: (c, _) {
        Trash.i.prune();
        final l = Trash.i.items;
        String left(TrashItem t) { final d = 7 - DateTime.now().difference(t.at).inDays; return d <= 1 ? 'goes today' : '$d days left'; }
        void restore(TrashItem t) {
          if (!canRestore(t)) return snack(c, "Can't restore: its ${t.data['owner'] == 'job' ? 'job' : 'procedure'} was deleted too. Restore that first.");
          restoreTrash(t);
          snack(c, 'Restored ${t.title}');
        }
        IconData ic(TrashItem t) => switch (t.what) { 'Job' => Icons.build, 'Part' => Icons.inventory_2, 'SOP' => Icons.auto_stories, 'Machine' => Icons.precision_manufacturing, 'Group' => Icons.folder, _ => Icons.format_list_numbered };
        Color col(TrashItem t) => switch (t.what) { 'Job' => AppColors.jobs, 'Part' => AppColors.parts, 'SOP' => AppColors.sops, 'Machine' || 'Group' => AppColors.assets, _ => AppColors.accent };
        return Scaffold(
            appBar: bar('Recently deleted'),
            body: l.isEmpty
                ? const ListEmpty(icon: Icons.restore_from_trash, color: AppColors.parts, title: 'Nothing deleted', hint: 'Deleted jobs, steps, parts, machines and groups stay here for 7 days, then go for good.')
                : ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
                    SectionLabel('Deleted', count: l.length),
                    for (final t in l)
                      ListCard(
                          key: Key('trash_${t.id}'),
                          fixed: true,
                          icon: ic(t),
                          color: col(t),
                          title: t.title,
                          subtitle: '${t.what} · ${left(t)}',
                          trailing: TextButton(key: Key('restore_${t.id}'), onPressed: () => restore(t), child: const Text('Restore')),
                          onTap: () => restore(t)),
                  ]));
      });
}
