// v2.20 – Team centre (Crew): members, profiles, leaderboards, QR connect and encrypted Nearby sync.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'crew.dart' show CrewStore, CrewTeam;
import 'crew_link_switch.dart';
import 'emu_link.dart' show CableLink;
import 'whatsapp.dart' show groupLink, editGroupLink, quickMessagePanel, shareBrag;
import 'crewlink/link.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'ds.dart';
import 'hub.dart' show askText, confirm;
import 'main.dart';
import 'team.dart';
import 'crew_join.dart' show crewLinkLogPanel, linkPhase, JoinPhase, crewPermCheck, permsReady;
import 'crewsec/team2.dart' show Invite;
import 'file_share.dart';
import 'teamlink_test_screen.dart' show TeamLinkTestScreen;
import 'tournament.dart' show Tourneys;

const teamColor = Color(0xFF26A69A);
const avatarPal = [0xFFFFB300, 0xFF4FC3F7, 0xFF66BB6A, 0xFFF06292, 0xFFBA68C8, 0xFFFF8A65, 0xFF26C6DA, 0xFFD4E157];
/// v2.35.1: the one plain line under a crew member's name.
String profileLine(Member m) => m.phone.isEmpty ? 'Team member' : 'Team member · on WhatsApp';

const privacyNote = 'Only team profiles (name, colour and optional WhatsApp number) and team scores and trackers are shared. Never vault, asset, job or any other data. Send file only sends a file you pick, after the other person accepts.';

String fmtScore(String kind, num v) => kind == 'reaction' ? '${v.round()} ms' : kind == 'points' ? '${v.round()} pts' : '${v.round()}';

class Avatar extends StatelessWidget {
  final Member m;
  final double size;
  const Avatar(this.m, {super.key, this.size = 40});
  @override
  Widget build(BuildContext c) {
    final col = Color(avatarPal[m.color % 8]);
    return Container(
        width: size, height: size, alignment: Alignment.center,
        decoration: BoxDecoration(color: col.withValues(alpha: .22), shape: BoxShape.circle, border: Border.all(color: col.withValues(alpha: .7), width: 1.5)),
        child: Text(m.initials, style: TextStyle(color: Color.lerp(col, Colors.white, .35), fontWeight: FontWeight.w900, fontSize: size * .36)));
  }
}

Widget _head(BuildContext c, String t, VoidCallback? onTap, String trailing) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.xs),
    child: Row(children: [
      Expanded(child: Text(t.toUpperCase(), maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(c).textTheme.labelMedium?.copyWith(color: AppColors.accent, fontWeight: FontWeight.w800, letterSpacing: .8))),
      if (onTap != null) TextButton(onPressed: onTap, style: TextButton.styleFrom(visualDensity: VisualDensity.compact), child: Text(trailing)) else Flexible(child: Text(trailing, textAlign: TextAlign.end, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(c).textTheme.bodySmall)),
    ]));

class MemberRow extends StatelessWidget {
  final Member m;
  const MemberRow(this.m, {super.key});
  @override
  Widget build(BuildContext c) {
    final s = TeamStore.i;
    final me = m.id == s.selfId;
    final pts = s.bestOf(m.id, 'points');
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 3),
        child: Material(
            color: me ? Color.lerp(Theme.of(c).colorScheme.surfaceContainerHigh, teamColor, .12) : Theme.of(c).colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(Radii.l),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
                key: Key('member_${m.id}'),
                onTap: () => go(c, MemberScreen(id: m.id)),
                child: Padding(
                    padding: const EdgeInsets.all(Space.m),
                    child: Row(children: [
                      Avatar(m),
                      const SizedBox(width: Space.m),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(me ? '${m.name} (you)' : m.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(profileLine(m), maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(c).textTheme.bodySmall),
                      ])),
                      if (pts != null) Text('${pts.round()} pts', style: Theme.of(c).textTheme.labelLarge?.copyWith(color: AppColors.accent)),
                      const Icon(Icons.chevron_right),
                    ])))));
  }
}

class MemberScreen extends StatelessWidget {
  final String id;
  const MemberScreen({super.key, required this.id});
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: TeamStore.i,
      builder: (_, _) {
        final s = TeamStore.i;
        final m = s.members[id];
        if (m == null || m.deleted) return Scaffold(appBar: bar('Member'), body: const Center(child: Text('Removed')));
        final me = m.id == s.selfId;
        final col = Color(avatarPal[m.color % 8]);
        // v2.36.2: no scores on the member page — name, colour, WhatsApp only
        return Scaffold(
            appBar: bar(me ? 'My team profile' : 'Team member'),
            body: ListView(padding: const EdgeInsets.only(bottom: Space.xl), children: [
              HeroHeader(
                  section: true,
                  eyebrow: profileLine(m),
                  title: m.name,
                  subtitle: me ? 'This is you' : 'Team member',
                  icon: Icons.person,
                  color: col,
                  head: Row(children: [
                    Avatar(m, size: 64),
                    const SizedBox(width: Space.m),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(profileLine(m).toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .8)),
                      Text(m.name, key: const Key('member_name'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
                      Text(me ? 'This is you' : 'Team member', maxLines: 1, style: const TextStyle(color: Colors.white70)),
                    ])),
                  ]),
                  stats: const [HeroStat('profile', text: 'Name · colour · WhatsApp')],
                  bottom: const SizedBox(height: 1), // same-height hero
                  quick: [
                    HeroQuick('Edit', Icons.edit, () => editMember(c, m), key: const Key('member_edit')),
                    if (!me) HeroQuick('WhatsApp', Icons.chat, () => m.phone.isEmpty ? snack(c, 'No WhatsApp number in ${m.name}\'s profile yet') : quickMessagePanel(c, to: m), key: const Key('member_wa')),
                    if (me) HeroQuick('Team', Icons.groups_2, () => showTeamPanel(c), key: const Key('member_team')),
                    if (!me) HeroQuick('Remove', Icons.person_remove, () async {
                      if (await confirm(c, 'Remove ${m.name}?', 'They leave your team list. The removal is passed on at the next sync.', 'Remove')) { s.removeMember(m.id); if (c.mounted) Navigator.pop(c); }
                    }, key: const Key('member_remove')),
                  ]),
            ]));
      });
}

String whenAgo(int ms) => _when(ms);
String _when(int ms) {
  final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
  return d.inDays >= 1 ? '${d.inDays} d ago' : d.inHours >= 1 ? '${d.inHours} h ago' : 'just now';
}

class LeaderboardScreen extends StatefulWidget {
  final Grouping grouping;
  final String kind;
  final Period period;
  const LeaderboardScreen({super.key, this.grouping = Grouping.people, this.kind = 'points', this.period = Period.week});
  @override
  State<LeaderboardScreen> createState() => _LbState();
}

