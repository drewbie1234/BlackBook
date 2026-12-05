// v2.0.2 – Reset app sheet (Settings › Danger zone).
import 'dart:async';
import 'package:flutter/material.dart';
import 'ds.dart';
import 'reset.dart';
import 'share_bundle.dart';
import 'share_ui.dart' show fmtSizeShare;
import 'backups.dart' show createBackupFlow;
import 'vault.dart';

Future<void> showResetSheet(BuildContext c) => showAppSheet(context: c, title: 'Reset app', builder: (_) => const ResetSheet());

class ResetSheet extends StatefulWidget {
  const ResetSheet({super.key});
  @override
  State<ResetSheet> createState() => _ResetSheetState();
}

class _ResetSheetState extends State<ResetSheet> {
  bool demo = false, busy = false, backedUp = false, backupFailed = false;
  String? verified;
  final typed = TextEditingController();
  Timer? _hold;
  double held = 0;
  bool get typedOk => typed.text.trim().toUpperCase() == 'RESET';

  Future<void> _backup() async {
    setState(() => busy = true);
    final r = await createBackupFlow(context);
    if (!mounted) return;
    setState(() {
      busy = false;
      if (r != null) {
        backedUp = true;
        backupFailed = false;
        final got = previewOf(r.bundle).counts;
        verified = 'Verified: ${got.entries.map((e) => '${e.value} ${e.key}').join(', ')} · ${fmtSizeShare(r.size)}';
      }
    });
  }

  void _startHold() {
    if (busy || backupFailed) return;
    _hold?.cancel();
    _hold = Timer.periodic(const Duration(milliseconds: 50), (t) {
      setState(() => held = (held + 50 / 3000).clamp(0, 1));
      if (held >= 1) { t.cancel(); _go(); }
    });
  }

  void _endHold() {
    _hold?.cancel();
    if (held < 1) setState(() => held = 0);
  }

  Future<void> _go() async {
    if (busy || backupFailed) return;
    if (VaultStore.i.isSetUp) {
      VaultStore.i.lock();
      if (!await ensureVault(context)) { setState(() => held = 0); return; }
    }
    if (!mounted) return;
    setState(() => busy = true);
    await resetApp(startEmpty: !demo);
  }

  @override
  void dispose() { _hold?.cancel(); typed.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext c) {
    const red = AppColors.danger;
    Widget bullet(String s) => Padding(padding: const EdgeInsets.only(bottom: 4), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('•  '), Expanded(child: Text(s))]));
    return Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
        child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [const Icon(Icons.warning_amber, color: red, size: 28), const SizedBox(width: Space.s), Expanded(child: Text('This deletes ALL Black Book data on this phone', style: Theme.of(c).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: red)))]),
          const SizedBox(height: Space.s),
          bullet('Jobs, parts, machines and groups, projects'),
          bullet('Documents, photos, videos and voice notes stored in the app'),
          bullet('Shift pattern, leave and overtime records'),
          bullet('The vault: every login and its keys (secure storage)'),
          bullet('Settings and the quick-capture inbox'),
          const Text('Copies already saved to the phone gallery ("Black Book" album) and files in Downloads are NOT touched. This can\'t be undone.', style: TextStyle(fontSize: 13, fontStyle: FontStyle.italic)),
          const SizedBox(height: Space.m),
          SecondaryButton(backedUp ? 'Backed up · save another' : 'Back up first', key: const Key('reset_backup'), icon: backedUp ? Icons.check : Icons.download, onPressed: busy ? null : _backup),
          const Padding(padding: EdgeInsets.only(top: 4), child: Text('Creates a verified full backup (all photos, videos, voice notes and documents). Choose Save to Downloads or Share: backups kept on the phone are deleted by the reset.', style: TextStyle(fontSize: 12))),
          if (verified != null) Padding(padding: const EdgeInsets.only(top: 6), child: Row(children: [const Icon(Icons.verified, color: AppColors.ok, size: 18), const SizedBox(width: 6), Expanded(child: Text(verified!, key: const Key('backup_verified'), style: const TextStyle(fontSize: 12, color: AppColors.ok)))])),
          if (backupFailed) const Padding(padding: EdgeInsets.only(top: 6), child: Text('The backup didn\'t verify, so reset is blocked. Try Back up first again.', style: TextStyle(fontSize: 12, color: red))),
          const SizedBox(height: Space.m),
          const Text('Afterwards', style: TextStyle(fontWeight: FontWeight.w800)),
          RadioGroup<bool>(
              groupValue: demo,
              onChanged: (v) => setState(() => demo = v ?? false),
              child: const Column(children: [
                RadioListTile<bool>(key: Key('reset_empty'), value: false, title: Text('Start empty'), subtitle: Text('No machines, jobs or parts. Import your own CSVs.')),
                RadioListTile<bool>(key: Key('reset_demo'), value: true, title: Text('Load demo data'), subtitle: Text('The DEMO cells, machines, jobs and parts')),
              ])),
          const SizedBox(height: Space.s),
          TextField(key: const Key('reset_type'), controller: typed, onChanged: (_) => setState(() {}), textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Type RESET to enable the button, or hold it for 3 s')),
          if (VaultStore.i.isSetUp) const Padding(padding: EdgeInsets.only(top: 6), child: Text('Your vault passcode or fingerprint is asked for next.', style: TextStyle(fontSize: 12))),
          const SizedBox(height: Space.m),
          GestureDetector(
              key: const Key('reset_hold'),
              onLongPressStart: (_) => _startHold(),
              onLongPressEnd: (_) => _endHold(),
              onTapDown: (_) {},
              child: ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.pill),
                  child: Stack(children: [
                    Container(height: 52, color: red.withValues(alpha: 0.25)),
                    FractionallySizedBox(widthFactor: held, child: Container(height: 52, color: red)),
                    Positioned.fill(
                        child: Material(
                            color: typedOk ? red : Colors.transparent,
                            child: InkWell(
                                key: const Key('reset_go'),
                                onTap: typedOk && !busy && !backupFailed ? _go : null,
                                child: Center(
                                    child: busy
                                        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                                        : Text(typedOk ? 'Reset app now' : held > 0 ? 'Keep holding…' : 'Hold to reset (3 s)', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)))))),
                  ]))),
        ])));
  }
}