class _LbState extends State<LeaderboardScreen> {
  late Grouping g = widget.grouping;
  late String kind = widget.kind;
  late Period p = widget.period;
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: TeamStore.i,
      builder: (_, _) {
        final s = TeamStore.i;
        final rows = s.board(kind, p, g);
        final k = kindOf(kind);
        final mine = rows.indexWhere((r) => r.mine);
        Widget chips<T>(List<(T, String)> opts, T cur, void Function(T) set, String keyp) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Space.l),
            child: Row(children: [
              for (final (v, l) in opts)
                Padding(padding: const EdgeInsets.only(right: Space.xs), child: ChoiceChip(key: Key('$keyp$l'), label: Text(l), selected: v == cur, onSelected: (_) => setState(() => set(v)), visualDensity: VisualDensity.compact)),
            ]));
        return Scaffold(
            appBar: bar('Leaderboards'),
            body: ListView(key: const Key('lb_list'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
              HeroHeader(
                  section: true,
                  eyebrow: '${p == Period.week ? 'This week' : 'All time'} · ${g == Grouping.people ? 'people' : g == Grouping.shifts ? 'by shift' : 'by department'}',
                  title: k.label,
                  subtitle: g == Grouping.people ? 'Everyone in your team' : g == Grouping.shifts ? 'Your shift (${s.me.shift}) against the other shifts' : 'Your department (${s.me.dept}) against the others',
                  icon: Icons.leaderboard,
                  color: teamColor,
                  stats: [HeroStat('ranked', value: rows.length), HeroStat(g == Grouping.people ? 'your place' : 'your team', text: mine < 0 ? '–' : '#${mine + 1}'), HeroStat(k.lowerBetter ? 'best' : 'top', text: rows.isEmpty ? '–' : fmtScore(kind, rows.first.value))],
                  quick: [
                    HeroQuick('Log a score', Icons.add_chart, () => logScore(c, s.me)),
                    crewLinkQuick(c, key: const Key('lb_link')),
                    HeroQuick('Brag image', Icons.ios_share, () => shareBrag('${k.label} · ${p == Period.week ? 'this week' : 'all time'}', [for (final r in rows.take(5)) (r.label, '${r.value.round()} ${k.unit}')]), key: const Key('lb_brag')),
                  ]),
              const SizedBox(height: Space.m),
                            chips([(Period.week, 'This week'), (Period.all, 'All time')], p, (v) => p = v, 'lb_p_'),
              const SizedBox(height: Space.xs),
              chips([for (final x in s.kinds) (x, kindOf(x).label)], kind, (v) => kind = v, 'lb_k_'),
              const SizedBox(height: Space.s),
              for (final (i, r) in rows.indexed) _LbRow(i + 1, r, kind, g),
              if (rows.isEmpty) const Padding(padding: EdgeInsets.all(Space.l), child: Text('Nothing here yet for this period.')),
            ]));
      });
}

class _LbRow extends StatelessWidget {
  final int rank;
  final LbRow r;
  final String kind;
  final Grouping g;
  const _LbRow(this.rank, this.r, this.kind, this.g);
  @override
  Widget build(BuildContext c) {
    final m = g == Grouping.people ? TeamStore.i.members[r.key] : null;
    final medal = rank <= 3 ? [AppColors.accent, const Color(0xFFB0BEC5), const Color(0xFFBF8B5E)][rank - 1] : Theme.of(c).colorScheme.onSurfaceVariant;
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 3),
        child: Material(
            color: r.mine ? Color.lerp(Theme.of(c).colorScheme.surfaceContainerHigh, teamColor, .16) : Theme.of(c).colorScheme.surfaceContainerHigh,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.l), side: r.mine ? BorderSide(color: teamColor.withValues(alpha: .6)) : BorderSide.none),
            child: InkWell(
                borderRadius: BorderRadius.circular(Radii.l),
                onTap: m == null ? null : () => go(c, MemberScreen(id: m.id)),
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s + 2),
                    child: Row(children: [
                      SizedBox(width: 30, child: Text('$rank', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: medal))),
                      if (m != null) Avatar(m, size: 34) else Container(width: 34, height: 34, alignment: Alignment.center, decoration: BoxDecoration(color: Color(avatarPal[r.color % 8]).withValues(alpha: .2), borderRadius: BorderRadius.circular(9)), child: Icon(g == Grouping.shifts ? Icons.schedule : Icons.apartment, size: 18, color: Color(avatarPal[r.color % 8]))),
                      const SizedBox(width: Space.m),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(r.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(c).textTheme.bodySmall),
                      ])),
                      Text(fmtScore(kind, r.value), style: const TextStyle(fontWeight: FontWeight.w800)),
                    ])))));
  }
}

// ───────────── edit / log ─────────────
Future<void> editMember(BuildContext c, Member? m) async {
  final s = TeamStore.i;
  final isMe = m?.id == s.selfId;
  final name = TextEditingController(text: m?.name ?? ''), phone = TextEditingController(text: m?.phone ?? '');
  // v2.35.1: profiles are just name, photo/colour and optional WhatsApp; old role/department/shift values are kept but not shown
  final dept = m?.dept ?? s.me.dept, shift = m?.shift ?? s.me.shift, role = m?.role ?? 'Engineer';
  var color = m?.color ?? s.members.length % 8;
  // ignore: unused_element
  Widget pick(String label, List<String> opts, String cur, void Function(String) set, StateSetter ss) => Padding(
      padding: const EdgeInsets.only(top: Space.s),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: Theme.of(c).textTheme.labelMedium),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final o in {...opts, cur}) ChoiceChip(label: Text(o), selected: o == cur, visualDensity: VisualDensity.compact, onSelected: (_) => ss(() => set(o))),
        ]),
      ]));
  final ok = await showPanel<bool>(
      context: c,
      title: isMe ? 'My team profile' : m == null ? 'Add a team member' : 'Edit ${m.name}',
      size: PanelSize.full,
      builder: (d) => StatefulBuilder(builder: (d, ss) => ListView(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
            TextField(key: const Key('member_name_field'), controller: name, autofocus: m == null, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Name')),
            TextField(key: const Key('member_phone_field'), controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'WhatsApp number (optional)', hintText: 'With country code, e.g. 447700900123', helperText: 'Shared with your team so they can message you')),
            Padding(padding: const EdgeInsets.only(top: Space.m), child: Row(children: [
              for (var i = 0; i < 8; i++)
                GestureDetector(onTap: () => ss(() => color = i), child: Container(margin: const EdgeInsets.only(right: 8), width: 28, height: 28, decoration: BoxDecoration(color: Color(avatarPal[i]), shape: BoxShape.circle, border: Border.all(color: i == color ? Colors.white : Colors.transparent, width: 2)))),
            ])),
            if (isMe) Padding(padding: const EdgeInsets.only(top: Space.m), child: Text('Your name here is also your name in Me & Settings. ${privacyNote.split('.').first}.', style: Theme.of(c).textTheme.bodySmall)),
          ])),
      footer: (d) => Padding(padding: const EdgeInsets.all(Space.m), child: Row(children: [
            Expanded(child: TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel'))),
            Expanded(child: FilledButton(key: const Key('member_save'), onPressed: () => Navigator.pop(d, true), child: const Text('Save'))),
          ])));
  final n = name.text.trim();
  if (ok != true || n.isEmpty) return;
  if (isMe) {
    s.updateMe(name: n, dept: dept, shift: shift, role: role, color: color, phone: phone.text);
    onMyNameChanged?.call(n);
  } else if (m == null) {
    s.addMember(n, dept: dept, shift: shift, role: role)..color = color..phone = cleanPhone(phone.text);
  } else {
    m..name = n..dept = dept..shift = shift..role = role..color = color..phone = cleanPhone(phone.text);
    s.editMember(m);
  }
}

/// Set by Me so a name change here updates the Me profile too.
void Function(String name)? onMyNameChanged;

Future<void> logScore(BuildContext c, Member m) async {
  final game = await askText(c, 'Log a score for ${m.name}', hint: 'Game, e.g. Block puzzle', ok: 'Next');
  if (game == null || game.trim().isEmpty || !c.mounted) return;
  final v = await askText(c, '${game.trim()} score', hint: 'Number', ok: 'Save');
  final n = num.tryParse((v ?? '').replaceAll(',', ''));
  if (n == null) return;
  TeamStore.i.addScore(m.id, 'game:${game.trim()}', n, note: 'Logged');
}

// ───────────── connect (QR) ─────────────
Future<void> showConnect(BuildContext c, {bool demo = false}) => showPanel(
    context: c,
    title: 'Invite to your team',
    size: PanelSize.full,
    builder: (d) {
      final s = TeamStore.i;
      // v2.32: an upgraded team's admin shows a one-time invite (no team key in it); others ask an admin
      final v2 = s.upgraded;
      if (v2 && !s.isAdmin) {
        return ListView(key: const Key('connect_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
          Text(key: const Key('invite_admin_only'), '${s.teamName} uses team security. Only an admin can create an invite. Ask one of them — they tap Invite to team on the Team banner.', style: Theme.of(c).textTheme.bodyMedium),
          const SizedBox(height: Space.m),
        ]);
      }
      return FutureBuilder<String>(future: v2 ? s.newInvite() : Future.value(s.inviteCode()), builder: (c, snap) {
      final code = snap.data ?? '';
      if (code.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(Space.l), child: CircularProgressIndicator()));
      return ListView(key: const Key('connect_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
        Text(v2 ? 'Show this to the person joining. It works once, for 15 minutes. Then open Team Link and tap Search on both phones; you approve them on this phone.' : 'Show this to a teammate. When they scan it they join ${s.teamName} and add you. Then turn on Team Link on both phones.', style: Theme.of(c).textTheme.bodyMedium),
        const SizedBox(height: Space.m),
        Center(child: Container(
            padding: const EdgeInsets.all(Space.m),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Radii.l)),
            child: QrImageView(key: const Key('crew_qr'), data: code, size: 220, backgroundColor: Colors.white, eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Color(0xFF111111)), dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Color(0xFF111111))))),
        const SizedBox(height: Space.s),
        Center(child: Text(s.me.name, style: const TextStyle(fontWeight: FontWeight.w700))),
        const SizedBox(height: Space.m),
        // v2.36.1: Copy and Share sit under the QR so the invite is easy to find and send
        Row(children: [
          Expanded(child: FilledButton.icon(key: const Key('invite_share'), onPressed: () => SharePlus.instance.share(ShareParams(text: code, subject: 'Join ${s.teamName} on Black Book')), icon: const Icon(Icons.share_outlined), label: const Text('Share'))),
          const SizedBox(width: Space.s),
          Expanded(child: OutlinedButton.icon(key: const Key('invite_copy'), onPressed: () { Clipboard.setData(ClipboardData(text: code)); snack(d, v2 ? 'Invite copied' : 'Team code copied'); }, icon: const Icon(Icons.copy, size: 18), label: Text(v2 ? 'Copy invite' : 'Copy code'))),
        ]),
        const SizedBox(height: Space.s),
        Row(children: [
          Expanded(child: OutlinedButton.icon(key: const Key('scan_crew'), onPressed: () async { Navigator.pop(d); await scanAndJoin(c); }, icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan their code'))),
          const SizedBox(width: Space.s),
          Expanded(child: OutlinedButton.icon(onPressed: () async {
            final r = await askText(d, 'Paste a team code', hint: 'BBTEAM1:…', ok: 'Add');
            if (r != null && d.mounted) await joinFromCode(d, r);
          }, icon: const Icon(Icons.content_paste), label: const Text('Paste code'))),
        ]),
        const SizedBox(height: Space.s),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.lock_outline, size: 16, color: Theme.of(c).colorScheme.onSurfaceVariant),
          const SizedBox(width: Space.s),
          Expanded(child: Text(v2 ? 'The invite holds no team key: only a one-time secret. $privacyNote' : 'The code holds your team profile and the team key that encrypts syncs. $privacyNote Only show it to your team.', style: Theme.of(c).textTheme.bodySmall)),
        ]),
      ]);
      });
    });

// ───────────── v2.32.1 Team panel: every team action in one place (Crew hero › Team) ─────────────
/// Invite, join, sync, upgrade security, team settings and leave. Keys `team_*` (see test/v2321_test.dart).
Future<void> showTeamPanel(BuildContext c) => showPanel(context: c, title: 'Team', builder: (d) => ListenableBuilder(listenable: TeamStore.i, builder: (d, _) {
      final s = TeamStore.i, v2 = s.upgraded, admin = s.isAdmin;
      final tt = Theme.of(d).textTheme;
      Widget row(String key, IconData i, String title, String sub, VoidCallback? on, {bool danger = false}) => ListTile(key: Key(key), contentPadding: EdgeInsets.zero, enabled: on != null,
          leading: Icon(i, color: danger ? AppColors.danger : teamColor), title: Text(title, style: danger ? const TextStyle(color: AppColors.danger) : null), subtitle: Text(sub), onTap: on);
      return SingleChildScrollView(key: const Key('team_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text('${s.teamName} · ${s.active.length} ${s.active.length == 1 ? 'person' : 'people'} · ${v2 ? (admin ? 'team security on, you\'re an admin' : 'team security on') : 'old team code (security not upgraded)'}', style: tt.bodySmall),
        const SizedBox(height: Space.s),
        row('team_invite', Icons.person_add_alt_1, 'Invite someone', v2 && !admin ? 'Only an admin can invite. Ask one of them.' : v2 ? 'A one-time QR, 15 minutes, no key in it' : 'Show your team QR', v2 && !admin ? null : () { Navigator.pop(d); showConnect(c); }),
        row('team_join', Icons.qr_code_scanner, 'Join a team', 'Scan their invite or team QR', () async { Navigator.pop(d); await scanAndJoin(c); }),
        row('team_paste', Icons.content_paste, 'Paste an invite', 'If it was sent as text', () async { final r = await askText(d, 'Paste an invite or team code', hint: 'BBINV2:… or BBTEAM1:…', ok: 'Use'); if (r != null && d.mounted) await joinFromCode(d, r); }),
        row('team_test', Icons.network_check, 'Test Team Link', 'Run on both phones to see what works', () { Navigator.pop(d); Navigator.of(c, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const TeamLinkTestScreen())); }),
        row('team_sync', Icons.link, 'Team Link', '${crewLinkLine()} · ${s.lastSync == 0 ? 'never synced' : 'last sync ${_whenSync(s.lastSync)}'}', () { Navigator.pop(d); go(c, const CrewLinkScreen()); }),
        if (!v2) row('team_upgrade', Icons.shield_outlined, 'Upgrade team security', 'You become the admin. Teammates move over the next time they link with you', () async {
          if (await confirm(d, 'Upgrade team security?', 'Your phone becomes the team admin. Invites become one-time codes with no key in them, people can be removed properly, and each link gets its own keys. Teammates move over by themselves the next time they link with you. Phones without the latest Black Book still link for now.', 'Upgrade')) {
            try { await s.upgrade(); if (d.mounted) snack(d, 'Team upgraded. Link with each teammate once to move them over.'); } catch (e) { if (d.mounted) snack(d, '$e'); }
          }
        }),
        row('team_settings', Icons.tune, 'Team settings', admin ? 'Name, admins, people, new team key' : v2 ? 'Who\'s in the team and who are admins' : 'New team key', () => _teamSettings(c, d)),
        row('team_new', Icons.group_add_outlined, s.noTeam ? 'Start a team' : 'Start a new team', s.solo ? 'Name your team, then invite people' : 'Leaves ${s.teamName} first', () async { await startTeamFlow(c, d); }),
        const Divider(),
        if (!s.noTeam) _leaveButton(c, d),
        if (s.active.any((m) => m.demo)) Text('This is a demo team with made-up people, so you can try things out. Leave it any time; then join a real team or start your own.', key: const Key('demo_note'), style: tt.bodySmall),
      ]));
    }));

String _whenSync(int ms) { final m = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms)).inMinutes; return m < 1 ? 'just now' : m < 60 ? '$m min ago' : m < 1440 ? '${m ~/ 60} h ago' : '${m ~/ 1440} d ago'; }

Future<void> _teamSettings(BuildContext c, BuildContext d) => showPanel(context: d, title: 'Team settings', builder: (e) => ListenableBuilder(listenable: TeamStore.i, builder: (e, _) {
      final s = TeamStore.i, t = s.team2, admin = s.isAdmin;
      return SingleChildScrollView(key: const Key('team_settings_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        if (!s.canManage) Text('Only an admin can change the team name and settings.', key: const Key('team_admin_only'), style: Theme.of(e).textTheme.bodySmall),
        ListTile(key: const Key('team_wa_group'), contentPadding: EdgeInsets.zero, leading: const Icon(Icons.chat, color: Color(0xFF25D366)), title: const Text('Team WhatsApp group (optional)'), enabled: s.canManage,
            subtitle: Text(groupLink.isEmpty ? 'Add your group\'s invite link so the team can open it from Black Book' : groupLink), onTap: () async { await editGroupLink(e); s.save(); }),
        if (admin) ListTile(key: const Key('team_rename'), contentPadding: EdgeInsets.zero, leading: const Icon(Icons.drive_file_rename_outline), title: const Text('Team name'), subtitle: Text(s.teamName), onTap: () async {
          final n = await askText(e, 'Team name', hint: s.teamName, ok: 'Save');
          if (n != null && n.trim().isNotEmpty) { await t!.rename(n.trim()); s.teamName = t.name; await s.saveSecPublic(); }
        }),
        ListTile(key: const Key('reset_key'), contentPadding: EdgeInsets.zero, leading: const Icon(Icons.key_off), title: Text(t != null ? 'New team key' : 'Reset team key'), enabled: t == null || admin,
            subtitle: Text(t != null ? 'If a phone is lost. Goes to every teammate on their next link; nobody rescans' : 'If a phone is lost. Each teammate scans your new QR once'), onTap: () async {
          if (await confirm(e, t != null ? 'Make a new team key?' : 'Reset the team key?', t != null ? 'A new key goes to every teammate the next time they link with someone in the team. Nobody rescans.' : 'Old team codes stop working; each teammate scans your new code once. Everyone stays on your list.', t != null ? 'New key' : 'Reset key')) {
            s.resetKey();
            if (e.mounted) snack(e, t != null ? 'New team key made.' : 'New team key made. Share your new QR.');
          }
        }),
        if (t != null) ...[
          const Padding(padding: EdgeInsets.only(top: Space.s), child: Text('PEOPLE IN THE TEAM', style: AppText.section)),
          for (final m in t.members.values) ListTile(key: Key('team_member_${m.card.mid}'), contentPadding: EdgeInsets.zero, dense: true,
              leading: Icon(m.admin ? Icons.verified_user : Icons.person_outline), title: Text(m.card.name.isEmpty ? 'Phone' : m.card.name), subtitle: Text('${m.admin ? 'Admin' : 'Member'}${m.card.dev == t.me.id ? ' · this phone' : ''}'),
              trailing: !admin || m.card.dev == t.me.id ? null : PopupMenuButton<String>(tooltip: 'Admin or remove', onSelected: (v) async {
                if (v == 'admin') { await t.setAdmin(m.card.dev, !m.admin); await s.saveSecPublic(); await s.pushLog?.call(); }
                if (v == 'remove' && e.mounted && await confirm(e, 'Remove ${m.card.name}?', 'Their phone is cut off and everyone else gets a new team key on their next link.', 'Remove')) s.removeMember(m.card.mid);
              }, itemBuilder: (_) => [PopupMenuItem(value: 'admin', child: Text(m.admin ? 'Not an admin' : 'Make admin')), const PopupMenuItem(value: 'remove', child: Text('Remove from team'))])),
        ],
      ]));
    }));

/// v2.32: leave the team (demo people go too). In an upgraded team linked teammates are told, and an admin makes a new key.
Widget _leaveButton(BuildContext c, BuildContext d) => TextButton.icon(key: const Key('leave_team'), onPressed: () async {
      final s = TeamStore.i;
      final demo = s.active.any((m) => m.demo);
      if (await confirm(d, demo ? 'Leave the demo team?' : 'Leave ${s.teamName}?', '${demo ? 'The demo people and their scores go.' : 'Everyone else and their scores leave this phone.'} You will be in no team until you join one or start your own. Your own profile and scores stay.', 'Leave')) {
        await s.leaveTeam();
        if (d.mounted) { Navigator.pop(d); snack(c, 'You left. Join a team or start your own from the Team page.'); }
      }
    }, icon: const Icon(Icons.logout, size: 18), label: Text(TeamStore.i.active.any((m) => m.demo) ? 'Leave the demo team' : 'Leave this team'));

/// Name a team, start it (leaving the current one first if anyone else is in it), then show the invite.
Future<void> startTeamFlow(BuildContext c, [BuildContext? d]) async {
  final s = TeamStore.i;
  final x = d ?? c;
  final n = await askText(x, 'Name your new team', hint: 'e.g. Line 3 nights', ok: 'Start');
  if (n == null || n.trim().isEmpty || !x.mounted) return;
  if (!s.noTeam && !s.solo && !await confirm(x, 'Leave ${s.teamName}?', 'You leave this team (and its people leave this phone), then start ${n.trim()} with you as admin.', 'Leave and start')) return;
  try { await s.startNewTeam(n.trim()); } catch (e) { if (x.mounted) snack(x, '$e'); return; }
  if (d != null && d.mounted) Navigator.pop(d);
  if (c.mounted) await showConnect(c);
}

Future<void> joinFromCode(BuildContext c, String code) async {
  final s = TeamStore.i;
  if (Invite.looksLike(code)) {
    try {
      final i = Invite.parse(code);
      if (!await confirm(c, 'Join ${i.teamName}?', 'Next, open Team Link and tap Search on both phones. The admin approves you on their phone.${i.teamId != s.teamId ? ' When you join, the previous team\'s people, their scores and shared trackers leave this phone. Your own profile and scores stay.' : ''}', 'Join')) return;
      s.startJoin(code);
      if (c.mounted) snack(c, 'Open Team Link and tap Search on both phones');
    } catch (e) { if (c.mounted) snack(c, '$e'); }
    return;
  }
  try {
    final inv = s.parseInvite(code);
    if (inv.member.id == s.selfId) { snack(c, 'That\'s your own code'); return; }
    final other = inv.teamId != s.teamId;
    final ok = await confirm(c, 'Add ${inv.member.name}?', '${profileLine(inv.member)}${other ? '\n\nYou\'ll join their team "${inv.team}" so your phones can sync. The previous team\'s people, their scores and shared trackers leave this phone. Your own profile and scores stay.' : ''}', 'Add');
    if (!ok) return;
    s.acceptInvite(code);
    if (c.mounted) snack(c, 'Added ${inv.member.name}. Turn on Team Link on both phones to swap team lists.');
  } catch (e) {
    if (c.mounted) snack(c, '$e');
  }
}

class CrewScanScreen extends StatefulWidget {
  const CrewScanScreen({super.key});
  @override
  State<CrewScanScreen> createState() => _ScanState();
}

class _ScanState extends State<CrewScanScreen> {
  bool done = false;
  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: bar('Scan a team code'),
      body: kIsWeb
          ? const Center(child: Padding(padding: EdgeInsets.all(Space.l), child: Text('Scanning works on the phone. Use Paste code here.')))
          : Stack(children: [
              MobileScanner(onDetect: (cap) {
                final v = cap.barcodes.map((b) => b.rawValue).whereType<String>().where((s) => s.startsWith('BBTEAM1:') || s.startsWith('BBINV2:')).firstOrNull;
                if (v != null && !done) { done = true; HapticFeedback.mediumImpact(); Navigator.pop(c, v); }
              }),
              const Positioned(left: 0, right: 0, bottom: 32, child: Center(child: Text('Point at the team QR on their phone', style: TextStyle(color: Colors.white, shadows: [Shadow(blurRadius: 6)])))),
            ]));
}


Future<void> scanAndJoin(BuildContext c) async {
  final r = await Navigator.of(c).push<String>(MaterialPageRoute(builder: (_) => const CrewScanScreen()));
  if (r != null && c.mounted) await joinFromCode(c, r);
}

class PrivacyNote extends StatelessWidget {
  const PrivacyNote({super.key});
  @override
  Widget build(BuildContext c) => Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0),
      child: Row(key: const Key('privacy_note'), crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.lock_outline, size: 16, color: Theme.of(c).colorScheme.onSurfaceVariant),
        const SizedBox(width: Space.s),
        Expanded(child: Text('$privacyNote Phones link face to face (Nearby or the same Wi-Fi/hotspot), encrypted end to end with fresh keys each time. Demo people stay on this phone.', style: Theme.of(c).textTheme.bodySmall)),
      ]));
}

/// This week's top three, as one slim line for the bottom of the Crew hero.
class TopThree extends StatelessWidget {
  final List<LbRow> rows;
  const TopThree(this.rows, {super.key});
  @override
  Widget build(BuildContext c) {
    const medals = [AppColors.accent, Color(0xFFCFD8DC), Color(0xFFD7A77A)];
    return SizedBox(
        key: const Key('top_three'),
        height: 40,
        child: rows.isEmpty
            ? const Align(alignment: Alignment.centerLeft, child: Text('No points this week yet', style: TextStyle(color: Colors.white70)))
            : Row(children: [
                for (final (i, r) in rows.indexed)
                  Expanded(child: Container(
                      margin: EdgeInsets.only(left: i == 0 ? 0 : 6),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .22), borderRadius: BorderRadius.circular(20), border: Border.all(color: medals[i].withValues(alpha: .6))),
                      child: Row(children: [
                        Text('${i + 1}', style: TextStyle(color: medals[i], fontWeight: FontWeight.w900)),
                        const SizedBox(width: 6),
                        Expanded(child: Text(r.label.split(' ').first, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13))),
                        Text('${r.value.round()}', style: const TextStyle(color: Colors.white70, fontSize: 12, fontFeatures: AppText.tabular)),
                      ]))),
              ]));
  }
}

// ───────────── link scoreboard players to crew members ─────────────
Future<void> linkPlayers(BuildContext c, CrewTeam t) => showPanel(
    context: c,
    title: 'Link ${t.name} players',
    size: PanelSize.half,
    builder: (d) => StatefulBuilder(builder: (d, ss) {
          final ms = TeamStore.i.active;
          return ListView(key: const Key('link_panel'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
            Text('Points scored by a linked player count for that team member on the leaderboards. Names are only a suggestion.', style: Theme.of(c).textTheme.bodySmall),
            for (final p in t.players)
              Builder(builder: (_) {
                final linked = TeamStore.i.members[t.links[p] ?? ''];
                final sug = linked == null ? TeamStore.i.suggest(p) : null;
                return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(p),
                    subtitle: Text(linked != null ? 'Linked to ${linked.name}' : sug != null ? 'Suggested: ${sug.name}' : 'Not linked'),
                    trailing: sug != null
                        ? TextButton(key: Key('accept_$p'), onPressed: () { ss(() => t.links[p] = sug.id); CrewStore.i.save(); }, child: const Text('Link'))
                        : const Icon(Icons.chevron_right),
                    onTap: () async {
                      final id = await showPanel<String>(context: d, title: 'Who is $p?', builder: (e) => ListView(shrinkWrap: true, children: [
                            for (final m in ms) ListTile(leading: Avatar(m, size: 32), title: Text(m.name), subtitle: Text(profileLine(m)), trailing: t.links[p] == m.id ? const Icon(Icons.check, color: AppColors.accent) : null, onTap: () => Navigator.pop(e, m.id)),
                            ListTile(leading: const Icon(Icons.link_off), title: const Text('Not linked'), onTap: () => Navigator.pop(e, '')),
                          ]));
                      if (id == null) return;
                      ss(() { if (id.isEmpty) { t.links.remove(p); } else { t.links[p] = id; } });
                      CrewStore.i.save();
                    });
              }),
            if (t.players.isEmpty) const Padding(padding: EdgeInsets.all(Space.l), child: Text('Add players to this team first.')),
          ]);
        }));

// ───────────── trackers ─────────────
IconData trackerIcon(TrackerType t) => switch (t) { TrackerType.tea => Icons.emoji_food_beverage, TrackerType.kitty => Icons.savings, TrackerType.since => Icons.event_available };
String money(num p) => '${p < 0 ? '−' : ''}£${(p.abs() / 100).toStringAsFixed(2)}';
String trackerLine(Tracker k) {
  final s = TeamStore.i;
  switch (k.type) {
    case TrackerType.tea:
      final n = s.teaNext(k.id);
      return n == null ? 'Add team members first' : 'Next up: ${s.members[n]!.name} · ${s.eventsOf(k.id).length} rounds logged';
    case TrackerType.kitty:
      return 'Balance ${money(s.kitty(k.id))}';
    case TrackerType.since:
      final d = s.daysSince(k.id);
      return d == null ? 'Not started' : '$d day${d == 1 ? '' : 's'}';
  }
}

class TrackerTile extends StatelessWidget {
  final Tracker k;
  const TrackerTile(this.k, {super.key});
  @override
  Widget build(BuildContext c) => CrewTileLite(trackerIcon(k.type), k.name, trackerLine(k), const Color(0xFF9CCC65), () => go(c, TrackerScreen(id: k.id)), key: Key('tracker_${k.id}'));
}

/// Same look as Crew tiles (kept here to avoid an import cycle in tests).
class CrewTileLite extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  final Color color;
  final VoidCallback onTap;
  const CrewTileLite(this.icon, this.title, this.sub, this.color, this.onTap, {super.key});
  @override
  Widget build(BuildContext c) => Material(
      color: Color.lerp(Theme.of(c).colorScheme.surfaceContainerHigh, color, .08),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.l), side: BorderSide(color: color.withValues(alpha: .35))),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
          onTap: onTap,
          child: Padding(
              padding: const EdgeInsets.all(Space.m),
              child: Row(children: [
                Container(width: 40, height: 40, decoration: BoxDecoration(color: color.withValues(alpha: .18), borderRadius: BorderRadius.circular(10)), child: Icon(icon, color: color)),
                const SizedBox(width: Space.m),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Theme.of(c).colorScheme.onSurfaceVariant)),
                ])),
                Icon(Icons.chevron_right, color: color.withValues(alpha: .8)),
              ]))));
}

Future<void> addTracker(BuildContext c) async {
  final t = await showPanel<TrackerType>(context: c, title: 'New tracker', builder: (d) => ListView(shrinkWrap: true, children: [
        ListTile(leading: const Icon(Icons.emoji_food_beverage), title: const Text('Tea round'), subtitle: const Text('Who made the last round, who\'s next. Fair by count.'), onTap: () => Navigator.pop(d, TrackerType.tea)),
        ListTile(leading: const Icon(Icons.savings), title: const Text('Kitty'), subtitle: const Text('Money in and out of the brew fund'), onTap: () => Navigator.pop(d, TrackerType.kitty)),
        ListTile(leading: const Icon(Icons.event_available), title: const Text('Days since…'), subtitle: const Text('A counter you reset, e.g. days since a breakdown'), onTap: () => Navigator.pop(d, TrackerType.since)),
      ]));
  if (t == null || !c.mounted) return;
  final n = await askText(c, 'Name', initial: switch (t) { TrackerType.tea => 'Tea round', TrackerType.kitty => 'Brew kitty', TrackerType.since => 'Days since ' }, ok: 'Create');
  if (n == null || n.trim().isEmpty) return;
  final k = TeamStore.i.addTracker(t, n.trim());
  if (c.mounted) go(c, TrackerScreen(id: k.id));
}

class TrackerScreen extends StatelessWidget {
  final String id;
  const TrackerScreen({super.key, required this.id});
  @override
  Widget build(BuildContext c) => ListenableBuilder(
      listenable: TeamStore.i,
      builder: (_, _) {
        final s = TeamStore.i;
        final k = s.trackers[id];
        if (k == null || k.deleted) return Scaffold(appBar: bar('Tracker'), body: const Center(child: Text('Removed')));
        const col = Color(0xFF9CCC65);
        final ev = s.eventsOf(k.id);
        late final List<HeroStat> stats;
        late final List<HeroQuick> quick;
        Widget? body;
        switch (k.type) {
          case TrackerType.tea:
            final counts = s.teaCounts(k.id);
            final next = s.teaNext(k.id);
            stats = [HeroStat('rounds', value: ev.length), HeroStat('next up', text: next == null ? '–' : s.members[next]!.name.split(' ').first), HeroStat('crew', value: counts.length)];
            quick = [
              if (next != null) HeroQuick('${s.members[next]!.name.split(' ').first} made one', Icons.check, () => s.track(k.id, member: next, value: 1), key: const Key('tea_next')),
              HeroQuick('Someone else made it', Icons.person_search, () async {
                final m = await showPanel<String>(context: c, title: 'Who made the round?', builder: (d) => ListView(shrinkWrap: true, children: [for (final m in s.active) ListTile(leading: Avatar(m, size: 32), title: Text(m.name), trailing: Text('${counts[m.id] ?? 0}'), onTap: () => Navigator.pop(d, m.id))]));
                if (m != null) s.track(k.id, member: m, value: 1);
              }),
            ];
            final l = counts.entries.toList()..sort((a, b) => a.value != b.value ? a.value.compareTo(b.value) : s.members[a.key]!.name.compareTo(s.members[b.key]!.name));
            final most = l.isEmpty ? 1 : math.max(1, l.last.value);
            body = Column(children: [
              for (final e in l)
                Padding(padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 4), child: Row(children: [
                  Avatar(s.members[e.key]!, size: 30), const SizedBox(width: Space.s),
                  SizedBox(width: 92, child: Text(s.members[e.key]!.name.split(' ').first, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: e.value / most, minHeight: 10, color: e.key == next ? AppColors.accent : col, backgroundColor: Colors.white10))),
                  SizedBox(width: 34, child: Text('${e.value}', textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w800))),
                ])),
            ]);
          case TrackerType.kitty:
            final inn = ev.where((e) => e.value > 0).fold<num>(0, (a, e) => a + e.value), out = ev.where((e) => e.value < 0).fold<num>(0, (a, e) => a - e.value);
            stats = [HeroStat('balance', text: money(s.kitty(k.id))), HeroStat('paid in', text: money(inn)), HeroStat('spent', text: money(out))];
            Future<void> add(bool income) async {
              final v = await askText(c, income ? 'Paid in (£)' : 'Spent (£)', hint: 'e.g. 5.00', ok: 'Next');
              final p = ((double.tryParse((v ?? '').replaceAll('£', '').trim()) ?? 0) * 100).round();
              if (p <= 0 || !c.mounted) return;
              final n = await askText(c, 'What for / who?', hint: income ? 'e.g. Alex' : 'e.g. Milk', ok: 'Save');
              s.track(k.id, member: income ? s.selfId : '', value: income ? p : -p, note: (n ?? '').trim());
            }
            quick = [HeroQuick('Paid in', Icons.add, () => add(true), key: const Key('kitty_in')), HeroQuick('Spent', Icons.remove, () => add(false), key: const Key('kitty_out'))];
          case TrackerType.since:
            final d = s.daysSince(k.id);
            stats = [HeroStat('days', text: d == null ? '–' : '$d'), HeroStat('resets', value: ev.length), HeroStat('best run', text: _bestRun(ev))];
            quick = [HeroQuick('Reset to 0', Icons.restart_alt, () async { final n = await askText(c, 'What happened?', hint: 'Optional note', ok: 'Reset'); if (n != null) s.track(k.id, note: n.trim()); }, key: const Key('since_reset'))];
            body = Padding(padding: const EdgeInsets.all(Space.l), child: Center(child: Column(children: [
              Text(d == null ? '–' : '$d', key: const Key('since_days'), style: const TextStyle(fontSize: 72, fontWeight: FontWeight.w900, color: col, height: 1)),
              Text(d == 1 ? 'day' : 'days', style: Theme.of(c).textTheme.titleMedium),
            ])));
        }
        return Scaffold(
            appBar: bar(k.name, actions: [IconButton(tooltip: 'Remove tracker', icon: const Icon(Icons.delete_outline), onPressed: () async {
              if (await confirm(c, 'Remove ${k.name}?', 'It\'s removed on other phones at the next sync.', 'Remove')) { s.removeTracker(k.id); if (c.mounted) Navigator.pop(c); }
            })]),
            body: ListView(key: const Key('tracker_list'), padding: const EdgeInsets.only(bottom: Space.xl), children: [
              HeroHeader(section: true, eyebrow: switch (k.type) { TrackerType.tea => 'Tea round · fair by count', TrackerType.kitty => 'Kitty', TrackerType.since => 'Days since' }, title: k.name,
                  subtitle: trackerLine(k), icon: trackerIcon(k.type), color: col, stats: stats, quick: quick),
              ?body,
              _head(c, 'History', null, '${ev.length}'),
              for (final e in ev.take(30))
                ListTile(
                    dense: true,
                    title: Text(switch (k.type) { TrackerType.tea => '${s.members[e.member]?.name ?? 'Someone'} made a round', TrackerType.kitty => '${e.value > 0 ? 'In' : 'Out'} ${money(e.value.abs())}${e.note.isEmpty ? '' : ' · ${e.note}'}', TrackerType.since => e.note.isEmpty ? 'Reset' : 'Reset · ${e.note}' }),
                    subtitle: Text(_when(e.at)),
                    trailing: IconButton(tooltip: 'Undo', icon: const Icon(Icons.undo, size: 18), onPressed: () => s.undo(e))),
            ]));
      });
}

String _bestRun(List<TrackEvent> ev) {
  if (ev.length < 2) return '–';
  var best = 0;
  for (var i = 0; i < ev.length - 1; i++) { best = math.max(best, DateTime.fromMillisecondsSinceEpoch(ev[i].at).difference(DateTime.fromMillisecondsSinceEpoch(ev[i + 1].at)).inDays); }
  return '$best d';
}

/// Bluetooth / Nearby permissions for Team Link. False means Wi-Fi only.
/// v2.37: the same per-Android-version rules as the join check (it used to pass without Location on Android 12).
Future<bool> crewLinkPerms() async => permsReady(await crewPermCheck(ask: true));

/// The 4-digit code check shown on both phones.
Future<bool> crewConfirm(BuildContext context, String name, String code, [LinkSession? s]) async =>
    s?.joinRequest != null || s?.mode == LinkMode.join ? await _joinConfirm(context, name, code, admin: s!.joinRequest != null, s: s) : await showPanelDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (d) => PanelDialog(
            icon: const Icon(Icons.verified_user, color: teamColor, size: 36),
            title: Text('Link with $name'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Check the other phone shows the same code:'),
              const SizedBox(height: Space.m),
              Text(code.split('').join(' '), key: const Key('link_code'), style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w900, letterSpacing: 6, color: teamColor, fontFeatures: AppText.tabular)),
            ]),
            actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Codes differ')), FilledButton(key: const Key('link_ok'), onPressed: () => Navigator.pop(d, true), child: const Text('Codes match'))])) ==
    true;


/// v2.32 join: the admin allows the new phone; the joiner checks the code matches the admin's phone.
/// v2.37: a full-width slide-up Allow card (it used to be a small dialog that could get lost). It counts down and
/// closes by itself when the time runs out or the other phone goes.
Future<bool> _joinConfirm(BuildContext context, String name, String code, {required bool admin, LinkSession? s}) async =>
    await showPanel<bool>(
        context: context,
        useRootNavigator: true,
        size: PanelSize.half,
        title: admin ? 'Allow $name to join?' : 'Joining with $name',
        builder: (d) => _AllowCard(name: name, code: code, admin: admin, s: s),
        footer: (d) => Row(children: [
              Expanded(child: SecondaryButton(admin ? 'Not now' : 'Codes differ', key: const Key('link_no'), icon: Icons.close, onPressed: () => Navigator.pop(d, false))),
              const SizedBox(width: Space.s),
              Expanded(child: PrimaryButton(admin ? 'Allow' : 'Codes match', key: const Key('link_ok'), icon: Icons.check, onPressed: () => Navigator.pop(d, true))),
            ])) ==
    true;

class _AllowCard extends StatefulWidget {
  final String name, code;
  final bool admin;
  final LinkSession? s;
  const _AllowCard({required this.name, required this.code, required this.admin, this.s});
  @override
  State<_AllowCard> createState() => _AllowState();
}

class _AllowState extends State<_AllowCard> {
  late final DateTime _end = DateTime.now().add(CrewLink.allowLimit);
  Timer? _t;
  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if ((widget.s != null && widget.s!.state != SessionState.confirm) || DateTime.now().isAfter(_end)) { _t?.cancel(); _closeMine(); return; }
      setState(() {});
    });
  }
  /// v2.37.2: close THIS card only. maybePop closed whatever card was on top, so a second link's card was answered
  /// "no" and logged "Codes didn't match" even after the user tapped Codes match.
  void _closeMine() {
    final r = ModalRoute.of(context);
    if (r == null || !r.isActive) return;
    final n = Navigator.of(context);
    if (r.isCurrent) { n.pop(false); } else { n.removeRoute(r); }
  }
  @override
  void dispose() { _t?.cancel(); super.dispose(); }
  @override
  Widget build(BuildContext c) {
    final left = _end.difference(DateTime.now()).inSeconds.clamp(0, 999);
    return ListView(key: const Key('allow_card'), padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), children: [
      Text(widget.admin ? '${widget.name} used your invite. Check their phone shows the same 4 digits, then tap Allow.' : 'Check the admin\'s phone shows the same 4 digits.'),
      const SizedBox(height: Space.l),
      Center(child: Text(widget.code.split('').join(' '), key: const Key('link_code'), style: const TextStyle(fontSize: 56, fontWeight: FontWeight.w900, letterSpacing: 8, color: teamColor, fontFeatures: AppText.tabular))),
      const SizedBox(height: Space.m),
      Center(child: Text('Closes in $left s', key: const Key('allow_left'), style: TextStyle(color: Theme.of(c).colorScheme.onSurfaceVariant))),
    ]);
  }
}

// ───────────── Crew Link screen ─────────────
class CrewLinkScreen extends StatefulWidget {
  final bool demo;
  const CrewLinkScreen({super.key, this.demo = false});
  @override
  State<CrewLinkScreen> createState() => _LinkState();
}

class _LinkState extends State<CrewLinkScreen> {
  String status = 'Tap Search on both phones. Same Wi-Fi or hotspot, or just close together.';
  final _demoPeers = const [PeerInfo('d1', 'Alex Reed', 'nearby'), PeerInfo('d2', 'Jordan Cole', 'wifi')];

  @override
  void initState() {
    super.initState();
    if (widget.demo) status = 'Synced with Alex Reed: 14 updates';
    crewLinkListenable().addListener(_ch); TeamStore.i.addListener(_ch);
    if (!widget.demo) status = crewLinkState() == LinkState.off ? 'Team Link is off. Tap Team Link: off to turn it on.' : crewLinkLine();
  }

  /// v2.33.1: the shared Crew Link (the same one the Crew Link button turns on and off), not a separate one.
  CrewLink? get link => CableLink.i.hub;
  int _seenSync = TeamStore.i.lastSync;
  void _ch() { if (!mounted) return; final t = TeamStore.i.lastSync; if (t != _seenSync) { _seenSync = t; HapticFeedback.mediumImpact(); status = 'Synced just now'; } setState(() {}); }
  Future<void> _start() async {
    if (widget.demo) { setState(() => status = 'Team Link works on the phone.'); return; }
    await toggleCrewLink(context);
    if (mounted) setState(() => status = crewLinkState() == LinkState.off ? 'Team Link is off. Turn it on to find your team.' : 'Looking for your team (Nearby and Wi-Fi)…');
  }


  Future<void> _connect(PeerInfo p) async {
    setState(() => status = 'Linking with ${p.name}…');
    try {
      final s = await link!.connect(p);
      await s.opened;
    } catch (e) {
      if (mounted) setState(() => status = '$e');
    }
  }

  @override
  void dispose() { crewLinkListenable().removeListener(_ch); TeamStore.i.removeListener(_ch); super.dispose(); }

  @override
  Widget build(BuildContext c) {
    final s = TeamStore.i;
    final peers = widget.demo ? _demoPeers : (link?.peers.values.toList() ?? const <PeerInfo>[]);
    return Scaffold(
        appBar: bar('Team Link'),
        body: ListView(key: const Key('link_list'), children: [
          HeroHeader(section: true, eyebrow: 'Team Link · encrypted · no internet', title: s.teamName, subtitle: status, icon: Icons.sync, color: teamColor,
              stats: [HeroStat('people', value: s.active.length), HeroStat('shared scores', value: s.shareable()['scores'].length), HeroStat('last sync', text: s.lastSync == 0 ? 'never' : _when(s.lastSync))],
              quick: [HeroQuick(widget.demo ? 'Team Link: searching' : crewLinkLabel(), Icons.link, _start, key: const Key('link_start'), dot: crewLinkColour(widget.demo ? LinkState.searching : crewLinkState())), HeroQuick('Send file', Icons.upload_file, () => sendFile(c), key: const Key('link_sendfile')), HeroQuick('Invite to game', Icons.event, () => inviteLinked(c), key: const Key('link_invite')), HeroQuick('Team', Icons.groups_2, () => showTeamPanel(c), key: const Key('link_team'))]),
          const TransfersCard(),
          _head(c, 'Team phones nearby', null, '${peers.length}'),
          for (final p in peers)
            ListTile(leading: Icon(p.transport == 'wifi' ? Icons.wifi : Icons.bluetooth), title: Text(p.name), subtitle: Text(p.transport == 'wifi' ? 'Same Wi-Fi / hotspot' : 'Nearby (Bluetooth)'), trailing: const Icon(Icons.sync), onTap: widget.demo ? null : () => _connect(p)),
          if (peers.isEmpty) const Padding(padding: EdgeInsets.symmetric(horizontal: Space.l), child: Text('Nobody yet. Both phones need Team Link on with Black Book open, close by (Bluetooth on) or on the same Wi-Fi, and must be in the same team: scan the admin\'s invite first.')),
          if (!widget.demo) Builder(builder: (_) {
            final (ph, t, fx) = linkPhase(link);
            if (ph != JoinPhase.failed) return const SizedBox.shrink();
            return ListTile(key: const Key('link_error'), leading: const Icon(Icons.error, color: AppColors.danger), title: Text(t), subtitle: fx == null ? null : Text(fx));
          }),
          ListTile(key: const Key('link_log'), leading: const Icon(Icons.history), title: const Text('Team Link activity'), subtitle: Text('${link?.log.length ?? 0} events · what happened and how to fix it'), trailing: const Icon(Icons.chevron_right), onTap: () => crewLinkLogPanel(c)),
          const Padding(padding: EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, 0), child: Text('Both phones show the same 4-digit code. Each side merges the other\'s team, scores and trackers; the newest change to each entry wins, so syncing twice is harmless.')),
          const PrivacyNote(),
        ]));
  }
}

/// v2.29.3: invite a linked crew mate to game night or to a tournament that's on.
Future<void> inviteLinked(BuildContext c) async {
  final s = await pickLinked(c);
  if (s == null || !c.mounted) return;
  final on = Tourneys().all.where((t) => !t.done).toList();
  final pick = await showPanel<(String, String, String)>(context: c, title: 'Invite ${s.peerName} to', builder: (d) => ListView(shrinkWrap: true, children: [
        ListTile(key: const Key('invite_night'), leading: const Icon(Icons.nightlife), title: const Text('Game night'), subtitle: const Text('Break room, after shift'), onTap: () => Navigator.pop(d, ('night', 'Game night', ''))),
        for (final t in on) ListTile(leading: const Icon(Icons.account_tree), title: Text(t.name), subtitle: const Text('Tournament'), onTap: () => Navigator.pop(d, ('tourney', t.name, t.id))),
      ]));
  if (pick == null) return;
  await FileShare.i.invite(s, what: pick.$1, title: pick.$2, tid: pick.$3);
  if (c.mounted) snack(c, 'Invite sent to ${s.peerName}');
}
